#!/usr/bin/env python3
"""Ground-truth capture of the motion system (docs/07-fighter-state-and-move-system.md section 6, docs/formats/animation.md 2.3)
from a running PCSX2x6 via PINE (tools/pine_dump.py): the state the motion-script VM reads and writes, one frame at a time.

Per frame, once both fighters' task counters (+0x4388) moved on, the tool waits STEP_DELAY and reads until two reads in a row
agree with the counter unchanged (`settle`, at most SETTLE: the tick's remaining tasks are done): the ranges FIGHTER_RANGES of both fighter objects (motion channels +0x08 / +0x410, clip players +0x820,
pose layers +0x1940, the collision pass's ground contacts +0x1f30 (queries 86 / 87), the trail weights +0x2018, pad fields
+0x22c0, status flags +0x2370, values +0x2574, the input caches +0x2744 and history +0x2a8c, combat +0x39b4, the bone heights
over the floor cached by query 30 (+0x4018), script context and physics +0x4250, the first 8 slots of the three matrix
arrays +0x54d0 + 0x4000 k (+0xb90 the current one: the hips for TURN_TO_TARGET, the root for ANCHOR_POSE)) and GLOBAL_RANGES (A10 addresses: the frame-rate words 0x399558..0x39957c, the random
generators' states 0x3db670..0x3db6b4 / 0x522618..0x523044 (remake/engine/game_rng.gd), battle phase 0x419d28, the VM's flags
0x423994..0x4239a0, the script registers 0x423a40, the throw owner 0x5239d8).  A frame is kept only if two reads agree before the
next tick starts (the matrices, the vsync counters and the random states are read once after, other threads touch them).  Until
2026-11-25 the tool read twice after a fixed 3 ms (~80..98 % of the frames kept); that day the emulator ran its ticks in bursts
(median 6.5 ms apart at ~53 frames/s) and the fixed wait kept 118 of 300 frames, the settle loop 299 of 300 (median 1.8 ms after
the 1 ms wait).  Each fighter / the globals are one byte string with the ranges back to back, zlib + base64.  Once per bout (other fighter ids or tables): the KH11 motion table of each fighter (+0x4274) and the
clip packs of the five banks (+0x427c + 4 bank; 1..3 = a5/0000's pack in a bout, 4 = a5/0003's, Ivy's) are matched against the a5 files (`--a5`;
with `--world` each frame also keeps `view`: the render context's two view matrices (the swap buffers' +0x40: the current one
first, `view_state`) and its eye +0x480, which turn a launched body with the stick (FUN_001e6e10), and `act`: the activity words +0xc of the hit shapes, and `body`: the world centres of the body
spheres (+0x30 of the list +0x200's shapes, as the body push left them), read right after the frame;
frame `set` indexes `tables`), so the check (remake/tests/test_motion_vm.gd) loads the same data from the DVD.  B03 data =
A10 data - 0x600 (docs/10-b03-differences.md).

`--ai --a1 DIR` adds the computer players' state (07-fighter-state-and-move-system.md 1.6, 06-combat-logic.md 9): the AI
generators' indices and both brains (A10 0x44c300 .. 0x44f8e0 = B03 0x44bd00 .. 0x44f2e0), the per-side pad histories, fighter
words and move memory (A10 0x452d40 .. 0x453280), the libc `rand` state (A10 0x4b0b90 = B03 0x4b0590, read once after the frame
like the other generators), each fighter's command-file pointer and ready flag (+0x3de0 / +0x3de4) and its battle statistics
block (+0x46c8 .. +0x4e9b, 06-combat-logic.md section 12); per set and fighter
`cmd` = {addr, size, a1, exact}: the command file in memory matched against the a1 files (`--a1`, slot = fighter id x 8),
matched once more when the ready flag is up and the match is not exact or not the slot of the fighter's resource id +0x2322
(a buffer may still hold the last bout's file when the set starts).  The summary adds per side the frames the AI ran and the
actions (+0x151c), keys (+0x1a24) and levels seen.  `--training` starts a training bout (the mode select's TRAINING) and
captures it CPU mode by CPU mode (TRAINING_MODES: Start + right until the computer's type and level are the mode's), the human
side pressing TRAINING_PADS.  `--standard` first starts a Standard run with tools/results_capture.py's
driver (free play, Start until the mode select, its cursor on STANDARD, A until a Standard bout loads; up to five minutes of
boot; the a5 / a1 indexes are built before it, so the first bout's load is captured) and captures its bouts: the human side
gets no input, the computer plays with the Standard mode's levels (06-combat-logic.md 9.8).

`--ai-actions 0x6,0xb,...` (B03, with --ai) makes the listed actions common: once a set's command file is matched, the pairs of
the event entries whose key some table of the game's tactics (AI_TACTICS) gives one of these actions are overwritten in memory
with those actions alone (section 2, the table of tactic 0, which an attract bout keeps; action_patch); `cmd['patch']` =
[[offset, hex], ...] holds what was written, so the checks put the same bytes into the DVD's file.  Data only, no code.  `--ai-any-key` gives every
key's entry the listed actions, its own ones first, for actions whose own keys are rare (a ring edge, a jump).

`--ability` (B03, an attract bout) writes both fighters' ability fields after every frame (write_abilities), so the ability
events of 06-combat-logic.md 12.1 act, and once per set both lives, at the fight's start.

`--joints` adds the chained weapons' joint springs (formats/model.md 5.6 "Chained weapons": Maxi, Ivy, Aurelia, Li Long): each
fighter's spring context head +0xbc0 .. +0xbf0 (its chain lists, the joint springs' mode +0xbdc and weight +0xbe4), its reset
request +0x22a0 and the floor / pause words (A10 0x4e50f8 .. 0x4e5108), and per frame `j`: every joint-spring object
(swing_capture.JOINT_SIZE bytes) of both fighters' weapon chain lists, P1's then P2's, in the settled read, at the addresses of
`joint_layouts[frame['joints']]` (swing_capture.discover, run again when a weapon list head +0xbd4 moves; a failed walk is
retried every JOINT_RETRY frames, its frames without `j`).

A frame is read once its tick is over (`tick_done`: sc3_frame's idle wait or the VSync wait behind it), so no frame is torn; a
capture taken so holds `whole`: true.

`--exact` (B03, with --ai) adds the random generators' states each side's AI step started from (`rng1` / `rng2`: SNAP_RANGES of
tools/pad_script.py, whose stub copies them on its way to the AI's dispatcher; `rng_ranges`), which no read between the ticks can
tell: the idle wait draws them until the tick starts.  Like `--pads` it needs a fresh emulator: the stub goes in before the
first bout.  A frame's `lost` holds those of the ticks before it that no read settled in (31 back at most) and both fighters' pad
words of these ticks (`pad1` / `pad2`): what a player pressed in them.

`--shake` adds the camera views object 0x445820 .. 0x4458f0 with its shake's state (05-rendering-audio-ui.md 3.2 "The shake").

`--pads FILE:NAME[,NAME...]` (B03 only) runs scenarios of tools/pad_script.py, one attract bout each, into one capture (a set
per bout): the stub replaces the AI's pads of the scripted sides,
the scenario's stage (and fighters, written at the same moment) is forced, the life scale is set to the plain one once the
bout's intro phase runs (the capture starts there), and the script is cleared after the capture.  The first `--pads` run of an
emulator session must start before the first bout (tools/pad_script.py `install`).  Without `--frames` a bout is captured for
its longest script plus PAD_MARGIN frames.  The capture keeps `pads`, one entry per scenario (its sets, the tables and the
stub's counters); the summary compares the scripted sides' hold words with the tables.

    python3 -I tools/motion_capture.py capture --a5 work/dvd/ex/a5 --frames 600 --out work/captures/motion_attract.json [--build B03]
        [--force STAGE [--layout N]] [--pads tools/pad_scenarios.json:NAME[,NAME...]] [--world] [--ai --a1 work/dvd/ex/a1]
        [--ai-actions 0x6,0xb,... [--ai-any-key]] [--ability] [--joints] [--standard | --training]
    python3 -I tools/motion_capture.py summary work/captures/motion_attract.json

An `--out` that ends in `.sc3cap` is written packed (tools/capture_pack.py, about a quarter of the json; `unpack` gives the json the
tests read); `summary` reads both.
"""
import argparse
import base64
import hashlib
import json
import os
import struct
import sys
import time
import zlib
from collections import Counter
from typing import Any

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import capture_pack  # noqa: E402
from chunks import split  # noqa: E402
import pad_script as P  # noqa: E402
from pine_dump import Pine  # noqa: E402
import swing_capture as SW  # noqa: E402
from swing_capture import BUILDS as FIGHTERS, F_COUNTER, Batch, read  # noqa: E402

