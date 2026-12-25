#!/usr/bin/env python3
"""Ground-truth capture of the Legend mode's screens (docs/05-rendering-audio-ui.md 4.6) from a running PCSX2x6 (B03) via PINE
(tools/pine_dump.py): the load's intro LegendLoad (vtable 0x4b6c20), the help window (0x4bc4d8, its window at its +0x50),
BATTLE RESULT (RankKaBa, 0x4b6cb0) and the change screen of a Legend record (KaSUpDo, 0x4b6e90) of each bout of a run, frame by
frame, for remake/tests/test_legend_screens.gd.

`capture` drives the run itself on free play (0x528d98 = 1): Start in the attract -> the mode select, LEFT until the mode select
task's cursor (vtable 0x4b4f18, init FUN_00292c28, +0xf4: 0 LEGEND, 1 STANDARD, 2 TRAINING, wrapping) reads 0, A until scene 8
(the battle; it stops unless the mode +0x1e is 0x1b), then every poll: the frame 0x398f88, the battle globals 0x419700 .. 0x4197d3, the scene 0x41a708,
the tasks above (a scan of the task pool: *0x39840c, 0x200 records of 0x190 bytes from (manager + 0x1af) & ~0xf, the vtable at
+0x4c, +0xc 0xffff free), the fighters' life scale and life (+0x3a00, +0x3a0c), the run's rank, target and answer bytes 0x41a1f0 .. 0x41a1f2 and, every
15th poll and on each change of the profile, the phase or the set of screens, the run block 0x540998 .. 0x540cec and the Legend
table 0x482ac8 (27 records of 40 bytes).  The fight: the computer's life set to 1.0 once the fight runs, the human's pad (the device block
0x398490: +0 held, +4 pressed, +0xc repeat) hammering A + forward; the screens on idle pads.  A poll whose frame counter moved
while it read is not clean and dropped.  The polls are folded into one record a frame as they come (`Folder`, `reduce`): the
battle globals, the soul points' inputs (`score`: FUN_00301740's round result, clock, human fighter and the fighters' life
scales and lives) and the Legend bytes of the frame's last clean poll, its last run block and table and, for each screen, every
distinct state the frame's polls saw in their order (a poll can fall before, inside or after the task's update).

With `--karma` the polls also keep the bonus messages KARMANBO (docs/06 section 12): the human fighter's statistics head
+0x46c8 .. +0x46f3 and the battle's record where they change, the message manager MsgMan (0x4bc4a8: the queue, head, count,
delay and row) and its text tasks (0x4bc478, walked down the task list from the manager), and `--fight N` fights N seconds a
bout on random pads, keeping the human's life full, before the computer's life is set to 1.0.  `--ends` names how the battles
end, in turn (`ENDS`): `perfect` as above, `hurt` with the human's life held at HURT_LIFE (a K.O. without a perfect), `ring` with the
computer's ring-out flag 0x33 set (a won ring out), `time` with nothing written but the human's full life and idle pads (a won
time up): the soul-point rows 1, 2 and 13 of docs/04 2.2.2; `lost` with the human's own ring-out flag set (the battle lost).
`--player 2` joins and plays on the second pad: the human is side 1.

`--skills` keeps the skills' tasks of a bout (docs/06 12.1): the entrances' panel DispSkil (0x4b6ec0), the watchers DispSkEx
(0x4b6b30) with their displays (0x4b6b60, walked down the task list from each watcher) and both fighters' ability events; with
`--fight` it also writes both fighters' ability fields (motion_capture.ABILITIES, every chance 1.0) during the fight, so that
the skills act often.

Every frame also keeps the dim's words (`dim`: DAT_00421d88, the brightness DAT_0041a75c, the display hold DAT_00398f5c, both
fighters' frame counters): the next battle's dim FUN_001acce8.  After the last battle the capture follows scene 0x36: the summary
RankKarm (0x4b6d10), its name entry NameEntr (0x4b69b0, typed from the script TYPED) and the ranking name entry's words of both
fighters (`rank_in`: +0x2344, +0x2350, +0x2354, +0x5214 .. +0x5253, typed from RANK_TYPED), until the scene goes.  `--exp N` sets the
run's EXP as battle 8's fight begins (the registration needs more than the top record's); `pads` of a frame are the presses
written in it, `--shots DIR` keeps window pictures of each battle's load, fight and result, `--state SLOT` with it the save states of
the summary's pictures (the slot is written over).

    python3 -I tools/legend_capture.py capture --seconds 160 --out work/captures/legend_screens1.json
    python3 -I tools/legend_capture.py capture --karma --fight 30 --seconds 200 --out work/captures/legend_karma1.json
    python3 -I tools/legend_capture.py capture --karma --fight 20 --player 2 --out work/captures/legend_player2.json
    python3 -I tools/legend_capture.py capture --karma --fight 6 --player 2 --seconds 900 --exp 800000 \
        --ends perfect,ring,lost,hurt,lost,time,perfect,perfect --out work/captures/legend_player2_full.json
    python3 -I tools/legend_capture.py capture --skills --karma --fight 40 --seconds 400 --out work/captures/legend_skills1.json
    python3 -I tools/legend_capture.py reduce <raw samples json> --out work/captures/legend_screens1.json
    python3 -I tools/legend_capture.py summary work/captures/legend_screens1.json
"""
from __future__ import annotations

import argparse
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

log = logging.getLogger('legend_capture')

