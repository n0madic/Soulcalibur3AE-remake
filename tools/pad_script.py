#!/usr/bin/env python3
"""Scripted pads for the attract bouts of a running PCSX2x6 (B03), through PINE (tools/pine_dump.py): a patch that replaces the
AI's pad with a table per fighter, frame by frame of the fight phase (docs/07-fighter-state-and-move-system.md 3.3).

The bout's tick calls the CPU input step's wrapper (B03 0x237a00) for each CPU fighter; it calls the dispatcher (B03 0x237a48)
with (history, fighter) by the `jal` at B03 0x237a30.  The patch writes a stub into free EE RAM (REGION, below the game's image,
where nothing loads: docs/03-engine-and-game-flow.md 1.5) and points that `jal` at it.  The stub counts its calls per slot and, while the battle
phase (B03 0x419728) is 2 and its timer (B03 0x41972c) is below the slot's script length and the controller type `+0x2318` is an
AI type (2, 0x2e..0x40), tail-calls `sc3_set_fighter_pad` (B03 0x251270) with (history, fighter, table[timer]); otherwise (and on
the entry AI_PAD) it tail-calls the dispatcher, so the AI runs as before.  A scripted fighter's AI does not run at all (no
brain update, no random draws, none of `sc3_ai_think`'s value edits: docs/06-combat-logic.md section 9 item 6).

REGION layout: +0x00 magic `SC3P`; +0x10 + 0x10 slot: u32 length (0 = the AI), u32 calls, u32 last scripted index, u32 table
address; +0x40 the snapshot's ranges {u32 address, u32 words}, ended by words 0; +0x100 / +0x2100 the u16 tables of P1 / P2
(MAX_FRAMES entries each); +0x4100 the pad records, SNAP_RING of PAD_SIZE bytes per slot; +0x5000 the stub and +0x5800 the pads' stub,
alone in their 4 KiB page (the stubs' stores go to data pages, never into code);
+0x6000 the snapshots, SNAP_RING of SNAP_SIZE bytes per slot.

Before it goes on to the dispatcher the stub copies the random generators' states, sc3_ai_rand's two indices and the VSync
counter (SNAP_RANGES) into the slot's snapshot number `+0x4388 & 31`, between two stamps of that counter: the states this side's AI
step starts from.  sc3_frame's idle wait draws them thousands of times between two ticks (docs/03 4.1 "Between frames"), so no
read between the ticks tells them.  `snapshot` reads one.

The second stub stands on the first task's call of sc3_fighter_read_pad (the `jal` at B03 0x1d77e8), which runs in every tick for both
fighters, the AI's step or not: it keeps the pad words that call leaves, so a player's press in a tick no read settled in is known
(`pad_record`).

PCSX2x6 dies (SIGBUS) on a PINE write into a page its recompiler compiled, and the wrapper's page is compiled when the first bout
runs.  So `install` patches the calls once per emulator run, after the boot loaded the game and before the first bout (a P1 task
counter or battle phase other than 0 refuses it), and they stay patched until the emulator quits; `load` writes a
scenario's tables and lengths (data pages only), `clear` sets the lengths to 0 (every call goes on to the dispatcher: the game's
behaviour, one jump later).

Scenario files (JSON): {"scenarios": {name: {"p1": [segment, ...], "p2": [...], "fighters": [id, id], "costumes": [c, c],
"stage": id, "layout": n, "place": {"p1": [x, z], "p2": [x, z]}, "poke": {"side": 0|1, "offset": n, "value": byte, "frame": n},
"note": text}}}; every key but one side's segments is optional.
`place` moves both fighters to those world positions (metres) once the bout's intro phase runs, so a script can reach an edge
or a wall that the varying round-1 placement would not (docs/09 9.2).  `poke` writes one byte into a fighter's object (fighter
+ offset, e.g. the ring-out flag 0x33 at +0x23a3) at that fight frame (tools/motion_capture.py, from its frame loop).  A segment is "<frames> <input>":
input = numpad direction (facing-relative: 6 toward the opponent, 4 away, 2 down, 8 up; 5 or nothing = neutral) followed by
buttons A B K G (`+` between them allowed), "AI" (the AI's own pad for those frames), or a raw pad word "0x0240".  Frame 0 of
the script is the first frame of the fight phase.  The attract director gives P2 a life of 1.0 at fight frame LIFE_RULE_FRAME
(docs/09-hit-resolution-and-stun.md 9.1): longer scripts are allowed but warned about.  The bout's hits deal damage only after
`fix_life` (the attract's two no-damage rules).

    python3 -I tools/pad_script.py show tools/pad_scenarios.json:guard_chip
    python3 -I tools/pad_script.py install          (right after the emulator starts; waits for the game code)
    python3 -I tools/pad_script.py load tools/pad_scenarios.json:guard_chip
    python3 -I tools/pad_script.py status
    python3 -I tools/pad_script.py clear
"""
import argparse
import json
import os
import re
import struct
import sys
import time
from typing import Any

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from pine_dump import WRITE8, WRITE16, WRITE32, Pine  # noqa: E402
from swing_capture import read  # noqa: E402