DATA_SHIFT = {'A10': 0, 'B03': -0x600}
FIGHTER_RANGES = [(0x0000, 0x0ba0), (0x1940, 0x1d60), (0x1f30, 0x20b0), (0x22c0, 0x3c30), (0x4000, 0x41b0),
                  (0x4250, 0x4540), (0x5250, 0x5370), (0x54d0, 0x56d0), (0x94d0, 0x96d0), (0xd4d0, 0xd6d0)]
GLOBAL_RANGES = [(0x399540, 0x3995a0), (0x3db600, 0x3db700), (0x419c80, 0x41a800), (0x41ad00, 0x41ad10), (0x423980, 0x424a90), (0x522600, 0x523080), (0x5239c0, 0x523a40)]
# --world (06-combat-logic.md 8.0): the whole matrix arrays (32 slots), the collision owner +0x3df0 (lists +0x200 / +0x210, body
# radius / mass +0x40c..), the pose object's size scales +0x1540 (+0x3c0 / +0x3c4) and the stage push's tables and state
WORLD_FIGHTER = [(0x0000, 0x0ba0), (0x1540, 0x1560), (0x1940, 0x20b0), (0x22c0, 0x3c30), (0x3df0, 0x41b0),
                 (0x4250, 0x4640), (0x5250, 0x5370), (0x54d0, 0x5cd0), (0x94d0, 0x9cd0), (0xd4d0, 0xdcd0)]
# (the pose object's leg chains and plants +0x1d60 .. +0x1f30 and the feet's plant state +0x4540 .. +0x4640 since motion_world3:
# 06-combat-logic.md 8.0.6)
WORLD_GLOBAL = GLOBAL_RANGES + [(0x424a90, 0x424e00), (0x425be0, 0x426a60), (0x465cb8, 0x465cc8), (0x53c910, 0x53c930)]
# (the last two: the weapon tip's wall and grass frames and last places, FUN_00281d30, 06-combat-logic.md 8.0.10; captures since
# 2026-12-25 hold them)
# --ai (A10 addresses like GLOBAL_RANGES): the AI generators' indices 0x44c300 / 0x44c304 and both brains 0x44c328 + side x
# 0x1ad8; the pad histories 0x452d40 + side x 0xd0, the per-side fighter words 0x452ee8 + side x 0x14, the move memory 0x452f30
# (2 sides x 0x180 + 0x18); the libc rand state 0x4b0b90 (07-fighter-state-and-move-system.md 1.6)
AI_GLOBAL = [(0x44c300, 0x44f8e0), (0x452d40, 0x453280), (0x4b0b90, 0x4b0b98)]
AI_FIGHTER = [(0x3de0, 0x3df0), (0x46c8, 0x4e9c)]    # the command file's pointer and flag; the battle statistics block
AI_INDEX, BRAIN, BRAIN_SIZE = 0x44c300, 0x44c328, 0x1ad8
# --joints: the spring context head (chain lists, the joint springs' mode / weight) and the reset request; the floor / pause words
JOINT_FIGHTER = [(0x0bc0, 0x0bf0), (0x22a0, 0x22c0)]
JOINT_GLOBAL = [(0x4e50f8, 0x4e5108)]
# --shake: the camera views object with its shake (+0x70 .. +0xcb, FUN_00227bd0; 05-rendering-audio-ui.md 3.2 "The shake")
SHAKE_GLOBAL = [(0x445820, 0x4458f0)]
# --world, the frame's `view`: the render context *(A10 0x398a08), its swap buffers +0x440 (current) / +0x444 (the frame before's;
# FUN_0012a090 [B03]), the view matrix at each one's +0x40, the eye +0x480
G_CONTEXT, CTX_BUFFERS, BUFFER_VIEW, CTX_EYE = 0x398a08, 0x440, 0x40, 0x480
F_WEAPON_LIST = SW.F_CTX + SW.CTX_WEAPON_CHAINS          # the weapon chain list's head (the joint springs hang there)
JOINT_RETRY = 30                                         # frames between two walks of a list that failed
LIBC_RAND = 0x4b0b90
F_CMD, F_READY, F_SIDE, F_TYPE, F_INPUT = 0x3de0, 0x3de4, 0x22c0, 0x2318, 0x238e
F_RESOURCE, CMD_SLOT = 0x2322, 8          # the resource id (s16); its command file is a1 slot id x 8
B_ACTION, B_KEY, B_LEVEL, B_LEVEL2, B_TACTIC = 0x151c, 0x1a24, 0x15fc, 0x1604, 0x160c
CMD_SECTIONS, CMD_MAX = 7, 0x40000      # a1 command file: u32 7, u32 offsets[8] (the last = the size), formats/root-a1-data-tables.md 3.1
CMD_EVENTS, CMD_TACTICS = 2, 5          # the sections: tactic 0's event table; the tactics' tables, tactic t's at t - 1
EVENTS_KEYS, EVENTS_FIRST, EVENT_SIZE = 8, 0x10, 0x12   # a table: u16 keys, u16 pairs an entry (7), entries {u16 key, (action, weight) ...}
AI_TACTICS = (0, 1, 3, 4, 5, 6, 8, 9, 0xb, 0xc, 0xd)   # the tactics the game sets (sc3_ai_set_tactic's callers); never 2, 7, 0xa, 0xe, 0xf
ACTION_WEIGHT = 0xf0                      # --ai-actions: each written action's weight (the fallbacks past the pairs weigh 160 at most)
# --ability: the fields +0x14 .. +0x44 of the ability block (09 section 4): the chances 1.0 (the game draws up to ~2000 MRG numbers
# a tick, so the one-step cannot follow a roll below 1), the knock-back factor 1.5, the shares 0.1; the weapon scale +0x1c stays 1
ABILITY_BLOCK = 0x26f0 + 0x14
ABILITIES = (0.1, 0.1, 1.0, 1.5, 1.0, 1.0, 0.1, 1.0, 0.1, 0.1, 1.0, 1.0, 1.0)
ABILITY_LIFE = 230.0
AI_TYPES = (2,) + tuple(range(0x2e, 0x41))   # control types the AI step FUN_00231650 serves (07 3.3)
OWNER, LISTS = 0x3df0, (0x200, 0x210)       # collision owner and its shape lists (next +0x10)
SHAPE_SIZE, SHAPE_CAP = 0x90, 64
SHAPE_CENTRES = 0x30                       # a sphere's world centre (+0x30, 16 bytes) and the last one (+0x40) the shape update keeps
F_KH11, F_PACKS = 0x4274, 0x427c          # motion table (KH11 chunk 0), clip pack per bank (id >> 12)
VOLATILE = (0x54d0, 0x94d0, 0xd4d0)        # the matrix arrays change after the tick too (not part of the stability test)
LOOSE = (0x399540, 0x3db600, 0x522600, LIBC_RAND)  # frame-rate / vsync counters and the random generators: other threads draw at any time
TICK_WORDS = (0x39954c, 0x399590, 0x3db688)   # the frame state's word (its s8 at +1), the VSync counter, the idle wait's copy of it
BANKS = 5
MATCH = 0x400                             # bytes compared to identify a KH11 table / clip pack among the a5 files
PAD_MARGIN = 240                          # frames captured past a scenario's longest script (the intro phase is ~120)
DEFAULT_FRAMES = 600
STEP_DELAY = 0.001                        # s after both counters moved before the first read (PINE reads race the EE)
SETTLE = 0.012                            # s the reads may take to agree: the tick's remaining tasks (world step, feet, AI) ran