FREE_PLAY = 0x528d98
PAD1, PAD_STRIDE = 0x398490, 0xd0       # a side's words, a stride apart
PAD_WORDS = (0x0, 0x4, 0xc)              # held, pressed, repeat
PAD_START, PAD_A, PAD_LEFT, PAD_RIGHT = 0x8000, 0x0200, 0x0800, 0x0400
PAD_B, PAD_K, PAD_G, PAD_DOWN, PAD_UP = 0x0100, 0x0020, 0x0040, 0x1000, 0x2000
MASH = (PAD_A | PAD_RIGHT, PAD_A, PAD_B, PAD_K, PAD_A | PAD_DOWN, PAD_B | PAD_RIGHT, PAD_A | PAD_G, PAD_G,
        PAD_K | PAD_DOWN, PAD_B | PAD_K, PAD_RIGHT, PAD_LEFT, PAD_UP | PAD_A, PAD_DOWN | PAD_G, 0)
MASH_POLLS = 4                           # a random pad word held this many polls
G, G_SIZE = 0x419700, 0xd4               # .. DAT_004197d0, the human fighter
FRAMES = 0x398f88
SCENE = 0x41a708
SCENE_MODES, SCENE_SELECT, SCENE_BATTLE, SCENE_RESULTS = 7, 0xb, 8, 0x36
MODE_LEGEND, MODE_STANDARD, MODE_TRAINING = 0x1b, 1, 0x1a
VT_MENU, MENU_CURSOR = 0x4b4f18, 0xf4
MENU_LEGEND, MENU_STANDARD, MENU_TRAINING = 0, 1, 2   # the mode select's entries (its cursor, wrapping)
MANAGER_PTR = 0x39840c
TASKS, TASK_SIZE, POOL_ALIGN = 0x200, 0x190, 0x1af
T_FLAGS, T_DEAD, T_VTABLE = 0xc, 0x25, 0x4c
FREE = 0xffff
VTABLES = {0x4b6c20: 'load', 0x4bc4d8: 'help', 0x4b6cb0: 'result', 0x4b6e90: 'change', 0x4b6d10: 'summary', 0x4b69b0: 'entry'}
SCREENS = ('load', 'help', 'result', 'change', 'summary', 'entry')
WINDOW_PTR, WINDOW_SIZE = 0x50, 0xa0     # the help task's window (GameWindow's frame task)
RUN, RUN_SIZE = 0x540998, 0x354
TABLE, TABLE_SIZE = 0x482ac8, 0x438
LEGEND_G = 0x41a1f0                      # the rank DAT_0041a1f0, the target DAT_0041a1f1, the answer DAT_0041a1f2
FIGHTERS = (0x3dd380, 0x3fb500)
F_LIFE = 0x3a0c
F_SCALE = 0x3a00                         # the life scale (FUN_00301740's row 1: trunc(+0x3a0c x +0x3a00) / 2 x 100)
ONE = 0x3f800000
RESCAN_POLLS = 6
RUN_POLLS = 15
VT_MSGMAN, VT_KARMA_TEXT = 0x4bc4a8, 0x4bc478
KARMA_VTABLES = {VT_MSGMAN: 'msgman'}
VT_WATCHER, VT_SKILLS_SHOWN, VT_SKILL_PANEL = 0x4b6b30, 0x4b6b60, 0x4b6ec0
SKILL_VTABLES = {VT_WATCHER: 'watcher', VT_SKILL_PANEL: 'panel'}
SKILL_FLAGS = 22                         # a display's flag bytes from +0x5f
ABILITY_EVENTS = 0x26f0 + 4               # the ability block +0x26f0: this frame's events +4, the pending ones +8
T_NEXT, T_DEPTH = 0x0, 0xf               # the task list in run order: a task's children follow it, deeper
CHILDREN = 8
STATS, STATS_HEAD, STATS_SIZE = 0x46c8, 0x2c, 0x7d4
RECORDS, RECORD_SIZE = 0x46f4, 0x8c
FULL_LIFE = 240.0
HURT_LIFE = 150.0
F_RING_OUT = 0x23a0                      # the u32 whose top byte is the ring-out flag 0x33 (+0x23a3)
ENDS = ('perfect', 'hurt', 'ring', 'time', 'lost')
BATTLES = 8
RUN_EXP = (0x10, 0x38)                   # the run block's EXP: the record's and the one at the battle's start
DIM = {'dimming': 0x421d88, 'bright': 0x41a75c, 'hold': 0x398f5c}
F_COUNTER = 0x4388                       # a fighter's frame counter (swing_capture.F_COUNTER)
F_RANK_MASK, F_RANK_AT = 0x2344, 0x2350  # the ranking name entry's words of a fighter (NameEntry)
F_RANK, RANK_SIZE = 0x5214, 0x40
E_NAME, E_KEYS, E_TIMER = 0x58, 0x5c, 0x74          # NameEntr's children: INMa, KeMa, the timer task
SLOTS = 10
PAD_BACK = PAD_G
## NameEntr's keys: letters, the directions' wraps, BS, two thrown keys (held G with A / B), one pressed in its flight, and END (Start); the ranking entry's: up / down
## steps, a deletion, END.
TYPED = (PAD_A, PAD_RIGHT, PAD_B, PAD_DOWN, PAD_K, PAD_LEFT, PAD_LEFT, PAD_A, PAD_BACK, PAD_UP, PAD_UP, PAD_RIGHT, PAD_A,
         PAD_G | PAD_A, PAD_B, PAD_RIGHT, PAD_G | PAD_B, PAD_DOWN, PAD_B, PAD_START)