# B03 run-time addresses (docs/07 3.3 gives the A10 ones); the patch exists for the build the emulator runs only
B03: dict[str, Any] = dict(
    call=0x237a30, dispatcher=0x237a48, pad_call=0x1d77e8, read_pad=0x1d8060, set_pad=0x251270, phase=0x419728, timer=0x41972c, fighters=(0x3dd380, 0x3fb500),
    mode_block=0x5231e4, region=0xb0000, scene=0x41a708, next_scene=0x41a70c)
TITLE_SCENE, BATTLE_SCENE = 6, 8     # the title's FUN_0019d150 picks the attract bout (ids into +0x2320) and asks for scene 8, whose
                                     # battle load reads them about 5 frames later (live, 2026-11-24)
F_SLOT, F_TYPE, F_ID, F_HOLD, F_COUNTER = 0x22c0, 0x2318, 0x2320, 0x22d8, 0x4388
F_RESOURCE = 0x2322                  # the loaded resource id (sc3_motion_slot's KH11 row): the loader writes it from the id
F_SCALE = 0x3a00                     # f32 max / 240, f32 damage scale 240 / max, f32 max life (FUN_001ea4d8, docs/09 9.1)
F_LIFE = 0x3a0c
F_POS, F_TARGET, F_BODY, F_FOLLOW, F_PUSH = 0x4420, 0x4440, 0x4450, 0x3d70, 0x4390   # position, lerp target, body point, followed point (+1.2 m), push
LIFE_BELOW_FULL = 0x436fffff         # f32 239.99998: life / 240 < 1, so the attract's full-life rule does not zero the ratio
FIGHT_PHASE, INTRO_PHASE = 2, 1
INFINITE_LIFE = 1e6                  # the director's maximum life in the intro phase (FUN_001ea4d8: scale 0)
LIFE_RULE_FRAME = 1200               # the attract director's P2 life drop (docs/09 9.1)
AI_TYPES = (2, 0x2e, 0x40)           # +0x2318: type 2 and 0x2e..0x40 run the AI (docs/07 3.3)
MAGIC = b'SC3P'
SLOT_HEAD, SLOT_SIZE = 0x10, 0x10    # per slot: length, calls, last index, table
TABLES, STUB, PAGE = 0x100, 0x5000, 0x1000
MAX_FRAMES = 0x1000
TABLE_SIZE = 2 * MAX_FRAMES
AI_PAD = 0xffff
# the snapshots: B03 ranges [from, to) in words: MT19937's index, taus88, the MRG and the idle wait's frame word; the states of MT19937,
# Park-Miller and TT800 with its index; the libc seed; the AI's two generator indices; the VSync counter (engine/game_rng.gd)
SNAP_RANGES = ((0x3db070, 0x3db0b8), (0x522018, 0x522a48), (0x4b0590, 0x4b0598), (0x44bd00, 0x44bd08), (0x398f90, 0x398f94))
SNAP_LIST, SNAPS, SNAP_RING_BITS, SNAP_SHIFT = 0x40, STUB + PAGE, 5, 12
SNAP_RING = 1 << SNAP_RING_BITS      # the ticks a reader may be late by, plus one
SNAP_SIZE = 1 << SNAP_SHIFT
SNAP_HEAD = 8                        # the two stamps: +0 written before the copy, +4 after it
SNAP_WORDS = sum(hi - lo for lo, hi in SNAP_RANGES)
REGION_SIZE = SNAPS + 2 * SNAP_RING * SNAP_SIZE
# the pad records: stamp, the words +0x22d8 .. +0x22e7 (hold, press, -, release), stamp
PADS, PAD_STUB, PAD_SHIFT, PAD_WORDS = TABLES + 2 * TABLE_SIZE, STUB + 0x800, 5, 4
PAD_SIZE = 1 << PAD_SHIFT
WRITE_BATCH = 4096                   # PINE commands per request
BOOT_POLL = 0.5                      # s between reads of the call word while the game boots
ARM_POLL = 0.005                     # s between phase reads while waiting for the bout
# mode block (FUN_001b16c0, docs/03): P1 id, P1 costume, -, P2 id, P2 costume, -, stage
MODE_ID, MODE_COSTUME, MODE_SIDE = 0, 2, 6