def u32(b, o):
    return struct.unpack_from('<I', b, o)[0]


def fighter_ranges(world: bool = False, ai: bool = False, joints: bool = False) -> list[tuple[int, int]]:
    """The fighter ranges a capture reads (the --ai / --joints ones appended: older captures keep their layout)."""
    return (WORLD_FIGHTER if world else FIGHTER_RANGES) + (AI_FIGHTER if ai else []) + (JOINT_FIGHTER if joints else [])


def global_ranges(world: bool = False, ai: bool = False, joints: bool = False, shake: bool = False) -> list[tuple[int, int]]:
    return (WORLD_GLOBAL if world else GLOBAL_RANGES) + (AI_GLOBAL if ai else []) + (JOINT_GLOBAL if joints else []) \
        + (SHAKE_GLOBAL if shake else [])


def joint_layout(pine, build) -> list[list[int]] | None:
    """Both fighters' joint-spring objects (swing_capture.discover: their chain lists walked), or None when a walk failed (an
    object of another class: a list read while the context is being built)."""
    try:
        return [SW.discover(pine, build, k, poll=0)['joints'] for k in (1, 2)]
    except RuntimeError as e:
        print('joint springs not read: %s' % e, file=sys.stderr)
        return None


def pack(b):
    return base64.b64encode(zlib.compress(b, 6)).decode('ascii')


def unpack(s):
    return zlib.decompress(base64.b64decode(s))


def a5_index(a5dir):
    """{(chunk, first MATCH bytes): a5 slot} of every a5 file's chunks 0 (KH11) and 1 (clip packs)."""
    out = {}
    for name in sorted(os.listdir(a5dir)):
        if not name.endswith('.bin'):
            continue
        with open(os.path.join(a5dir, name), 'rb') as f:
            try:
                ch = split(f.read(), strict=False)
            except ValueError:
                continue
        for k in (0, 1):
            if len(ch) > k and len(ch[k]) >= MATCH:
                out.setdefault((k, ch[k][:MATCH]), int(name[:-4]))
    return out


def a1_index(a1dir: str) -> dict[str, int]:
    """{sha1 of the file: a1 slot} of every command file of the a1 files (slot = fighter id x 8)."""
    out = {}
    for name in sorted(os.listdir(a1dir)):
        if name.endswith('.bin') and name[:-4].isdigit() and int(name[:-4]) % 8 == 0:
            with open(os.path.join(a1dir, name), 'rb') as f:
                out.setdefault(hashlib.sha1(f.read()).hexdigest(), int(name[:-4]))
    return out


def cmd_file(pine, fighter: int, index: dict[str, int]) -> dict[str, Any]:
    """The fighter's command file (+0x3de0) matched against the a1 files: {addr, size, a1 slot or None, exact}.  `exact` is
    False when the container header is not a command file's (not loaded yet, or another buffer)."""
    a = u32(read(pine, fighter + F_CMD, 4), 0)
    out: dict[str, Any] = dict(addr=a, size=0, a1=None, exact=False)
    if not a:
        return out
    head = read(pine, a, 4 + 4 * (CMD_SECTIONS + 1))
    size = u32(head, 4 + 4 * CMD_SECTIONS)
    if u32(head, 0) != CMD_SECTIONS or not 0 < size <= CMD_MAX:
        return out
    slot = index.get(hashlib.sha1(read(pine, a, size)).hexdigest())
    out.update(size=size, a1=slot, exact=slot is not None)
    return out


def event_tables(data: bytes) -> dict[int, dict[int, list[tuple[int, int, int]]]]:
    """A command file's event tables: tactic -> {key: [(the pair's offset in the file, action, weight), ...]} (the first entry of a
    key, the one think finds)."""
    out = {}
    tactics = u32(data, 4 + 4 * CMD_TACTICS)
    starts = {0: u32(data, 4 + 4 * CMD_EVENTS)}
    starts.update({t: tactics + u32(data, tactics + 4 * t) for t in AI_TACTICS if 0 < t <= u32(data, tactics)})
    for t, at in starts.items():
        keys, pairs = struct.unpack_from('<2H', data, at + EVENTS_KEYS)
        if 2 + 2 * pairs > EVENT_SIZE or at + EVENTS_FIRST + keys * EVENT_SIZE > len(data):
            continue                                  # a1 slot 296's section 5 holds no tables
        tab: dict[int, list[tuple[int, int, int]]] = {}
        for i in range(keys):
            e = at + EVENTS_FIRST + i * EVENT_SIZE
            tab.setdefault(struct.unpack_from('<H', data, e)[0], [
                (e + 2 + 2 * p, data[e + 2 + 2 * p], data[e + 3 + 2 * p]) for p in range(pairs)])
        out[t] = tab
    return out


def action_patch(data: bytes, actions: tuple[int, ...], any_key: bool = False) -> list[tuple[int, bytes]]:
    """The writes that leave the entries of tactic 0's table only `actions`: for every key that one of the tactics' tables gives
    some of them (weight above 0), its pairs become those actions (as many as fit), each at ACTION_WEIGHT, the rest 0.
    `any_key`: every key takes the rest of the actions after its own, each key from the next one on."""
    tabs = event_tables(data)
    out = []
    for i, (key, pairs) in enumerate(tabs[0].items()):
        want = [a for a in actions if any(a == b and w for tab in tabs.values() for _, b, w in tab.get(key, []))]
        if any_key:
            want += [a for n in range(len(actions)) if (a := actions[(i + n) % len(actions)]) not in want]
        want = want[:len(pairs)]
        if want:
            new = b''.join(bytes([a, ACTION_WEIGHT]) for a in want).ljust(2 * len(pairs), b'\0')
            out.append((pairs[0][0], new))
    return sorted(out)