RANK_TYPED = (PAD_A, PAD_DOWN, PAD_B, PAD_UP, PAD_K, PAD_BACK, PAD_DOWN, PAD_DOWN, PAD_A, PAD_START)
CUT_STATES = (0, 1, 6)                   # RankKarm's states that --cuts ends with Start
RANK_HELD = (PAD_DOWN, 45)               # the ranking entry's repeat: held this many frames after its press
PRESS_WAIT = 0.5                         # s: the longest wait for a press to act
HELD_ONLY = 0x10000                      # in a frame's `pads`: written to the held word alone
PRESS_TAIL = 0.004                       # s after the vsync count moved by which the frame's tasks have read the pads
STATE_SHOTS = ('summary_', 'entry', 'rank_in')           # the pictures `--state` keeps the save states of
LOAD_SHOT, FIGHT_SHOT, RESULT_SHOT = 120, 180, 60   # the load counter's, the fight's and the result phase's frame of a window shot


def u32(b, o=0):
    return struct.unpack_from('<I', b, o)[0]


def s32(b, o=0):
    return struct.unpack_from('<i', b, o)[0]


def f32(b, o=0):
    return struct.unpack_from('<f', b, o)[0]


def decode_g(b: bytes) -> list:
    """The battle globals: the memory profile +2, the load counter +4, the mode +0x1e, the battle +0x20, the phase +0x28 and
    its frame +0x2c, the result lock 0x41974c, the human side 0x419716 and the round's winner side 0x41971a (s8, -1 none)."""
    return [struct.unpack_from('<h', b, 2)[0], s32(b, 4), struct.unpack_from('<H', b, 0x1e)[0],
            struct.unpack_from('<h', b, 0x20)[0], s32(b, 0x28), s32(b, 0x2c), s32(b, 0x4c),
            struct.unpack_from('<b', b, 0x16)[0], struct.unpack_from('<b', b, 0x1a)[0]]


def decode_score(g: bytes, lives: list) -> list:
    """FUN_00301740's inputs besides the statistics: the round result DAT_0041974a (u16: 1 K.O., 2 perfect, 3 ring out,
    4 time up), the round clock's seconds DAT_00419794, the human fighter DAT_004197d0, then per fighter its life scale +0x3a00
    and life +0x3a0c."""
    return [struct.unpack_from('<H', g, 0x4a)[0], s32(g, 0x94), u32(g, 0xd0)] + [v for pair in lives for v in pair]


def decode_load(t: bytes) -> list:
    """LegendLoad: the state +0x5c, the sides' levels +0x60 / +0x64, their stats +0x68 .. +0x87 (eight words)."""
    return [s32(t, 0x5c), s32(t, 0x60), s32(t, 0x64)] + list(struct.unpack_from('<8i', t, 0x68))


def decode_help(t: bytes, w: bytes | None) -> list:
    """The help window: its count +0x28, closing +0x54; its window's state +0x8c, timer +0x2c (float), visibility +0x9c."""
    h = [s32(t, 0x28), s32(t, 0x54)]
    if w is None:
        return h + [None, None, None]
    return h + [s32(w, 0x8c), f32(w, 0x2c), s32(w, 0x9c)]


def decode_result(t: bytes) -> list:
    """RankKaBa: the state +0x58, the timer +0x2c, its previous value +0x50, the lock +0x54, the count's tick +0x70 (floats),
    the sum left +0x74, then the bytes +0x78 .. +0x84 (stream 0 idle once, the shown and start levels, the pool given and left,
    the points added to each stat, the stats' floors)."""
    return [s32(t, 0x58), f32(t, 0x2c), f32(t, 0x50), f32(t, 0x54), f32(t, 0x70), u32(t, 0x74)] + list(t[0x78:0x85])


def decode_change(t: bytes) -> list:
    """KaSUpDo: the state +0x50, the timer +0x2c, the lock +0x58, the tick +0x5c (floats), the soul points shown +0x60 and at the
    start +0x64, the pool +0x68, the points +0x6a, the new and old levels +0x6c / +0x6e (shorts), the floors +0x70 .. +0x73 and
    the points added +0x74 .. +0x77 (signed bytes)."""
    return ([s32(t, 0x50), f32(t, 0x2c), f32(t, 0x58), f32(t, 0x5c), s32(t, 0x60), s32(t, 0x64)]
            + list(struct.unpack_from('<4h', t, 0x68)) + list(t[0x70:0x74]) + list(struct.unpack_from('<4b', t, 0x74)))


def decode_summary(t: bytes) -> list:
    """RankKarm: the state +0x58 (a byte), the timer +0x2c, its previous value +0x50, the lock +0x54, the count's tick +0x70
    (floats), the SOUL POINTS shown +0x74 and the EXP left +0x78."""
    return [t[0x58], f32(t, 0x2c), f32(t, 0x50), f32(t, 0x54), f32(t, 0x70), s32(t, 0x74), s32(t, 0x78)]


def decode_entry(t: bytes, parts: dict[str, Any] | None) -> list:
    """NameEntr: the state +0x84, the timer +0x2c (float), first +0x85; then of its children `parts` (None before they are made): the
    timer's seconds, INMa's current slot and clock, the ten characters, KeMa's clock and press pulse, the key under the cursor (its
    character, home, place and speed, pulse, flight and hits), the slots' pulses."""
    return [t[0x84], f32(t, 0x2c), t[0x85]] + [None if parts is None else parts.get(k) for k in (
        'seconds', 'slot', 'blink', 'chars', 'cycle', 'pulse', 'key', 'pulses')]


def pressed_words(e: list) -> list:
    """Of a decode_entry record what a press changes at once: the state, the characters, the key under the cursor, its flight and hits."""
    return [e[0], e[6]] + ((e[9] or [])[:3] + (e[9] or [])[8:])


def decode_rank_in(w: bytes, e: bytes) -> list:
    """The ranking name entry's words of a fighter: the mask +0x2344, the text position +0x2350 / +0x2354 (floats), then +0x5214 ..
    +0x523c (the place, fighter, state, frame, character, the count of characters, seconds, ticks, repeat direction and count, +0x523c)
    and the name +0x5240."""
    return ([s32(w, 0), f32(w, F_RANK_AT - F_RANK_MASK), f32(w, F_RANK_AT + 4 - F_RANK_MASK)] + list(struct.unpack_from('<11i', e, 0))
            + [e[0x2c:].split(b'\0')[0].decode('latin-1')])