# internal pad bits (docs/07 1.2): numpad direction and buttons
DIRS = {'1': 0x1800, '2': 0x1000, '3': 0x1400, '4': 0x0800, '5': 0, '6': 0x0400, '7': 0x2800, '8': 0x2000, '9': 0x2400}
BUTTONS = {'A': 0x0200, 'B': 0x0100, 'K': 0x0020, 'G': 0x0040}


class PadScriptError(Exception):
    pass


# --- a minimal R5900 assembler for the stub ---------------------------------------------------------------------------------

REGS = {n: i for i, n in enumerate('zero at v0 v1 a0 a1 a2 a3 t0 t1 t2 t3 t4 t5 t6 t7 s0 s1 s2 s3 s4 s5 s6 s7 t8 t9 k0 k1 gp sp '
                                   'fp ra'.split())}
I_OPS = dict(addiu=0x09, sltiu=0x0b, andi=0x0c, ori=0x0d, xori=0x0e, lui=0x0f, lb=0x20, lw=0x23, lhu=0x25, sw=0x2b)
R_OPS = dict(sll=0x00, jr=0x08, addu=0x21, sltu=0x2b)
B_OPS = dict(beq=0x04, bne=0x05)
J_OPS = dict(j=0x02, jal=0x03)


def imm16(v):
    if not -0x8000 <= v <= 0xffff:
        raise PadScriptError('immediate %#x out of range' % v)
    return v & 0xffff


def encode(op, args, pc=0, labels=None):
    """One instruction -> word.  args: register names, ints, a label (branches) or an address (jumps)."""
    labels = labels if labels is not None else {}
    r = lambda n: REGS[n]  # noqa: E731
    if op == 'nop':
        return 0
    if op in J_OPS:
        target = labels[args[0]] if isinstance(args[0], str) else args[0]
        if (target ^ (pc + 4)) & 0xf0000000 or target & 3:
            raise PadScriptError('jump target %#x out of reach' % target)
        return J_OPS[op] << 26 | (target >> 2) & 0x3ffffff
    if op in B_OPS:
        off = (labels[args[2]] - (pc + 4)) >> 2
        return B_OPS[op] << 26 | r(args[0]) << 21 | r(args[1]) << 16 | imm16(off)
    if op == 'lui':
        return I_OPS[op] << 26 | r(args[0]) << 16 | imm16(args[1])
    if op in ('lb', 'lw', 'lhu', 'sw'):                     # rt, offset, base
        return I_OPS[op] << 26 | r(args[2]) << 21 | r(args[0]) << 16 | imm16(args[1])
    if op in I_OPS:                                         # rt, rs, immediate
        return I_OPS[op] << 26 | r(args[1]) << 21 | r(args[0]) << 16 | imm16(args[2])
    if op == 'sll':                                         # rd, rt, sa
        return r(args[1]) << 16 | r(args[0]) << 11 | (args[2] & 31) << 6
    if op == 'jr':
        return r(args[0]) << 21 | R_OPS[op]
    if op in R_OPS:                                         # rd, rs, rt
        return r(args[1]) << 21 | r(args[2]) << 16 | r(args[0]) << 11 | R_OPS[op]
    raise PadScriptError('unknown instruction %s' % op)


def assemble(lines, base):
    """[(op, *args) or 'label:'] -> (words, labels)."""
    labels, pc = {}, base
    for ln in lines:
        if isinstance(ln, str):
            labels[ln.rstrip(':')] = pc
        else:
            pc += 4
    words, pc = [], base
    for ln in lines:
        if not isinstance(ln, str):
            words.append(encode(ln[0], ln[1:], pc, labels))
            pc += 4
    return words, labels