def write_patch(pine, addr: int, patch: list[tuple[int, bytes]]) -> list[list[Any]]:
    """Write an action_patch over the command file at `addr`; returns it as the capture keeps it."""
    ops = [bytes([P.WRITE8]) + struct.pack('<IB', addr + o + i, v) for o, new in patch for i, v in enumerate(new)]
    for i in range(0, len(ops), P.WRITE_BATCH):
        pine.call(b''.join(ops[i:i + P.WRITE_BATCH]))
    return [[o, new.hex()] for o, new in patch]


def write_abilities(pine, lives: bool) -> None:
    """--ability: both fighters' ability fields ABILITIES written into their blocks; `lives` puts both lives at ABILITY_LIFE too
    (the attract deals no damage at a full life, docs/09 9.1)."""
    for f in FIGHTERS['B03']['fighters']:
        P.write_words(pine, f + ABILITY_BLOCK, [struct.unpack('<I', struct.pack('<f', v))[0] for v in ABILITIES])
        if lives:
            pine.write32(f + P.F_LIFE, struct.unpack('<I', struct.pack('<f', ABILITY_LIFE))[0])


def tables(pine, fighter, index) -> dict[str, Any]:
    """The fighter's motion table and bank packs: {kh11: [address, a5 slot], packs: [[address, a5 slot], ...]}."""
    head = read(pine, fighter + F_KH11, 4) + read(pine, fighter + F_PACKS, 4 * BANKS)
    kh = u32(head, 0)
    out = dict(kh11=[kh, index.get((0, read(pine, kh, MATCH))) if kh else None], packs=[])
    for b in range(BANKS):
        p = u32(head, 4 + 4 * b)
        out['packs'].append([p, index.get((1, read(pine, p, MATCH))) if p else None])
    return out


def shapes(pine, fighter):
    """The fighter's collision shape objects (CHAR chunk 1, formats/model.md 7.1) along the owner's lists +0x200 and +0x210:
    {list offset: [[address, base64 0x90 bytes], ...]} (the chain follows +0x10)."""
    out = {}
    for lst in LISTS:
        a, chain = u32(read(pine, fighter + OWNER + lst, 4), 0), []
        while a and len(chain) < SHAPE_CAP:
            b = read(pine, a, SHAPE_SIZE)
            chain.append([a, base64.b64encode(b).decode('ascii')])
            a = u32(b, 0x10)
        out['0x%x' % lst] = chain
    return out


def shape_state(pine, bout, p1, counter, shift):
    """(act, body) of the frame just read: `act` = the words +0xc..+0xf (u16 active, u8 type, u8 layer) of every shape of both
    fighters' lists +0x210 (in the set's order), as hex per fighter (06-combat-logic.md 8.0.5: the activity changes per motion);
    `body` = the 32 bytes at +0x30 of every shape of the lists +0x200 (the world centre and the previous one the shape update
    keeps): only the body push updates these, so they hold the spheres as it saw them, before its shift and the leg IK
    (docs/08 5.1, the ankles' push at set 15 frame 253).  None when the next tick started meanwhile (regression: the counter
    alone, which moves in the middle of a tick, let the next push's spheres through, one frame in three bouts)."""
    b = Batch()
    for k, t in enumerate(bout):
        for i, (a, _) in enumerate(t['shapes'].get('0x%x' % LISTS[1], [])):
            b.add((k, i), a + 0xc, 4)
        for i, (a, _) in enumerate(t['shapes'].get('0x%x' % LISTS[0], [])):
            b.add((k, 'b', i), a + SHAPE_CENTRES, 0x20)
    r = idle_read(pine, b, p1, counter, shift)
    if r is None:
        return None
    act = [b''.join(r[(k, i)] for i in range(len(t['shapes'].get('0x%x' % LISTS[1], [])))).hex() for k, t in enumerate(bout)]
    body = [b''.join(r[(k, 'b', i)] for i in range(len(t['shapes'].get('0x%x' % LISTS[0], [])))).hex() for k, t in enumerate(bout)]
    return act, body


def view_state(pine, shift: int) -> str | None:
    """The render context's current view matrix, the other buffer's and the eye (64 + 64 + 16 bytes, packed); None when the buffers
    swapped while they were read."""
    ctx = u32(read(pine, G_CONTEXT + shift, 4), 0)
    if not ctx:
        return None
    heads = read(pine, ctx + CTX_BUFFERS, 8)
    b = Batch()
    for i in range(2):
        b.add(i, u32(heads, 4 * i) + BUFFER_VIEW, 64)
    b.add('eye', ctx + CTX_EYE, 16)
    b.add('heads', ctx + CTX_BUFFERS, 8)
    r = b.run(pine)
    return pack(r[0] + r[1] + r['eye']) if r['heads'] == heads else None


def tick_words(b: Batch, shift: int) -> None:
    """The words that tell a finished tick (`tick_done`), added to batch `b`."""
    for a in TICK_WORDS:
        b.add(('tick', a), a + shift, 4)


def tick_done(r: dict[Any, bytes]) -> bool:
    """Whether the tick was over when batch `r` read its `tick_words`: sc3_frame waits for its frame time (its idle wait stored the VSync counter,
    FUN_00155520) or for the VSync after it (the frame state below 0).  The next tick begins in that second wait (its first step
    counts the VSync counter on) and has moved the wind root when the VSync comes, but never a fighter's words (0 of 1173 ticks of a
    bout): `tick_end` is for the rest.  Regression: two equal reads alone let ticks through that stood still
    between them, torn frames in the AI's captures (docs/07 1.7 "Frames read inside the tick")."""
    state, vsync, idle = (r[('tick', a)] for a in TICK_WORDS)
    return struct.unpack_from('<b', state, 1)[0] < 0 or idle == vsync


def tick_end(pine, shift: int = -0x600) -> bytes:
    """Waits for the end of the tick that runs; its VSync count, which the next tick's first step counts on (FUN_0012fd70) before the
    VSync itself comes.  The end: the idle wait has stored the count, or (a tick with no time left) the frame state goes below 0
    while the count is still the one it ran at.  Regression: the state alone took the next tick's start for the wait, and the
    wind root was read between its two new emitters (load_tasks0074.json).  `shift`: the build's data shift (B03)."""
    ran = None
    while True:
        b = Batch()
        tick_words(b, shift)
        r = b.run(pine)
        state, vsync, idle = (r[('tick', a)] for a in TICK_WORDS)
        if struct.unpack_from('<b', state, 1)[0] >= 0:
            ran = vsync
        if idle == vsync or ran == vsync and struct.unpack_from('<b', state, 1)[0] < 0:
            return vsync