DECODE = {'load': decode_load, 'result': decode_result, 'change': decode_change, 'summary': decode_summary}


def decode_msgman(t: bytes) -> list:
    """MsgMan: the queue's head +0xb0, count +0xb4, delay +0xb8, row +0xbc and the eight entries at +0x50 (kind, value, y)."""
    entries = [list(struct.unpack_from('<Hh4xf', t, 0x50 + 12 * k)) for k in range(8)]
    return [s32(t, 0xb0), s32(t, 0xb4), s32(t, 0xb8), s32(t, 0xbc), entries]


def decode_karma_text(addr: int, t: bytes) -> list:
    """A KARMANBO text task: its address, the messages received +0x28, kind +0x50, value +0x52, timer +0x7c, the places
    +0x80 .. +0x90, fading +0x94, alpha +0x98, scale +0x9c, side +0xa0 and the name +0x5c."""
    name = t[0x5c:0x7c].split(b'\0')[0].decode('latin-1')
    return ([addr, s32(t, 0x28), struct.unpack_from('<H', t, 0x50)[0], struct.unpack_from('<h', t, 0x52)[0], s32(t, 0x7c)]
            + list(struct.unpack_from('<5f', t, 0x80)) + [s32(t, 0x94), f32(t, 0x98), f32(t, 0x9c), s32(t, 0xa0), name])


def decode_watcher(t: bytes) -> list:
    """DispSkEx: its side +0x50 (0 the human's fighter, 1 the computer's), the timer +0x2c."""
    return [t[0x50], f32(t, 0x2c)]


def decode_shown(t: bytes) -> list:
    """A display of DispSkEx: the slot +0x5e, the side +0x5d, the state +0x5c, the timer +0x2c, the place +0x50 / +0x54, the alpha
    +0x58, the rows whose flag byte (+0x5f ..) is set."""
    return [t[0x5e], t[0x5d], t[0x5c], f32(t, 0x2c), f32(t, 0x50), f32(t, 0x54), f32(t, 0x58),
            [k for k in range(SKILL_FLAGS) if t[0x5f + k]]]


def decode_panel(t: bytes) -> list:
    """DispSkil: the place +0x50 / +0x54, the row step +0x58, the title +0x5c, whose skills +0x60, the timer +0x2c, the grades
    +0x64 .. +0x6d."""
    return [f32(t, 0x50), f32(t, 0x54), f32(t, 0x58), s32(t, 0x5c), s32(t, 0x60), f32(t, 0x2c), list(t[0x64:0x6e])]


def stats_words(block: bytes, battle: int) -> bytes:
    """Of the statistics block: the frame words +0x46c8 .. +0x46f3 and the record of `battle`."""
    at = RECORDS - STATS + RECORD_SIZE * battle
    return block[:STATS_HEAD] + block[at:at + RECORD_SIZE]


class Folder:
    """Folds the polls into one record a frame as they come (the run block, the table and the Legend bytes only in the frames
    where they change)."""

    def __init__(self):
        self.frames: dict[int, dict] = {}
        self.last: dict[str, object] = {}

    def add(self, s: dict) -> None:
        if not s.get('clean', True):
            return
        f = self.frames.setdefault(s['frame'], dict({'frame': s['frame']}, **{k: [] for k in SCREENS}))
        f['g'] = decode_g(bytes.fromhex(s['g']))
        f['scene'] = s['scene']
        g = bytes.fromhex(s['g'])
        if 'lives' in s and len(g) >= G_SIZE:
            f['score'] = decode_score(g, s['lives'])
        if 'stats' in s:
            s = dict(s, stats=stats_words(bytes.fromhex(s['stats']), f['g'][3]).hex())
        for k in ('dim', 'rank_in'):
            if k in s:
                f[k] = s[k]
        for k in ('legend', 'run', 'table', 'stats'):  # kept where they change: the last one at or before a frame holds
            if k in s and s[k] != self.last.get(k):
                f[k] = self.last[k] = s[k]
        for k in ('msgman', 'texts', 'skills', 'panel', 'events'):   # KARMANBO's and the skills' states in poll order
            if k in s:
                states = f.setdefault(k, [])
                if s[k] not in states:
                    states.append(s[k])
        for task in s['tasks'].values():
            kind = task['kind']
            if kind not in SCREENS:
                continue
            t = bytes.fromhex(task['raw'])
            if kind == 'help':
                v = decode_help(t, bytes.fromhex(task['window']) if 'window' in task else None)
            elif kind == 'entry':
                v = decode_entry(t, task.get('parts'))
            else:
                v = DECODE[kind](t)
            if v not in f[kind]:
                f[kind].append(v)

    def result(self) -> list:
        return [self.frames[k] for k in sorted(self.frames)]


def reduce(samples: list) -> list:
    """One record a frame: the last clean poll's globals, Legend bytes, run block and table, each screen's distinct states in
    poll order."""
    fo = Folder()
    for s in samples:
        fo.add(s)
    return fo.result()


def summary(frames: list) -> list:
    """The frames where the battle, the profile, the phase or the set of screens changes."""
    out = []
    last = None
    for f in frames:
        g = f['g']
        key = (g[3], g[0], g[4], tuple(k for k in SCREENS if f.get(k)))
        if key != last:
            out.append('%6d battle %d profile %d counter %d phase %d time %d %s' % (f['frame'], g[3], g[0], g[1], g[4], g[5],
                                                                                   ' '.join(key[3])))
            last = key
    return out