def stub_source(b=B03):
    """The stub (entered by the patched `jal` with a0 = history, a1 = fighter, ra = the wrapper's return; it keeps all three)."""
    region, page = b['region'], (b['phase'] + 0x8000) >> 16
    phase, timer = b['phase'] - (page << 16), b['timer'] - (page << 16)
    return [
        ('lui', 't0', region >> 16),
        ('lb', 't1', F_SLOT, 'a1'),
        ('andi', 't1', 't1', 1),
        ('sll', 't1', 't1', 4),
        ('addu', 't0', 't0', 't1'),                     # t0 = region + 0x10 slot
        ('lw', 't2', SLOT_HEAD + 4, 't0'),
        ('addiu', 't2', 't2', 1),
        ('sw', 't2', SLOT_HEAD + 4, 't0'),              # calls + 1
        ('lw', 't3', SLOT_HEAD, 't0'),                  # length
        ('beq', 't3', 'zero', 'ai'),
        ('lui', 't4', page),
        ('lw', 't5', phase, 't4'),
        ('addiu', 't6', 'zero', FIGHT_PHASE),
        ('bne', 't5', 't6', 'ai'),
        ('lw', 't5', timer, 't4'),                      # (delay slot) the phase timer = the script index
        ('sltu', 't6', 't5', 't3'),
        ('beq', 't6', 'zero', 'ai'),
        ('lw', 't6', F_TYPE, 'a1'),                     # (delay slot) controller type
        ('xori', 't7', 't6', AI_TYPES[0]),
        ('beq', 't7', 'zero', 'script'),
        ('addiu', 't7', 't6', -AI_TYPES[1]),            # (delay slot)
        ('sltiu', 't7', 't7', AI_TYPES[2] - AI_TYPES[1] + 1),
        ('beq', 't7', 'zero', 'ai'),
        ('nop',),
        'script:',
        ('sw', 't5', SLOT_HEAD + 8, 't0'),              # last scripted index
        ('lw', 't7', SLOT_HEAD + 12, 't0'),
        ('sll', 't6', 't5', 1),
        ('addu', 't7', 't7', 't6'),
        ('lhu', 'a2', 0, 't7'),
        ('ori', 't6', 'zero', AI_PAD),
        ('beq', 'a2', 't6', 'ai'),
        ('nop',),
        ('j', b['set_pad']),
        ('nop',),
        'ai:',
        ('lb', 't1', F_SLOT, 'a1'),
        ('lw', 't2', F_COUNTER, 'a1'),
        ('andi', 't1', 't1', 1),
        ('sll', 't1', 't1', SNAP_RING_BITS),
        ('andi', 't4', 't2', SNAP_RING - 1),
        ('addu', 't1', 't1', 't4'),
        ('sll', 't1', 't1', SNAP_SHIFT),
        ('lui', 't3', region >> 16),
        ('addiu', 't5', 't3', SNAP_LIST),               # the ranges' list
        ('addu', 't3', 't3', 't1'),
        ('addiu', 't3', 't3', SNAPS),                   # t3 = the slot's snapshot of this counter
        ('sw', 't2', 0, 't3'),
        ('addiu', 't6', 't3', SNAP_HEAD),
        'range:',
        ('lw', 't7', 0, 't5'),
        ('lw', 't8', 4, 't5'),
        ('beq', 't8', 'zero', 'copied'),
        ('addiu', 't5', 't5', 8),                       # (delay slot)
        'word:',
        ('lw', 't9', 0, 't7'),
        ('addiu', 't7', 't7', 4),
        ('sw', 't9', 0, 't6'),
        ('addiu', 't8', 't8', -1),
        ('bne', 't8', 'zero', 'word'),
        ('addiu', 't6', 't6', 4),                       # (delay slot)
        ('beq', 'zero', 'zero', 'range'),
        ('nop',),
        'copied:',
        ('sw', 't2', 4, 't3'),
        ('j', b['dispatcher']),
        ('nop',),
    ]


def pad_source(b=B03):
    """The second stub, on the first task's call of sc3_fighter_read_pad (a0 = fighter): the call, then the pad words it left into the
    slot's record.  The counter +0x4388 moves later in the tick, so the stamp is the tick before's."""
    return [
        ('addiu', 'sp', 'sp', -0x20),
        ('sw', 'ra', 0x10, 'sp'),
        ('sw', 'a0', 0x14, 'sp'),
        ('jal', b['read_pad']),
        ('nop',),
        ('lw', 'a0', 0x14, 'sp'),
        ('lw', 'ra', 0x10, 'sp'),
        ('addiu', 'sp', 'sp', 0x20),
        ('lb', 't1', F_SLOT, 'a0'),
        ('lw', 't2', F_COUNTER, 'a0'),
        ('andi', 't1', 't1', 1),
        ('sll', 't1', 't1', SNAP_RING_BITS),
        ('andi', 't4', 't2', SNAP_RING - 1),
        ('addu', 't1', 't1', 't4'),
        ('sll', 't1', 't1', PAD_SHIFT),
        ('lui', 't3', b['region'] >> 16),
        ('addu', 't3', 't3', 't1'),
        ('sw', 't2', PADS, 't3'),
        *(op for i in range(PAD_WORDS) for op in (('lw', 't9', F_HOLD + 4 * i, 'a0'), ('sw', 't9', PADS + 4 + 4 * i, 't3'))),
        ('sw', 't2', PADS + 4 + 4 * PAD_WORDS, 't3'),
        ('jr', 'ra'),
        ('nop',),
    ]