def idle_read(pine, b: Batch, p1: int, counter: int, shift: int) -> dict[Any, bytes] | None:
    """Batch `b` read once, None unless the tick `counter` was over and the next one not begun when its last word was read: what the
    idle wait changes itself (the generators) or no second read confirms."""
    tick_words(b, shift)
    b.add('c', p1 + F_COUNTER, 4)
    r = b.run(pine)
    return r if tick_done(r) and u32(r['c'], 0) == counter else None


def settle(pine, b: Batch, counter: int) -> dict[Any, bytes] | None:
    """Reads batch `b` (its key 'c' = P1's counter, `tick_words` first) until the tick is over and two reads in a row agree with the
    counter still `counter`: that read, or None when the next tick started first or SETTLE passed.  The second read always runs
    (regression: a first read slower than SETTLE gave up without comparing)."""
    t0 = time.time()
    r1 = b.run(pine)
    while True:
        r2 = b.run(pine)
        if u32(r2['c'], 0) != counter:
            return None
        if tick_done(r1) and all(r1[k] == v for k, v in r2.items() if not isinstance(k, tuple) or k[0] != 'tick'):
            return r2
        if time.time() - t0 >= SETTLE:
            return None
        r1 = r2


def snapshots(blocks: dict[int, bytes], counter: int) -> dict[str, str]:
    """The `rng1` / `rng2` of the sides (0, 1) whose snapshot block holds tick `counter`."""
    got = {k: P.snapshot(b, counter) for k, b in blocks.items()}
    return {'rng%d' % (k + 1): pack(snap) for k, snap in got.items() if snap is not None}


def lost_snapshots(pine: Any, kept: int, counter: int) -> dict[str, dict[str, str]]:
    """What the stubs kept of the ticks between the last kept frame `kept` and `counter`, as far back as their rings go (a frame no
    read settled in still tells where its AI steps started and what was pressed): counter -> `rng1` / `rng2`, `pad1` / `pad2` (the
    words +0x22d8 .. +0x22e7 as the first task read them, hex)."""
    ticks = range(max(kept + 1, counter - P.SNAP_RING + 1), counter)
    b = Batch()
    for t in ticks:
        for k in range(2):
            b.add((t, k), P.snapshot_at(k, t), P.SNAP_HEAD + P.SNAP_WORDS)
            b.add((t, k, 'pad'), P.pads_at(k, t), P.PAD_SIZE)
    got = b.run(pine) if ticks else {}
    out = {}
    for t in ticks:
        pads = {'pad%d' % (k + 1): P.pad_record(got[(t, k, 'pad')], t) for k in range(2)}
        kept_words = snapshots({k: got[(t, k)] for k in range(2)}, t) | {name: w.hex() for name, w in pads.items() if w is not None}
        if kept_words:
            out[str(t)] = kept_words
    return out


def capture(pine, build, frames, timeout, index, world=False, on_frame=None, ai_index: dict[str, int] | None = None,
            joints=False, shake=False, actions: tuple[int, ...] = (), any_key=False, exact=False) -> dict[str, Any]:
    """`on_frame(blocks)`: called with each kept frame's blocks {'p1', 'p2', 'g'} (tools/pad_script.py keeps the life scale);
    `ai_index` (a1_index): capture the AI state too (--ai); `joints`: the joint springs (--joints); `shake`: the
    camera shake (--shake); `actions`: the AI's actions made common (--ai-actions), `any_key` under every situation (--ai-any-key); `exact`: the generators at
    each AI step (--exact)."""
    s = DATA_SHIFT[build]
    ai = ai_index is not None
    franges = fighter_ranges(world, ai, joints)
    granges = global_ranges(world, ai, joints, shake)
    p1, p2 = FIGHTERS[build]['fighters']
    sets, key = [], None
    jlays, jcur, jheads, jnext = [], None, None, 0       # joint layouts, the current one's index, the heads it was walked at
    out, unstable, missed, last, t0 = [], 0, 0, None, time.time()
    while len(out) < frames and time.time() - t0 < timeout:
        c = Batch()
        c.add(1, p1 + F_COUNTER, 4)
        c.add(2, p2 + F_COUNTER, 4)
        if joints:
            c.add(3, p1 + F_WEAPON_LIST, 4)
            c.add(4, p2 + F_WEAPON_LIST, 4)
        r = c.run(pine)
        n1, n2 = u32(r[1], 0), u32(r[2], 0)
        if n1 != n2 or n1 == last:
            continue
        if last is not None and n1 > last + 1:
            missed += n1 - last - 1
        last = n1
        if joints and (r[3], r[4]) != jheads and n1 >= jnext:   # a list moved (or the last walk failed): walk them again
            lay = joint_layout(pine, build)
            if lay is None:
                jcur, jheads, jnext = None, None, n1 + JOINT_RETRY
            else:
                jheads = (r[3], r[4])
                if lay not in jlays:
                    jlays.append(lay)
                jcur = jlays.index(lay)
            continue                                 # the walk took the frame's time
        time.sleep(STEP_DELAY)
        b = Batch()
        tick_words(b, s)
        jaddrs = [a for side in jlays[jcur] for a in side] if joints and jcur is not None else []
        for a in jaddrs:
            b.add(('j', a), a, SW.JOINT_SIZE)
        v = Batch()
        for k, f in (('p1', p1), ('p2', p2)):
            for lo, hi in franges:
                (v if lo in VOLATILE else b).add((k, lo), f + lo, hi - lo)
        for lo, hi in granges:
            (v if lo in LOOSE else b).add(('g', lo), lo + s, hi - lo)
        if exact:
            for k in range(2):
                b.add(('rng', k), P.snapshot_at(k, n1), P.SNAP_HEAD + P.SNAP_WORDS)
        b.add('c', p1 + F_COUNTER, 4)                # last: the counter unmoved, all before it is one tick's
        r1 = settle(pine, b, n1)
        if r1 is None:
            unstable += 1
            continue
        rest = idle_read(pine, v, p1, n1, s)
        if rest is None:
            unstable += 1
            continue
        r1.update(rest)
        blk = {k: b''.join(r1[(k, lo)] for lo, _ in (granges if k == 'g' else franges)) for k in ('p1', 'p2', 'g')}
        now = tuple(r1[(k, 0x4250)][F_KH11 - 0x4250:F_PACKS - 0x4250 + 4 * BANKS] + r1[(k, 0x22c0)][0x60:0x64]
                    for k in ('p1', 'p2'))
        if now != key:                               # another bout: the tables moved or other fighters were loaded
            key = now
            sets.append([dict(tables(pine, f, index), **({'shapes': shapes(pine, f)} if world else {}),
                              **({'cmd': cmd_file(pine, f, ai_index)} if ai_index is not None else {})) for f in (p1, p2)])
        if ai_index is not None:
            for k, f in enumerate((p1, p2)):         # the file came in after the set started: match it once more
                t, fb = sets[-1][k], blk['p%d' % (k + 1)]
                own = CMD_SLOT * word(fb, franges, F_RESOURCE, '<h')
                if gword(fb, franges, F_READY) and not t.get('cmd_retried') and (not t['cmd']['exact'] or t['cmd']['a1'] != own):
                    t['cmd'], t['cmd_retried'] = cmd_file(pine, f, ai_index), True
                c = t['cmd']
                if actions and gword(fb, franges, F_READY) and c['exact'] and c['a1'] == own and 'patch' not in c:
                    c['patch'] = write_patch(pine, c['addr'], action_patch(read(pine, c['addr'], c['size']), actions, any_key))
        shapes_now = shape_state(pine, sets[-1], p1, n1, s) if world else None   # before the slow work below
        view = view_state(pine, s) if world else None
        if on_frame:
            on_frame(blk)
        fr: dict[str, Any] = dict(counter=n1, set=len(sets) - 1, **{k: pack(v) for k, v in blk.items()})
        if exact:
            fr.update(snapshots({k: r1[('rng', k)] for k in range(2)}, n1))
            fr['lost'] = lost_snapshots(pine, out[-1]['counter'] if out else n1, n1)
        if jaddrs:
            fr['joints'], fr['j'] = jcur, pack(b''.join(r1[('j', a)] for a in jaddrs))
        if shapes_now is not None:
            fr['act'], fr['body'] = shapes_now
        if view is not None:
            fr['view'] = view
        out.append(fr)
    return dict(build=build, fighters=[p1, p2], fighter_ranges=franges, global_ranges=granges, data_shift=s,
                tables=sets, unstable=unstable, missed=missed, frames=out, whole=True,
                **(dict(rng_ranges=[list(r) for r in P.SNAP_RANGES]) if exact else {}),
                **(dict(ai=dict(brain=BRAIN, brain_size=BRAIN_SIZE, index=AI_INDEX, libc_rand=LIBC_RAND)) if ai else {}),
                **(dict(joint_layouts=jlays, joint_size=SW.JOINT_SIZE) if joints else {}))