def float_word(v: float) -> int:
    return struct.unpack('<I', struct.pack('<f', v))[0]


def end_of(battle: int, ends: tuple[str, ...]) -> str:
    """How battle `battle` (from 1) ends: the names in turn."""
    return ends[(battle - 1) % len(ends)]


def out_side(end: str, human: int) -> int:
    """The side that goes out of the ring as a battle ends as `end`: the computer's, the human's own for `lost`."""
    return human if end == 'lost' else 1 - human


def fight_writes(end: str, phase: int, over: bool, killed: bool, keep: bool, flags: int, human: int = 0) -> list[tuple[int, int]]:
    """The words a poll of the fight writes for the human on side `human`: once `over` (the random pads' time is up) and not yet
    `killed`, what ends the battle as `end` (the computer's life 1.0, or the ring-out flag of the side `out_side` names in its captured
    word `flags`); in phase 2 the human's life, held at full with `keep` and at HURT_LIFE for `hurt`."""
    out = []
    if over and not killed:
        if end in ('ring', 'lost'):
            out.append((FIGHTERS[out_side(end, human)] + F_RING_OUT, flags & 0xffffff | 1 << 24))
        elif end != 'time':
            out.append((FIGHTERS[1 - human] + F_LIFE, ONE))
    if phase == 2 and (keep or end == 'hurt'):
        out.append((FIGHTERS[human] + F_LIFE, float_word(HURT_LIFE if end == 'hurt' else FULL_LIFE)))
    return out


def ability_writes() -> list[tuple[int, int]]:
    """--skills: both fighters' ability fields as motion_capture's --ability writes them."""
    from motion_capture import ABILITIES, ABILITY_BLOCK
    return [(f + ABILITY_BLOCK + 4 * k, float_word(v)) for f in FIGHTERS for k, v in enumerate(ABILITIES)]