def call_word(target):
    """The `jal target` of either patched call."""
    return encode('jal', [target], B03['call'])


def calls(b=B03) -> list[tuple[int, int, int]]:
    """The patched calls: (address, the game's word, ours)."""
    return [(b['call'], call_word(b['dispatcher']), call_word(b['region'] + STUB)),
            (b['pad_call'], call_word(b['read_pad']), call_word(b['region'] + PAD_STUB))]


# --- scenarios ------------------------------------------------------------------------------------------------------------

SEGMENT = re.compile(r'^\s*(\d+)\s*(.*?)\s*$')


def pad_word(text):
    """'6A', '2B+K', '5', '', 'AI', '0x0240' -> pad word (AI_PAD for 'AI')."""
    t = text.replace('+', '').replace(' ', '').upper()
    if t == 'AI':
        return AI_PAD
    if t.startswith('0X'):
        v = int(t, 16)
        if not 0 <= v < AI_PAD:
            raise PadScriptError('pad word %s out of range' % text)
        return v
    pad = DIRS[t[0]] if t[:1] in DIRS else 0
    for c in t[1:] if t[:1] in DIRS else t:
        if c not in BUTTONS:
            raise PadScriptError('unknown input %r in %r' % (c, text))
        pad |= BUTTONS[c]
    return pad


def table(segments):
    """Segments -> one pad word per fight frame."""
    out = []
    for s in segments:
        m = SEGMENT.match(s)
        if not m:
            raise PadScriptError('bad segment %r' % s)
        out += [pad_word(m.group(2))] * int(m.group(1))
    if len(out) > MAX_FRAMES:
        raise PadScriptError('script of %d frames is longer than %d' % (len(out), MAX_FRAMES))
    return out


def valid_place(place):
    """A scenario's `place`: {"p1": [x, z], "p2": [x, z]} with plain numbers (metres)."""
    def point(p):
        return isinstance(p, (list, tuple)) and len(p) == 2 and all(isinstance(v, (int, float)) and not isinstance(v, bool) for v in p)
    return isinstance(place, dict) and point(place.get('p1')) and point(place.get('p2'))


def load_scenario(spec) -> dict[str, Any]:
    """'file.json:name' -> scenario dict with `tables` [P1, P2] (empty list = the AI)."""
    path, _, name = spec.rpartition(':')
    if not path:
        raise PadScriptError('scenario spec is FILE:NAME, got %r' % spec)
    with open(path) as f:
        scen = json.load(f)['scenarios']
    if name not in scen:
        raise PadScriptError('no scenario %r in %s (%s)' % (name, path, ', '.join(sorted(scen))))
    sc = dict(scen[name], name=name)
    sc['tables'] = [table(sc.get(k, [])) for k in ('p1', 'p2')]
    if not any(sc['tables']):
        raise PadScriptError('scenario %r scripts neither side' % name)
    if 'place' in sc and not valid_place(sc['place']):
        raise PadScriptError('scenario %r: place needs "p1" and "p2" as [x, z] numbers' % name)
    if 'fighters' in sc and 'stage' not in sc:
        raise PadScriptError('scenario %r forces fighters without a stage: they are written when the stage is forced' % name)
    if 'poke' in sc and not valid_poke(sc['poke']):
        raise PadScriptError('scenario %r: poke needs "side" 0 / 1, "offset", "value" 0..255 and "frame" as integers' % name)
    return sc


def valid_poke(p) -> bool:
    return (isinstance(p, dict) and all(isinstance(p.get(k), int) for k in ('side', 'offset', 'value', 'frame'))
            and p['side'] in (0, 1) and 0 <= p['value'] <= 0xff and p['offset'] >= 0 and p['frame'] >= 0)