def expand(blob, ranges, base=0, size=None):
    """The ranges of a captured block at their offsets in a zero-filled buffer (`base` = the address of offset 0)."""
    size = size or max(hi for _, hi in ranges) - base
    out, pos = bytearray(size), 0
    for lo, hi in ranges:
        out[lo - base:hi - base] = blob[pos:pos + hi - lo]
        pos += hi - lo
    return bytes(out)


def word(blob, ranges, addr, fmt='<i'):
    """A value of a captured block by its address (A10 for the globals, an offset for a fighter); KeyError when not captured."""
    return struct.unpack_from(fmt, blob, _pos(ranges, addr))[0]


def gword(blob, ranges, addr, fmt='<i'):
    """word, None when not captured."""
    try:
        return word(blob, ranges, addr, fmt)
    except KeyError:
        return None


def pad_summary(cap):
    """Per scenario and scripted side: frames of the fight phase inside the script whose hold word is the table's entry at the
    captured phase timer (`same`) or at the timer - 1 (`before`: the timer moved on after the input step)."""
    s, out = cap['data_shift'], []
    for p in cap['pads']:
        frames = [fr for fr in cap['frames'] if p['sets'][0] <= fr['set'] <= p['sets'][1]]
        for k, t in enumerate(p['tables']):
            if not t:
                continue
            n = same = before = 0
            for fr in frames:
                g = unpack(fr['g'])
                ph, tm = (gword(g, cap['global_ranges'], a - s) for a in (P.B03['phase'], P.B03['timer']))
                if ph != P.FIGHT_PHASE or tm is None or not 0 <= tm < len(t):
                    continue
                hold = struct.unpack_from('<I', expand(unpack(fr['p%d' % (k + 1)]), cap['fighter_ranges']), P.F_HOLD)[0]
                n += 1
                same += hold == t[tm]
                before += tm > 0 and hold == t[tm - 1]
            out.append('%s P%d: %d scripted frames captured, hold = table[timer] %d, = table[timer - 1] %d' % (
                p['scenario'], k + 1, n, same, before))
    return out


def ai_summary(cap: dict[str, Any]) -> list[str]:
    """Per fighter: the frames the AI step ran on (control type served by FUN_00231650, ready flag, input flag 0x1e), the
    actions (brain +0x151c) and keys (+0x1a24) by frames, the actions started (changes of the action / key pair) and the
    levels (+0x15fc, +0x1604) seen."""
    franges, granges, out = cap['fighter_ranges'], cap['global_ranges'], []
    for k in (0, 1):
        n = served = 0
        actions, keys, levels, starts = Counter(), Counter(), Counter(), Counter()
        last = None
        for fr in cap['frames']:
            f, g = unpack(fr['p%d' % (k + 1)]), unpack(fr['g'])
            side = struct.unpack_from('<b', f, _pos(franges, F_SIDE))[0]
            typ = struct.unpack_from('<I', f, _pos(franges, F_TYPE))[0]
            n += 1
            if typ not in AI_TYPES or not gword(f, franges, F_READY) or not f[_pos(franges, F_INPUT)] or side not in (0, 1):
                last = None
                continue
            served += 1
            b = BRAIN + side * BRAIN_SIZE
            act, key = gword(g, granges, b + B_ACTION), gword(g, granges, b + B_KEY, '<h')
            actions[act] += 1
            keys[key] += 1
            levels[(gword(g, granges, b + B_LEVEL), gword(g, granges, b + B_LEVEL2))] += 1
            if last is not None and (act, key) != last:
                starts[act] += 1
            last = (act, key)
        out.append('P%d: AI step on %d of %d frames; levels %s' % (k + 1, served, n, ', '.join(
            '%d/%d x%d' % (a, b, c) for (a, b), c in sorted(levels.items()))))
        out.append('    actions by frames: %s' % ', '.join('%#x x%d' % (a, c) for a, c in sorted(actions.items())))
        out.append('    actions started: %s' % ', '.join('%#x x%d' % (a, c) for a, c in sorted(starts.items())))
        out.append('    keys by frames: %s' % ', '.join('%#x x%d' % (a, c) for a, c in sorted(keys.items())))
    return out


def _pos(ranges: list, addr: int) -> int:
    """The offset of `addr` in a block captured over `ranges`."""
    pos = 0
    for lo, hi in ranges:
        if lo <= addr < hi:
            return pos + addr - lo
        pos += hi - lo
    raise KeyError('%#x not captured' % addr)


def merge(caps) -> dict[str, Any]:
    """Captures of consecutive bouts -> one capture, their sets renumbered (`pads` entries keep their sets)."""
    out = caps[0]
    for c in caps[1:]:
        base = len(out['tables'])
        jbase = len(out.get('joint_layouts', []))     # each bout walked its own lists: its frames index past the ones before
        out['tables'] += c['tables']
        out['frames'] += [dict(fr, set=fr['set'] + base, **({'joints': fr['joints'] + jbase} if 'joints' in fr else {}))
                          for fr in c['frames']]
        out['unstable'] += c['unstable']
        out['missed'] += c['missed']
        if 'joint_layouts' in c:
            out.setdefault('joint_layouts', []).extend(c['joint_layouts'])
            out['joint_size'] = c['joint_size']
        out.setdefault('pads', []).extend(dict(p, sets=[p['sets'][0] + base, p['sets'][1] + base]) for p in c.get('pads', []))
    return out