class Driver:
    """The PINE side: pads, free play, the task scan and the polls."""

    def __init__(self, pine, karma=False, player=0, skills=False):
        from pine_dump import WRITE32
        self.p = pine
        self.write32 = WRITE32
        self.tracked: dict[int, str] = {}
        self.folder = Folder()
        self.karma = karma
        self.skills = skills
        self.player = player                             # the side whose pad joins and plays
        self.queued = 0
        self.presses: list[tuple[int, int]] = []         # (frame, bits) of the screens' presses
        self.cuts = False                                # Start on the summary's count and hint
        self.shots = ''                                  # the window pictures' folder
        self.shot_names: set[str] = set()
        self.state_slot = 0                              # a save-state slot for the summary's states (with `shots`)
        self.window = ''

    def _write(self, pairs):
        self.p.call(b''.join(bytes([self.write32]) + struct.pack('<II', a, v) for a, v in pairs))

    def pad(self, bits):
        self._write([(PAD1 + PAD_STRIDE * self.player + o, bits) for o in PAD_WORDS])

    def free(self):
        self._write([(FREE_PLAY, 1)])

    def read(self, addr, size):
        from swing_capture import read
        return read(self.p, addr, size)

    def scene(self):
        return s32(self.read(SCENE, 4))

    def scan(self, vtables=None):
        base = (u32(self.read(MANAGER_PTR, 4)) + POOL_ALIGN) & ~0xf
        pool = self.read(base, TASKS * TASK_SIZE)
        found = {}
        for i in range(TASKS):
            o = i * TASK_SIZE
            if struct.unpack_from('<H', pool, o + T_FLAGS)[0] == FREE:
                continue
            k = (vtables or {**VTABLES, **(KARMA_VTABLES if self.karma else {}), **(SKILL_VTABLES if self.skills else {})}).get(
                u32(pool, o + T_VTABLE))
            if k:
                found[base + o] = k
        if vtables:
            return found
        self.tracked = found
        return found

    def menu(self):
        """The mode select's cursor, None without its task."""
        for a in self.scan({VT_MENU: 'menu'}):
            return s32(self.read(a + MENU_CURSOR, 4))
        return None

    def to_entry(self, want):
        """RIGHT, a move at a time, until the mode select's cursor is on `want` (the repeat word moves it each frame RIGHT stays
        written)."""
        for _ in range(12):
            cur = self.menu()
            if cur == want:
                return True
            t0 = time.time()
            while self.menu() == cur and time.time() - t0 < 1.0:
                self.pad(PAD_RIGHT)
                self.free()
            self.hold(0, 0.4, 'mode')
        return self.menu() == want

    def children(self, parent: bytes, vtable: int = VT_KARMA_TEXT) -> dict:
        """The tasks of the class `vtable` under the task `parent` (KARMANBO's texts under MsgMan): the tasks after it in the list
        while they are deeper."""
        out = {}
        nxt = u32(parent, T_NEXT)
        for _ in range(CHILDREN):
            if not 0x100000 <= nxt < 0x2000000:
                break
            t = self.read(nxt, TASK_SIZE)
            if t[T_DEPTH] <= parent[T_DEPTH]:
                break
            if u32(t, T_VTABLE) == vtable:
                out[nxt] = t
            nxt = u32(t, T_NEXT)
        return out

    def entry_parts(self, t: bytes) -> dict | None:
        """The words of NameEntr's children (docs/03 2.4.1 "Legend's name entry"), None until both are made."""
        from swing_capture import Batch
        name, keys, timer = (u32(t, o) for o in (E_NAME, E_KEYS, E_TIMER))
        if not all(0x100000 <= a < 0x2000000 for a in (name, keys, timer)):
            return None
        b = Batch()
        b.add('name', name, 0x60)
        b.add('keys', keys, 0xd0)
        b.add('timer', timer + 0x5c, 4)
        r = b.run(self.p)
        chars, slots, pulses, at = [], [], [], u32(r['name'], 0x5c)
        for _ in range(SLOTS):                           # INMa's slots, a list by +0x64
            if not 0x100000 <= at < 0x2000000:
                return None
            w = self.read(at, 0x68)
            slots.append(at)
            chars.append(w[0x60])
            pulses.append(f32(w, 0x2c))
            at = u32(w, 0x64)
        cur = u32(r['name'], 0x58)
        key = None
        k = u32(r['keys'], 0xc0)
        if 0x100000 <= k < 0x2000000:
            w = self.read(k, TASK_SIZE)
            key = [w[0x158], f32(w, 0x120), f32(w, 0x124), f32(w, 0x110), f32(w, 0x114), f32(w, 0x130), f32(w, 0x134), f32(w, 0x150),
                   struct.unpack_from('<h', w, 0x154)[0], struct.unpack_from('<h', w, 0x156)[0]]
        return {'seconds': s32(r['timer']), 'slot': slots.index(cur) if cur in slots else -1, 'blink': f32(r['name'], 0x2c), 'chars': chars,
                'pulses': pulses,
                'cycle': f32(r['keys'], 0x2c), 'pulse': f32(r['keys'], 0xc8), 'key': key}

    def sample(self, part: str, with_run: bool = False) -> dict[str, Any] | None:
        """One poll's record (kept in the folder); a subclass that keeps nothing of a part returns None."""
        from swing_capture import Batch
        b = Batch()
        b.add('fr', FRAMES, 4)
        b.add('g', G, G_SIZE)
        b.add('scene', SCENE, 4)
        b.add('legend', LEGEND_G, 4)
        for a in self.tracked:
            b.add(a, a, TASK_SIZE)
        for k, f in enumerate(FIGHTERS):
            b.add('life%d' % k, f + F_SCALE, F_LIFE + 4 - F_SCALE)
            b.add('count%d' % k, f + F_COUNTER, 4)
            b.add('mask%d' % k, f + F_RANK_MASK, F_RANK_AT + 8 - F_RANK_MASK)
            b.add('rank%d' % k, f + F_RANK, RANK_SIZE)
        for k, addr in DIM.items():
            b.add(k, addr, 4)
        if with_run:
            b.add('run', RUN, RUN_SIZE)
            b.add('table', TABLE, TABLE_SIZE)
        if self.karma:
            b.add('stats', FIGHTERS[self.player] + STATS, STATS_SIZE)
        if self.skills:
            for k, f in enumerate(FIGHTERS):
                b.add('events%d' % k, f + ABILITY_EVENTS, 8)
        b.add('fr2', FRAMES, 4)
        r = b.run(self.p)
        tasks = {}
        windows = Batch()
        msgman = None
        watchers, panel = [], None
        for a, kind in self.tracked.items():
            t = r[a]
            if struct.unpack_from('<H', t, T_FLAGS)[0] == FREE:
                continue
            if self.karma and kind == 'msgman' and u32(t, T_VTABLE) == VT_MSGMAN:
                msgman = (a, t)
                continue
            if self.skills and SKILL_VTABLES.get(u32(t, T_VTABLE)) == kind:
                if kind == 'watcher':
                    watchers.append(t)
                else:
                    panel = decode_panel(t)
                continue
            if VTABLES.get(u32(t, T_VTABLE)) != kind:
                continue
            tasks['%x' % a] = {'kind': kind, 'raw': t.hex()}
            if kind == 'entry':
                parts = self.entry_parts(t)
                if u32(self.read(FRAMES, 4)) != u32(r['fr']):
                    del tasks['%x' % a]                  # (torn: the next poll has it)
                    continue
                tasks['%x' % a]['parts'] = parts
            w = u32(t, WINDOW_PTR)
            if kind == 'help' and 0x100000 <= w < 0x2000000:
                windows.add('%x' % a, w, WINDOW_SIZE)
        if windows.ranges:
            for a, w in windows.run(self.p).items():
                tasks[a]['window'] = w.hex()
        s = {'frame': u32(r['fr']), 'clean': u32(r['fr']) == u32(r['fr2']), 'part': part, 'scene': s32(r['scene']),
             'g': r['g'].hex(), 'legend': list(r['legend'][:3]), 'tasks': tasks,
             'lives': [[f32(r['life%d' % k]), f32(r['life%d' % k], F_LIFE - F_SCALE)] for k in range(2)],
             'dim': [s32(r['dimming']), f32(r['bright']), r['hold'][0], s32(r['count0']), s32(r['count1'])]}
        if s['scene'] == SCENE_RESULTS:
            s['rank_in'] = [decode_rank_in(r['mask%d' % k], r['rank%d' % k]) for k in range(2)]
        if with_run:
            s['run'] = r['run'].hex()
            s['table'] = r['table'].hex()
        if self.karma:
            s['stats'] = r['stats'].hex()
            if msgman:
                texts = self.children(msgman[1])
                if u32(self.read(FRAMES, 4)) == u32(r['fr']):
                    s['msgman'] = decode_msgman(msgman[1])
                    s['texts'] = [decode_karma_text(a, t) for a, t in sorted(texts.items())]
                self.queued = s32(msgman[1], 0xb4)
        if self.skills:
            s['events'] = [list(struct.unpack('<2I', r['events%d' % k])) for k in range(2)]
            if panel:
                s['panel'] = panel
            if watchers:
                shown = [[decode_watcher(w), [decode_shown(t) for t in self.children(w, VT_SKILLS_SHOWN).values()]] for w in watchers]
                if u32(self.read(FRAMES, 4)) == u32(r['fr']):
                    s['skills'] = sorted(shown)
        self.folder.add(s)
        return s

    def hold(self, bits, seconds, part):
        t0 = time.time()
        while time.time() - t0 < seconds:
            self.pad(bits)
            self.free()
            self.sample(part)

    def until_scene(self, want, bits, limit, part, gap=0.6):
        t0 = time.time()
        while time.time() - t0 < limit:
            if self.scene() == want:
                return True
            self.hold(bits, 0.12, part)
            self.hold(0, gap, part)
        return False

    def start_run(self):
        """Join from the attract, put the mode select's cursor on LEGEND and press A until its first battle loads."""
        log.info('mode select %s', self.until_scene(SCENE_MODES, PAD_START, 300, 'join'))
        self.hold(0, 1.0, 'mode')
        if not self.to_entry(MENU_LEGEND):
            raise SystemExit('the mode select\'s cursor did not reach LEGEND')
        self.hold(0, 0.6, 'mode')
        log.info('select %s', self.until_scene(SCENE_SELECT, PAD_A, 30, 'mode'))
        self.hold(0, 2.0, 'select')
        log.info('battle %s', self.until_scene(SCENE_BATTLE, PAD_A, 90, 'select', 1.2))
        if decode_g(self.read(G, G_SIZE))[2] != MODE_LEGEND:
            raise SystemExit('the battle is not a Legend bout')

    def shoot(self, name: str) -> None:
        """The emulator window's picture `name` once, in the background (with `shots`)."""
        if not self.shots or name in self.shot_names:
            return
        self.shot_names.add(name)
        if not self.window:
            from credit_capture import WINDOW_OWNER, WINID_JS
            found = subprocess.run(['osascript', '-l', 'JavaScript', '-e', WINID_JS, WINDOW_OWNER], capture_output=True, text=True, check=False)
            self.window = found.stdout.strip() or '0'
        subprocess.Popen(['screencapture', '-x', '-o', '-l', self.window, os.path.join(self.shots, name + '.png')])
        if self.state_slot and name.startswith(STATE_SHOTS):
            from state_capture import keep_state
            keep_state(self.p, self.state_slot, os.path.join(self.shots, name + '.p2s'))

    def one_frame(self, bits: int, words: tuple[int, ...] = PAD_WORDS) -> int:
        """`bits` on the pad's `words` for the logic of one frame: written on end from the vsync's count to PRESS_TAIL after it (the game
        reads the pads at the frame's start and its tasks right after, so that a single write is lost nearly always).  The frame."""
        f0 = u32(self.read(FRAMES, 4))
        until = 0.0
        while not until or time.time() < until:
            self._write([(PAD1 + PAD_STRIDE * self.player + o, bits) for o in words])
            if not until and u32(self.read(FRAMES, 4)) != f0:
                until = time.time() + PRESS_TAIL
        self.pad(0)
        self.presses.append((f0 + 1, bits | (0 if words == PAD_WORDS else HELD_ONLY)))
        return f0 + 1

    def press(self, bits: int, seen: Any) -> None:
        """`bits` pressed for one frame, again until `seen()` changes."""
        was = seen()
        for _ in range(4):
            self.one_frame(bits)
            self.hold_idle(0.0)
            t0 = time.time()
            while time.time() - t0 < PRESS_WAIT:
                self.hold_idle(0.0)
                if seen() != was:
                    self.hold_idle(0.15)
                    return
        log.warning('the press %x changed nothing', bits)

    def hold_idle(self, seconds: float) -> None:
        """Polls on idle pads for `seconds` (one at least)."""
        t0 = time.time()
        while True:
            self.sample('results', with_run=True)
            self.pad(0)
            self.free()
            if time.time() - t0 >= seconds:
                return

    def last_of(self, key: str) -> Any:
        """What the newest frame with `key` holds of it."""
        for k in sorted(self.folder.frames, reverse=True)[:30]:
            if self.folder.frames[k].get(key):
                return self.folder.frames[k][key]
        return None

    def results(self, seconds: float) -> None:
        """Scene 0x36: the summary, its name entry and the ranking name entry, typed on the player's pad, until the scene goes."""
        t0, polls, typed, ranked = time.time(), 0, 0, 0
        cut = set()
        while time.time() - t0 < seconds and self.scene() == SCENE_RESULTS:
            if polls % RESCAN_POLLS == 0:
                self.scan()
            polls += 1
            self.hold_idle(0.0)
            entry = self.last_of('entry') if 'entry' in self.tracked.values() else None
            rank = (self.last_of('rank_in') or [None, None])[self.player]
            summary = self.last_of('summary')
            if summary:
                self.shoot('summary_%d' % summary[-1][0])
            if self.cuts and summary and summary[-1][0] in CUT_STATES and summary[-1][0] not in cut:
                cut.add(summary[-1][0])                  # inside its lock (nothing), then after it
                self.one_frame(PAD_START)
                while (self.last_of('summary') or [[0, 0, 0, 0]])[-1][3] > 0:
                    self.hold_idle(0.0)
                self.press(PAD_START, lambda: (self.last_of('summary') or [[0]])[-1][0])
            if entry and entry[-1][0] == 1 and entry[-1][3] is not None and typed < len(TYPED):
                if typed == len(TYPED) - 1:
                    self.shoot('entry')
                self.press(TYPED[typed], lambda: [pressed_words(e) for e in (self.last_of('entry') or [])[-1:]])
                typed += 1
            elif rank and rank[0] > 0 and rank[5] == 1 and ranked < len(RANK_TYPED):
                self.shoot('rank_in')
                self.press(RANK_TYPED[ranked], lambda: [(self.last_of('rank_in') or [None, None])[self.player][k] for k in (5, 7, 14)])
                ranked += 1
                if ranked == 2:                          # the first DOWN goes on held: the repeat
                    for _ in range(RANK_HELD[1]):
                        self.one_frame(RANK_HELD[0], PAD_WORDS[:1])
                        self.hold_idle(0.0)

    def run_legend(self, seconds, fight=0.0, ends=('perfect',), exp=0):
        self.start_run()
        t0 = time.time()
        polls = 0
        last = None
        killed = set()
        started = {}                                     # battle -> when its fight began
        rng = random.Random(1)
        mash = 0
        while time.time() - t0 < seconds:
            g = decode_g(self.read(G, G_SIZE))
            key = (g[0], g[4])
            changed = key != last
            if polls % RESCAN_POLLS == 0 or changed:
                kinds = set(self.tracked.values())
                self.scan()
                changed = changed or set(self.tracked.values()) != kinds
            last = key
            polls += 1
            if self.scene() == SCENE_RESULTS:
                self.results(seconds - (time.time() - t0))
                break
            if g[0] == 2 and g[1] >= LOAD_SHOT:
                self.shoot('b%d_load' % g[3])
            elif g[0] == 1 and g[4] == 2 and g[5] >= FIGHT_SHOT:
                self.shoot('b%d_fight' % g[3])
            elif g[0] == 1 and g[4] == 5 and g[5] >= RESULT_SHOT:
                self.shoot('b%d_result' % g[3])
            if g[4] in (2, 3) and g[0] == 1:             # the fight
                if exp and g[3] == BATTLES and BATTLES not in started:
                    self._write([(RUN + o, exp) for o in RUN_EXP])
                begun = started.setdefault(g[3], time.time())
                end = end_of(g[3], ends)
                over = time.time() - begun >= fight
                out = end in ('ring', 'lost') and over and g[3] not in killed
                flags = u32(self.read(FIGHTERS[out_side(end, self.player)] + F_RING_OUT, 4)) if out else 0
                writes = fight_writes(end, g[4], over, g[3] in killed, fight > 0, flags, self.player)
                if self.skills and fight and not over:
                    writes = writes + ability_writes()
                if writes:
                    self._write(writes)
                if over:
                    killed.add(g[3])
                if end == 'time' and over:
                    self.pad(0)
                elif fight:
                    if polls % MASH_POLLS == 0:
                        mash = rng.choice(MASH)
                    self.pad(mash)
                else:
                    self.pad(PAD_A | (PAD_LEFT if self.player else PAD_RIGHT) if polls % 6 < 3 else 0)
            else:
                self.pad(0)
            self.free()
            self.sample('battle', with_run=self.karma or polls % RUN_POLLS == 0 or changed)
        frames = self.folder.result()
        attach_presses(frames, self.presses)
        return frames