def load_scenarios(spec):
    """'file.json:a,b,c' -> [scenario a, b, c]."""
    path, _, names = spec.rpartition(':')
    return [load_scenario('%s:%s' % (path, n)) for n in names.split(',')]


def describe(sc):
    lines = ['scenario %s: %s' % (sc['name'], sc.get('note', ''))]
    for k, t in enumerate(sc['tables']):
        lines.append('P%d: %s' % (k + 1, '%d frames' % len(t) if t else 'the AI'))
        if len(t) > LIFE_RULE_FRAME:
            lines.append('  warning: past fight frame %d the attract director gives P2 a life of 1.0' % LIFE_RULE_FRAME)
    for key in ('fighters', 'costumes', 'stage', 'layout', 'place', 'poke'):
        if key in sc:
            lines.append('%s: %s' % (key, sc[key]))
    return '\n'.join(lines)


# --- PINE side ------------------------------------------------------------------------------------------------------------

def poke(pine, sc, phase, timer) -> bool:
    """The scenario's `poke` once its fight frame is reached (`phase` / `timer`: the bout's battle phase and its timer); the
    scenario remembers it (`poked`).  Returns True on the frame it is written."""
    p = sc.get('poke')
    if p is None or sc.get('poked') or phase != FIGHT_PHASE or timer < p['frame']:
        return False
    pine.call(bytes([WRITE8]) + struct.pack('<IB', B03['fighters'][p['side']] + p['offset'], p['value']))
    sc['poked'] = timer
    return True


def write_words(pine, addr, words, op=WRITE32, size=4):
    fmt = '<II' if size == 4 else '<IH'
    for i in range(0, len(words), WRITE_BATCH):
        pine.call(b''.join(bytes([op]) + struct.pack(fmt, addr + size * (i + k), w)
                           for k, w in enumerate(words[i:i + WRITE_BATCH])))