def start_scripted(pine, build: str, sc, timeout: float, stage: int | None = None, layout: int = 0) -> tuple[Any, Any]:
    """Load a scenario into the next attract bout: its stage (or `stage`), fighters, life scale and places; (what P.arm gives, the
    loaded pair).  Installs the stubs if they are not in place (an error once a bout ran: the AI would play the bout).  The caller
    clears the script (P.clear), whatever happens here."""
    print(P.describe(sc))
    P.install(pine, timeout)
    P.load(pine, sc)
    if stage is None:
        stage, layout = sc.get('stage'), sc.get('layout', 0)
    if 'fighters' in sc and not P.force_fighters_early(pine, sc, timeout):
        raise P.PadScriptError('no attract bout picked within %g s' % timeout)
    if stage is not None:
        from stage_capture import force_stage
        print('forced stage %d over %d' % (stage, force_stage(pine, build, stage, timeout, layout)))
    armed = P.arm(pine, timeout)
    loaded = P.loaded_pair(pine)
    if not P.forced_loaded(sc, loaded):
        print('warning: the attract loaded its own pair (resources %#x / %#x): the forced ids %s run on its models and packs'
              % (loaded[0], loaded[1], sc['fighters']))
    P.place_fighters(pine, sc)
    return armed, loaded


def scripted_bout(pine, a, sc, index, a1=None):
    """Run a scenario's bout (start_scripted), capture it, clear the script."""
    try:                                             # a load cut short by PINE must not leave its script armed
        armed, loaded = start_scripted(pine, a.build, sc, a.timeout, a.force, a.layout)
        franges = fighter_ranges(a.world, a.ai, a.joints)
        granges = global_ranges(a.world, a.ai, a.joints, a.shake)
        s = DATA_SHIFT[a.build]

        def keep_life(blk):
            """A later intro phase (a scene before the bout runs one too) wrote the 1e6 maximum again: fix it again; the scenario's
            poke at its fight frame."""
            if any(word(blk[k], franges, P.F_SCALE + 8, '<f') >= P.INFINITE_LIFE for k in ('p1', 'p2')):
                P.fix_life(pine)
                P.place_fighters(pine, sc)
            if P.poke(pine, sc, *(gword(blk['g'], granges, x - s) for x in (P.B03['phase'], P.B03['timer']))):
                print('poked at fight frame %d' % sc['poked'])

        frames = a.frames or sc.get('frames') or max(len(t) for t in sc['tables']) + PAD_MARGIN
        cap = capture(pine, a.build, frames, a.timeout, index, a.world, keep_life, a1, a.joints, a.shake, exact=a.exact)
        st = P.status(pine)
        cap['pads'] = [dict(scenario=sc['name'], sets=[0, len(cap['tables']) - 1], tables=sc['tables'], armed=armed, poked=sc.get('poked'), loaded=loaded,
                            slots=st['slots'], intact=st['installed'] and st['intact'] and P.check_tables(pine, sc))]
    finally:
        P.clear(pine)
    return cap


# --training: the CPU modes captured in turn: (name, the computer's control type +0x2318, its brain's level +0x15fc or None,
# frames); the human's pads meanwhile, repeated: (frames, raw pad word) - a walk in, then attacks A, B, down + A, K
TRAINING_MODES = (('EASY', 2, 1, 500), ('NORMAL', 2, 2, 300), ('HARD', 2, 4, 300), ('STAND', 5, None, 800),
                  ('RANDOM GUARD', 0x60, None, 1500), ('EASY', 2, 1, 300))
TRAINING_PADS = ((24, 0x0400), (4, 0x0200), (14, 0), (4, 0x0100), (20, 0), (4, 0x1200), (14, 0), (4, 0x0020), (20, 0))
PAD_START, PAD_RIGHT = 0x8000, 0x0400
MODE_TRIES = 40


def training_pad(n: int) -> int:
    """The human's pad word on captured frame `n` of a training mode (TRAINING_PADS, repeated)."""
    n %= sum(k for k, _ in TRAINING_PADS)
    for frames, bits in TRAINING_PADS:
        if n < frames:
            return bits
        n -= frames
    return 0


def training_is(typ: int, level: int | None, got_type: int, got_level: int) -> bool:
    """Whether the computer's control type and level are a training mode's (the dummies keep the last AI level)."""
    return got_type == typ and (level is None or got_level == level)


def training_mode(d, name: str, typ: int, level: int | None) -> None:
    """Start + right on the human's pad until the computer's type and level are the mode's (FUN_002f9dc8)."""
    computer = FIGHTERS['B03']['fighters'][1]
    for _ in range(MODE_TRIES):
        got = (u32(d.read(computer + F_TYPE, 4), 0), u32(d.read(BRAIN + DATA_SHIFT['B03'] + BRAIN_SIZE + B_LEVEL, 4), 0))
        if training_is(typ, level, *got):
            return
        d.hold(PAD_START, 0.15, 'mode')
        d.hold(PAD_START | PAD_RIGHT, 0.05, 'mode')
        d.hold(PAD_START, 0.1, 'mode')
        d.hold(0, 0.3, 'mode')
    raise SystemExit('the training did not reach CPU %s' % name)


def training_capture(pine, a, index, a1) -> dict[str, Any]:
    """Start a training bout and capture it mode by mode (TRAINING_MODES), the human pressing TRAINING_PADS."""
    from results_capture import TrainingDriver
    d = TrainingDriver(pine)
    d.start()
    caps = []
    for name, typ, level, frames in TRAINING_MODES:
        training_mode(d, name, typ, level)
        n = 0

        def pads(_blk):
            nonlocal n
            d.pad(training_pad(n))
            d.free()
            n += 1

        caps.append(capture(pine, a.build, frames, a.timeout, index, a.world, pads, a1, exact=a.exact))
        d.pad(0)
        print('CPU %s: %d frames' % (name, len(caps[-1]['frames'])))
    return merge(caps)


def summary(cap):
    fr = cap['frames']
    runs, run = [], 1
    for a, b in zip(fr, fr[1:]):
        if b['counter'] == a['counter'] + 1:
            run += 1
        else:
            runs.append(run)
            run = 1
    runs.append(run)
    print('build %s, %d frames (%d unstable, %d missed), longest run of consecutive frames %d' % (
        cap['build'], len(fr), cap['unstable'], cap['missed'], max(runs) if fr else 0))
    for n, ts in enumerate(cap['tables']):
        k = sum(1 for f in fr if f['set'] == n)
        for i, t in enumerate(ts):
            print('set %d (%d frames) P%d: KH11 %#x (a5 %s), packs %s' % (n, k, i + 1, t['kh11'][0], t['kh11'][1],
                  ', '.join('%#x (a5 %s)' % (a, s) for a, s in t['packs'])))
    if fr:
        for k in ('p1', 'p2'):
            f = expand(unpack(fr[0][k]), cap['fighter_ranges'])
            ids = struct.unpack_from('<hh', f, 0x2320)
            ch = [struct.unpack_from('<h', f, 0x08 + 0x408 * c + 2)[0] for c in range(2)]
            print('%s: fighter id %#x resource %#x, channel motions %s' % (k, ids[0], ids[1], ['%#x' % m for m in ch]))
    for p in cap.get('pads', []):
        print('pads %s (sets %d..%d): stub %s, life scale set at phase %d timer %d, counters %s' % (
            p['scenario'], p['sets'][0], p['sets'][1], 'intact' if p['intact'] else 'CHANGED', p['armed'][0], p['armed'][1],
            ', '.join('P%d calls %d last %d' % (i + 1, c['calls'], c['last']) for i, c in enumerate(p['slots']))))
    if cap.get('pads'):
        for line in pad_summary(cap):
            print(line)
    if 'joint_layouts' in cap:
        with_j = [f for f in fr if 'j' in f]
        print('joint springs: %d frames of %d, layouts %s' % (len(with_j), len(fr), '; '.join(
            'P1 %d / P2 %d objects' % (len(lay[0]), len(lay[1])) for lay in cap['joint_layouts'])))
        if with_j:
            for k in ('p1', 'p2'):
                ctl = [expand(unpack(f[k]), cap['fighter_ranges'])[0xbdc:0xbe8] for f in with_j]
                ws = [struct.unpack_from('<f', c, 8)[0] for c in ctl]
                print('%s: joint mode %s, weight %.3f .. %.3f (%d frames above 0)' % (
                    k, sorted({u32(c, 0) for c in ctl}), min(ws), max(ws), sum(1 for w in ws if w > 1e-6)))
    if cap.get('ai'):
        for n, ts in enumerate(cap['tables']):
            print('set %d command files: %s' % (n, ', '.join('P%d %#x a1 %s%s' % (
                i + 1, t['cmd']['addr'], t['cmd']['a1'], '' if t['cmd']['exact'] else ' (no match)') for i, t in enumerate(ts))))
        for line in ai_summary(cap):
            print(line)