def attach_presses(frames: list, presses: list) -> None:
    """Each press (frame, bits) into `pads` of the first frame at or after it."""
    k = 0
    for at, bits in presses:
        while k < len(frames) and frames[k]['frame'] < at:
            k += 1
        if k < len(frames):
            frames[k].setdefault('pads', []).append(bits)


def connect(tries=120):
    """PINE, once a read answers: no socket before the emulator runs (OSError), failed reads while its VM starts
    (RuntimeError)."""
    from pine_dump import Pine
    for _ in range(tries):
        p = None
        try:
            p = Pine(None)
            s32(Driver(p).read(SCENE, 4))
            return p
        except (OSError, RuntimeError):
            if p is not None:
                p.close()
            time.sleep(2)
    raise SystemExit('no PINE connection')


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--seconds', type=float, default=160.0, help='the polling time from the first battle on')
    c.add_argument('--out', required=True)
    c.add_argument('--karma', action='store_true', help='also KARMANBO\'s statistics, queue and texts')
    c.add_argument('--skills', action='store_true', help='also the skills\' tasks; with --fight both fighters\' ability fields raised')
    c.add_argument('--fight', type=float, default=0.0, help='seconds of random pads a bout before the computer\'s life is 1.0')
    c.add_argument('--ends', default='perfect', help='how the battles end, in turn, comma-separated: %s' % ', '.join(ENDS))
    c.add_argument('--player', type=int, choices=(1, 2), default=1, help='the player that joins')
    c.add_argument('--exp', type=int, default=0, help='the run\'s EXP from battle 8\'s fight on (0: its own)')
    c.add_argument('--cuts', action='store_true', help='Start on the summary\'s slide, count and hint, once inside the lock and once after it')
    c.add_argument('--shots', default='', help='a folder for the window pictures')
    c.add_argument('--state', type=int, default=0, help='with --shots: a save-state slot for the states of the summary\'s pictures')
    r = sub.add_parser('reduce')
    r.add_argument('raw')
    r.add_argument('--out', required=True)
    m = sub.add_parser('summary')
    m.add_argument('capture')
    a = ap.parse_args(argv)
    logging.basicConfig(level=logging.INFO, format='%(message)s')
    if a.cmd == 'capture':
        ends = tuple(a.ends.split(','))
        if not set(ends) <= set(ENDS):
            ap.error('--ends: unknown name in %s' % a.ends)
        p = connect()
        d = Driver(p, a.karma, a.player - 1, a.skills)
        d.cuts = a.cuts
        if a.shots:
            os.makedirs(a.shots, exist_ok=True)
            d.shots = a.shots
            d.state_slot = a.state
        try:
            frames = d.run_legend(a.seconds, a.fight, ends, a.exp)
        finally:
            p.close()
    elif a.cmd == 'reduce':
        with open(a.raw) as fh:
            frames = reduce(json.load(fh))
    else:
        with open(a.capture) as fh:
            for line in summary(json.load(fh)):
                print(line)
        return 0
    with open(a.out, 'w') as fh:
        json.dump(frames, fh)
    log.info('%d frames -> %s', len(frames), a.out)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