def write_bytes(pine, addr, data):
    write_words(pine, addr, list(struct.unpack('<%dI' % (len(data) // 4), data)))


def image(sc: dict[str, Any] | None = None, b=B03):
    """The region's bytes: the header, the stub and (with a scenario) the slots and tables."""
    out = bytearray(REGION_SIZE)
    out[:4] = MAGIC
    for i, (lo, hi) in enumerate(SNAP_RANGES):
        struct.pack_into('<2I', out, SNAP_LIST + 8 * i, lo, (hi - lo) // 4)
    words = stub_words(b)
    struct.pack_into('<%dI' % len(words), out, STUB, *words)
    pads = assemble(pad_source(b), b['region'] + PAD_STUB)[0]
    struct.pack_into('<%dI' % len(pads), out, PAD_STUB, *pads)
    for slot, t in enumerate(sc['tables'] if sc else []):
        base = TABLES + slot * TABLE_SIZE
        struct.pack_into('<4I', out, SLOT_HEAD + SLOT_SIZE * slot, len(t), 0, 0, b['region'] + base)
        struct.pack_into('<%dH' % len(t), out, base, *t)
    return bytes(out)


def snapshot_at(slot: int, counter: int, b=B03) -> int:
    """The address of the snapshot slot `slot`'s AI call writes in the tick of the fighters' counter `counter`."""
    return b['region'] + SNAPS + (slot * SNAP_RING + (counter & SNAP_RING - 1)) * SNAP_SIZE


def snapshot(block: bytes, counter: int) -> bytes | None:
    """A read snapshot's words (SNAP_RANGES back to back), None when it is another tick's or was read while it was written."""
    head, tail = struct.unpack_from('<2I', block)
    return block[SNAP_HEAD:SNAP_HEAD + SNAP_WORDS] if head == tail == counter else None


def pads_at(slot: int, tick: int, b=B03) -> int:
    """The address of slot `slot`'s pad record of the tick that ends with the fighters' counter `tick`."""
    return b['region'] + PADS + (slot * SNAP_RING + (tick - 1 & SNAP_RING - 1)) * PAD_SIZE


def pad_record(block: bytes, tick: int) -> bytes | None:
    """A read record's pad words, None when it is another tick's or was read while it was written."""
    head, tail = (struct.unpack_from('<I', block, o)[0] for o in (0, 4 + 4 * PAD_WORDS))
    return block[4:4 + 4 * PAD_WORDS] if head == tail == tick - 1 else None


def stub_words(b=B03):
    return assemble(stub_source(b), b['region'] + STUB)[0]


def bout_started(pine, b=B03):
    counter = struct.unpack('<I', read(pine, b['fighters'][0] + F_COUNTER, 4))[0]
    return counter != 0 or phase(pine, b)[0] != 0


def boot_word(pine, b=B03) -> int:
    """The call word, 0 while the game code is not loaded; PINE fails its reads while the emulator's VM still starts."""
    try:
        return struct.unpack('<I', read(pine, b['call'], 4))[0]
    except RuntimeError:
        return 0


def install(pine, timeout, b=B03):
    """The stubs, then the call words, before the first bout (see above).  Waits up to `timeout` for the game code (the boot
    loads it late).  -> False if this tool's stub is in place already."""
    t0 = time.time()
    while (word := boot_word(pine, b)) == 0 and time.time() - t0 < timeout:
        time.sleep(BOOT_POLL)
    region = read(pine, b['region'], REGION_SIZE)
    words = [struct.unpack('<I', read(pine, at, 4))[0] if word else 0 for at, _, _ in calls(b)]
    if words == [ours for _, _, ours in calls(b)] and region[:4] == MAGIC:
        return False
    if word == 0:
        raise PadScriptError('the game code is not loaded at %#x after %g s: raise --timeout' % (b['call'], timeout))
    for word, (at, original, _) in zip(words, calls(b)):
        if word != original:
            raise PadScriptError('the call at %#x is %#010x, not %#010x: another build or patch' % (at, word, original))
    if any(region):
        raise PadScriptError('the region %#x..%#x is not free' % (b['region'], b['region'] + REGION_SIZE))
    if bout_started(pine, b):
        raise PadScriptError('a bout ran already: its code is compiled and PCSX2 dies on a PINE write into it; restart the '
                             'emulator and install before the first bout')
    write_bytes(pine, b['region'], image(None, b))
    for at, _, ours in calls(b):
        pine.write32(at, ours)
    return True


def load(pine, sc, b=B03):
    """The scenario's tables, then the slots (lengths last; the call counters restart at 0)."""
    img = image(sc, b)
    write_bytes(pine, b['region'] + TABLES, img[TABLES:TABLES + 2 * TABLE_SIZE])
    write_bytes(pine, b['region'] + SLOT_HEAD, img[SLOT_HEAD:SLOT_HEAD + 2 * SLOT_SIZE])


def clear(pine, b=B03):
    write_bytes(pine, b['region'] + SLOT_HEAD, bytes(2 * SLOT_SIZE))


def status(pine, b=B03) -> dict[str, Any]:
    """{installed, intact (header and stub as written), slots: [{length, calls, last, table}]}."""
    installed = all(struct.unpack('<I', read(pine, at, 4))[0] == ours for at, _, ours in calls(b))
    region = read(pine, b['region'], REGION_SIZE)
    slots = [dict(zip(('length', 'calls', 'last', 'table'), struct.unpack_from('<4I', region, SLOT_HEAD + SLOT_SIZE * k)))
             for k in range(2)]
    want = image(None, b)
    intact = region[:4] == MAGIC and region[STUB:SNAPS] == want[STUB:SNAPS]
    return dict(installed=installed, intact=intact, slots=slots)


def check_tables(pine, sc, b=B03):
    """True if the tables in EE RAM are still the scenario's (the canary of the region over the capture)."""
    return read(pine, b['region'] + TABLES, 2 * TABLE_SIZE) == image(sc, b)[TABLES:TABLES + 2 * TABLE_SIZE]


def force_fighters(pine, sc, b=B03):
    """The scenario's fighters into both fighter objects' ids and the mode block."""
    ids, cos = sc['fighters'], sc.get('costumes', [0, 0])
    for side in range(2):
        pine.call(bytes([WRITE16]) + struct.pack('<IH', b['fighters'][side] + F_ID, ids[side]))
        m = b['mode_block'] + MODE_SIDE * side
        write_words(pine, m + MODE_ID, [ids[side], cos[side]], WRITE16, 2)


def force_fighters_early(pine, sc, timeout, b=B03, poll=0.005) -> bool:
    """Wait for the title's pick of the next attract bout (scene 6 asking for scene 8: FUN_0019d150 has written its ids,
    FUN_001b16c0) and write the scenario's fighters at once, before scene 8's battle load reads them (about 5 frames on; the
    stage forced afterwards, `force_stage`, changes at that load's start, too late for the fighters: regression, the attract ran
    its own pair under the forced ids).  -> False after `timeout` seconds without the pick."""
    t0 = time.time()
    while time.time() - t0 < timeout:
        scene, nxt = struct.unpack('<ii', read(pine, b['scene'], 8))
        if scene == TITLE_SCENE and nxt == BATTLE_SCENE:
            force_fighters(pine, sc, b)
            return True
        time.sleep(poll)
    return False


def loaded_pair(pine, b=B03) -> list[int]:
    """Both fighters' loaded resource ids (+0x2322)."""
    return [struct.unpack('<h', read(pine, f + F_RESOURCE, 2))[0] for f in b['fighters']]


def forced_loaded(sc, loaded) -> bool:
    """Whether the loaded pair is the scenario's fighters, True without forced fighters.  The resource word keeps the fighter id
    itself; the KH11 loader maps the special ids to the packs they play (nt_ring_vm2.json: Night Terror 0x27 loads with the
    resource word 0x27 and Nightmare's pack a5 635)."""
    return 'fighters' not in sc or list(sc['fighters']) == list(loaded)


def fix_life(pine, b=B03):
    """Make the attract bout's hits deal damage.  Its two rules (docs/09 9.1): the director's maximum life of 1e6 in the intro
    phase (damage scale 0) -> both fighters' scale to the plain one (max 240, scale 1); the hit reaction's ratio := 0 while
    the attract kind DAT_00419d1c is set and life / 240 >= 1 (A10 0x1dacc0, after the knock-back group) -> both lives one
    float step below 240."""
    for f in b['fighters']:
        write_bytes(pine, f + F_SCALE, struct.pack('<3f', 1.0, 1.0, 240.0))
        pine.write32(f + F_LIFE, LIFE_BELOW_FULL)


def place_fighters(pine, sc, b=B03):
    """Move both fighters to the scenario's `place` (FUN_001e3670's words: the position, the body point and the followed point
    1.2 m above it, the lerp target, the push cleared); the height stays.  Written in the intro phase, after the game's placement."""
    place = sc.get('place')
    if not place:
        return
    for f, key in zip(b['fighters'], ('p1', 'p2')):
        x, z = place[key]
        y = struct.unpack('<f', read(pine, f + F_POS + 4, 4))[0]
        for base, dy in ((F_POS, 0.0), (F_TARGET, 0.0), (F_BODY, 0.0), (F_FOLLOW, 1.2)):
            write_bytes(pine, f + base, struct.pack('<3f', x, y + dy, z))
        write_bytes(pine, f + F_PUSH, struct.pack('<2f', 0.0, 0.0))


def phase(pine, b=B03):
    return struct.unpack('<ii', read(pine, b['phase'], 8))


def arm(pine, timeout, b=B03):
    """Wait for the bout's intro phase after the director's write of the 1e6 maximum life (phase 1, timer 0: both fighters'
    `+0x3a08` >= 1e6), fix the life scale, return (phase, timer).  The phase alone is not enough: a scene before the bout can
    run phase 1 too, and the bout's own phase 1 would then undo the fix."""
    t0 = time.time()
    while time.time() - t0 < timeout:
        p, t = phase(pine, b)
        if p == INTRO_PHASE and t > 0 and all(
                struct.unpack('<f', read(pine, f + F_SCALE + 8, 4))[0] >= INFINITE_LIFE for f in b['fighters']):
            fix_life(pine, b)
            return p, t
        time.sleep(ARM_POLL)
    raise TimeoutError('no bout reached its intro phase')


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--timeout', type=float, default=120.0, help='seconds to wait for the game code')
    sub = ap.add_subparsers(dest='cmd', required=True)
    for name in ('show', 'load'):
        sub.add_parser(name).add_argument('scenario', help='FILE:NAME')
    for name in ('install', 'status', 'clear'):
        sub.add_parser(name)
    a = ap.parse_args(argv[1:])
    if a.cmd == 'show':
        sc = load_scenario(a.scenario)
        print(describe(sc))
        for k, t in enumerate(sc['tables']):
            print('P%d:' % (k + 1), ' '.join('%04x' % w for w in t))
        return 0
    pine = Pine()
    try:
        if a.cmd == 'install':
            print('installed' if install(pine, a.timeout) else 'installed already')
        elif a.cmd == 'load':
            sc = load_scenario(a.scenario)
            load(pine, sc)
            print(describe(sc))
        elif a.cmd == 'clear':
            clear(pine)
        print(json.dumps(status(pine)))
    finally:
        pine.close()
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