def load(path: str) -> dict[str, Any]:
    """A capture, json or packed."""
    if path.endswith(capture_pack.SUFFIX):
        with open(path, 'rb') as f:
            return capture_pack.read(f)
    with open(path) as f:
        return json.load(f)


def save(cap: dict[str, Any], path: str) -> None:
    if path.endswith(capture_pack.SUFFIX):
        with open(path, 'wb') as f:
            f.write(capture_pack.dumps(cap))
        return
    with open(path, 'w') as f:
        json.dump(cap, f)


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--a5', required=True, help='extracted a5 files (work/dvd/ex/a5): the tables are matched against them')
    c.add_argument('--frames', type=int, help='frames per bout (default %d, with --pads the scripts\' length + %d)' % (
        DEFAULT_FRAMES, PAD_MARGIN))
    c.add_argument('--timeout', type=float, default=180.0)
    c.add_argument('--build', default='B03', choices=sorted(DATA_SHIFT))
    c.add_argument('--out', required=True)
    c.add_argument('--force', type=int, help='STAGE: put the next attract bout on this stage id (tools/stage_capture.py)')
    c.add_argument('--layout', type=int, default=0)
    c.add_argument('--settle', type=float, default=8.0, help='seconds to wait after forcing before the capture starts')
    c.add_argument('--world', action='store_true', help='also the world step state: whole matrix arrays, collision owner and shapes')
    c.add_argument('--pads', help='FILE:NAME[,NAME...]: scenarios of tools/pad_script.py (B03), one bout each')
    c.add_argument('--ai', action='store_true', help='also the computer players\' state: brains, AI globals, libc rand (needs --a1)')
    c.add_argument('--a1', help='extracted a1 files (work/dvd/ex/a1): the command files are matched against them')
    c.add_argument('--ai-actions', type=lambda v: tuple(int(x, 0) for x in v.split(',')), default=(),
                   help='make these AI actions common in the loaded command files (needs --ai, B03)')
    c.add_argument('--ai-any-key', action='store_true', help='... under every situation key, not only those whose tables give them')
    c.add_argument('--exact', action='store_true', help='also the random generators at each AI step (needs --ai, B03, a fresh emulator)')
    c.add_argument('--ability', action='store_true', help='write both fighters\' ability fields after every frame (B03)')
    c.add_argument('--standard', action='store_true', help='start a Standard run first (tools/results_capture.py) and capture its bouts')
    c.add_argument('--training', action='store_true', help='start a training bout and capture it CPU mode by CPU mode (needs --ai)')
    c.add_argument('--joints', action='store_true', help='also the chained weapons\' joint springs (Maxi, Ivy, Aurelia, Li Long)')
    c.add_argument('--shake', action='store_true', help='also the camera shake\'s state (the views object 0x445820)')
    s = sub.add_parser('summary')
    s.add_argument('path')
    a = ap.parse_args(argv[1:])
    if a.cmd == 'summary':
        summary(load(a.path))
        return 0
    if a.ai and not a.a1:
        ap.error('--ai needs --a1')
    if a.ai_any_key and not a.ai_actions:
        ap.error('--ai-any-key goes with --ai-actions')
    if a.ai_actions and (not a.ai or a.build != 'B03' or a.pads or a.training):
        ap.error('--ai-actions runs on B03 with --ai, without --pads / --training')
    if a.exact and (not a.ai or a.build != 'B03'):
        ap.error('--exact runs on B03 with --ai')
    scs = P.load_scenarios(a.pads) if a.pads else []
    if scs and a.build != 'B03':
        ap.error('--pads patches the B03 code')
    if a.ability and (a.build != 'B03' or scs or a.standard or a.training):
        ap.error('--ability runs on B03\'s attract bouts')
    if a.standard and (scs or a.force is not None or a.build != 'B03'):
        ap.error('--standard runs on B03 without --pads / --force')
    if a.training and (a.standard or scs or a.force is not None or a.build != 'B03' or not a.ai):
        ap.error('--training runs on B03 with --ai, without --standard / --pads / --force')

    def indexes():
        return a5_index(a.a5), (a1_index(a.a1) if a.ai else None)

    # the indexes take seconds: built before a run starts its first bout (with --pads once the scenarios are installed)
    stub = bool(scs) or a.exact
    index, a1 = (None, None) if stub else indexes()
    if a.standard or a.training:
        from legend_capture import connect
        pine = connect()
    else:
        pine = Pine()
    try:
        if stub:
            P.install(pine, a.timeout)               # before the a5 index (seconds): the first bout must not have run yet
            index, a1 = indexes()
        if scs:
            cap = merge([scripted_bout(pine, a, sc, index, a1) for sc in scs])
        elif a.training:
            cap = training_capture(pine, a, index, a1)
        else:
            if a.standard:
                from results_capture import Driver
                Driver(pine).start()
            if a.force is not None:
                from stage_capture import force_stage
                print('forced stage %d over %d' % (a.force, force_stage(pine, a.build, a.force, a.timeout, a.layout)))
                time.sleep(a.settle)
            on_frame = None
            if a.ability:
                granges = global_ranges(a.world, a.ai, a.joints, a.shake)
                phases: list[int | None] = [None]

                def on_frame(blk):
                    ph = gword(blk['g'], granges, P.B03['phase'] - DATA_SHIFT[a.build])
                    write_abilities(pine, ph == P.FIGHT_PHASE and phases[0] != ph)
                    phases[0] = ph
            cap = capture(pine, a.build, a.frames or DEFAULT_FRAMES, a.timeout, index, a.world, on_frame, a1, a.joints,
                          shake=a.shake, actions=a.ai_actions, any_key=a.ai_any_key, exact=a.exact)
    finally:
        pine.close()
    save(cap, a.out)
    summary(cap)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
