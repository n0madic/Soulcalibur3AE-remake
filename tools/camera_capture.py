#!/usr/bin/env python3
"""Ground-truth capture of the bout camera (docs/05-rendering-audio-ui.md 3) from a running PCSX2x6 via PINE (tools/pine_dump.py).

The camera views object 0x445820 (A10; +0x10 = the camera root) blends up to 8 sub-cameras (root +0xf8 + 4 k, weight +0x8c each,
FUN_00135598 / FUN_00135d60); the GameCamera (vtable 0x4b3dc8, update FUN_002291d8 + FUN_00132b20) follows the fighters.  Per
frame (a new P1 counter): the views object, the root, the camera shake's state (`shake`: views +0x70 .. +0xcf), every sub-camera (0x400 bytes), the director's mode DAT_00445808 and its
slot table 0x443a70, both fighters' blocks the GameCamera reads, the globals it reads and the render context head (camera position
+0x30, view direction +0x40) with its camera matrix.  The counter is read again after the blocks: a frame whose counter moved during
the reads is marked `ok = false`.  Blocks are stored as hex.

    python3 -I tools/camera_capture.py capture --frames 900 --out work/captures/camera_attract1.json [--build B03] [--only-game | --director]
        (--only-game: only the frames where the GameCamera has weight, the bouts; the other sub-cameras keep 0x140 bytes;
         --director: only the frames where another sub-camera has weight, with the whole slot table 0x443a70 (8 slots x 0x340
         + the pointers +0x1d70), every sub-camera whole, each slot's record pointer +0x18 (0x40 bytes) and each fighter's object +0xb94 (0x200);
         --throw: as --director, only the frames where the throw camera (slot 3, type 12) is on;
         --vsync: step on the VSync count DAT_00399590 (each frame's `v`) instead of P1's counter, which stands still while a round
         is set up;
         --pads FILE:NAME: that scenario's scripted bout (tools/pad_script.py, B03; start it before the emulator's first bout), every frame
         of it, as --director --vsync; --player: with the cameras of a player's bout, whose throws run the throw camera (the attract's
         do not), and both fighters' camera sets on the first frame (`sets`); --orbits A5_DIR: those throws' tracks as orbits;
         --settle --delay 0.006: the director's slots, the cameras and the fighters' blocks are read twice, and `ok` asks that nothing
         changed between: a read while the game works on the frame mixes two steps)
    python3 -I tools/camera_capture.py eyes --pads tools/pad_scenarios.json:auto_break --out work/captures/eye_mesh1.json
        (the bout read without a pause: per frame the root's eye as the frame's last tasks find it, against the drawn eye they write; a
         spark mesh leaves the shaken one in the root, docs/05 3.2 "The shake")
    python3 -I tools/camera_capture.py replay --out work/captures/camera_replay1.json   (right after the emulator)
        (a Standard bout won by a K.O. on one point of life: from the fight's end over the K.O. replay, phase 4, whose cameras are the views 1
         and 5, to phase 5's `REPLAY_AFTER` frames, as --director --vsync --settle, every frame; the replay's pad: `REPLAY_PADS`)
    python3 -I tools/camera_capture.py scenes --out work/captures/camera_scenes1.json   (right after the emulator)
        (a Standard bout's other cameras, read the same way: the entrances (phase 7), a round drawn at time up (phase 5 without a winner),
         CONTINUE? (phase 8) after the lost match, the continue's entrance and a second player's challenge in the fight: `Scenes`;
         --join: the challenge alone, in the first fight, stepped on P1's counter: the game runs the window's first two ticks between
         two VSyncs, so the other steps lose its first frame, `Join`)
"""
import argparse
import json
import os
import struct
import sys
import time
from typing import Any

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from pine_dump import Pine  # noqa: E402
from swing_capture import Batch, F_COUNTER, read  # noqa: E402

A10_SHIFT = {'A10': 0, 'B03': -0x600}         # data addresses: B03 = A10 - 0x600 (0x398a08 -> 0x398408)
FIGHTERS = (0x3dd980, 0x3fbb00)                # A10
VIEWS, DIRECTOR, SLOTS, CTX_PTR = 0x445820, 0x445808, 0x443a70, 0x398a08
CTX_OFF, CTX_HEAD = 0xd90, 0x80
SUBCAMS, SUB_BYTES, ROOT_BYTES = 8, 0x400, 0x320          # the root up to its shake words +0x300 .. +0x314
SHAKE_OFF, SHAKE_BYTES = 0x70, 0x60            # the views object's camera shake (FUN_00227bd0 [B03 0x2276e8]): `shake`
SHAKE_DECAYS = (0.5, 0.65, 0.5)                # the commands' defaults (A10 0x419df8)
SHAKE_EVERY, SHAKE_AMPLITUDES = 45, (0.09, 0.06, 0.12)   # --start-shakes
VSYNCS = 0x399590                              # A10: the VSyncs since the boot
F_BLOCKS = {'f0': (0x0, 0x20), 'f400': (0x400, 0x430), 'f1540': (0x1540, 0x1550), 'f2300': (0x2300, 0x2600),
            'f3b30': (0x3b30, 0x3b40), 'f3d60': (0x3d60, 0x3de0), 'f4370': (0x4370, 0x44a0), 'fb90': (0xb90, 0xb94),
            'f22c0': (0x22c0, 0x22f0)}                       # the side, .., the pad words +0x22d8 / +0x22e8 / +0x22ec
ARRAYS, ARRAY_STRIDE, ARRAY_BYTES = 0x54d0, 0x4000, 0x40 * 24   # the current matrix array (+0xb90), slots -1 .. 22
G_BLOCKS = {'g3995': (0x399500, 0x3995c0), 'g419d': (0x419d00, 0x419e40), 'g41a6': (0x41a640, 0x41a680),
            'g425b': (0x425b50, 0x425b60), 'g425d': (0x425d80, 0x425dc0), 'g4659': (0x465fd0, 0x4662a0), 'g5239': (0x5239f0, 0x5239f8),
            'g5237': (0x5237b0, 0x5237c0), 'g41b3': (0x41b310, 0x41b318),
            'g4435': (0x4435a0, 0x4435c0), 'g443a': (0x443a30, 0x443a70),    # the throw camera's globals, the orbit's flags by group
            'g41a6d': (0x41a6d0, 0x41a6e0), 'g41a88': (0x41a880, 0x41a890),    # +8 the challenger window's frames; the entrances' state, frames
            'slots': (SLOTS, SLOTS + 0x400)}
CONTACT_CODES, MESH_CODE = 0x3bc4, 3                 # fighter: its 19 contact codes; the one whose sparks start a spark mesh
PHASE_OFF = 0x28                                     # the g419d block's battle phase, then its timer
STEP_DELAY = 0.003
F_LIFE = 0x3a0c
REPLAY_PHASE, REPLAY_AFTER, REPLAY_NONE = 4, 30, 120        # replay: the frames of phase 5 to keep, with a replay before it and without
REPLAY_FIGHT, REPLAY_DELAY = 300, 0.006                     # ... the fight frames to record before the K.O.
# the player's pad over phase 4's time: none (view 1), then the pad camera's turns, tilts and zooms, then none again
REPLAY_PADS = ((60, 100, 0x400), (100, 130, 0x2000), (130, 160, 0x800), (160, 190, 0x1000), (190, 220, 0x200), (220, 250, 0x100))
GAME_VTABLE, OTHER_BYTES = 0x4b3dc8, 0x140          # A10 GameCamera vtable; the other sub-cameras keep their head only
SLOT_TABLE, SLOT_STRIDE, SLOT_OBJ, SLOT_REC = 0x1d94, 0x340, 0x30, 0x18   # director slots: object +0x30, its record pointer +0x18
THROW_SLOT, THROW_TYPE = 3, 12                      # --throw: the director's throw camera (slot 3 of type 12) is on
F_OBJ, F_OBJ_BYTES = 0xb94, 0x200                   # the showcase reads (P1 / P2 +0xb94) +0x74 / +0x174
BATTLE_KIND = 0x419d1c                              # A10 (u16): 1 / 2 an attract bout, 0 a player's (--player)
F_SETS, SETS_MAX = 0x3ddc, 0x200000                 # fighter: its camera sets (KH11 chunk 2: u32 n, u32 offsets[n + 1])
THROW_COMMAND, TRACK_FLAGS = 47, (-32767, -32765)   # the scripts' throw camera; its last argument for a camera track (05 3.2)
ORBIT_FLAGS = 0x1ff                                  # --orbits: any of the orbit's eight presets
INTRO_PHASE = 1
# scenes: the battle phases, the g419d block's winner (s8) and challenger's window, the clock's seconds, the pads and the frames
FIGHT, DRAW_PHASE, ENTRANCES, CONTINUE, GAME_OVER = 2, 5, 7, 8, 9
WINNER_OFF, WINDOW_OFF, SECONDS = 0x1a, 0x4c, 0x419d94
START, FULL_LIFE = 0x8000, 240.0
FIGHT_START, CONTINUE_FRAMES, WINDOW_FRAMES, JOIN_FRAMES, JOIN_DELAY = 60, 420, 0x140, 60, 0.0005
WATCH_MODE = 8                                               # the director's mode of the window
WATCH_COUNT = 3 * SLOT_STRIDE + SLOT_OBJ                    # in the slot table: the updates of slot 3's camera


def u32(b, o=0):
    return struct.unpack_from('<I', b, o)[0]


def capture(pine, build, frames, timeout, only_game=False, director=False, throw=False, hook=None, keep_all=False, vsync=False,
            delay=STEP_DELAY, settle=False, mark=0):
    """The frames of the capture; `hook(rec)` (optional) sees each kept record once it is stored and ends the capture by True, `keep_all` keeps the frames of a
    director capture where no other sub-camera has weight yet (tools/ending_capture.py), `vsync` steps on the VSync count,
    `settle` reads what the cameras step on twice (`ok` only without a change), `mark` (an address) steps on a change of that word too
    and reads a frame again until it is whole."""
    sh = A10_SHIFT[build]
    p1, p2 = (f + sh for f in FIGHTERS)
    clock = VSYNCS + sh if vsync else p1 + F_COUNTER
    out, last, t0 = [], None, time.time()
    while len(out) < frames and time.time() - t0 < timeout:
        b = Batch()
        b.add('c', p1 + F_COUNTER, 4)
        b.add('t', clock, 4)
        b.add('mark', mark or clock, 4)
        b.add('views', VIEWS + sh, 0x80)
        b.add('ctxp', CTX_PTR + sh, 4)
        r = b.run(pine)
        c, t = u32(r['c']), u32(r['t'])
        if (t, r['mark']) == last:
            continue
        last = (t, r['mark'])
        time.sleep(delay)
        root = u32(r['views'], 0x10)
        ctx = u32(r['ctxp']) + CTX_OFF
        if not (0x100000 <= root < 0x2000000 and 0x100000 <= ctx < 0x2000000):
            continue
        b = Batch()
        b.add('root', root, ROOT_BYTES)
        b.add('ctx', ctx, CTX_HEAD)
        b.add('dir', DIRECTOR + sh, 4)
        b.add('shake', VIEWS + sh + SHAKE_OFF, SHAKE_BYTES)
        for key, (lo, hi) in G_BLOCKS.items():
            b.add(key, lo + sh, (SLOT_TABLE if director and key == 'slots' else hi - lo))
        for k, f in enumerate((p1, p2)):
            for key, (lo, hi) in F_BLOCKS.items():
                b.add((k, key), f + lo, hi - lo)
        r2 = b.run(pine)
        again = Batch()
        again.ranges = [x for x in b.ranges if isinstance(x[0], tuple) or x[0] in ('root', 'dir', 'slots', 'shake')]
        b = Batch()
        subs = [u32(r2['root'], 0xf8 + 4 * k) for k in range(SUBCAMS)]
        for k, s in enumerate(subs):
            if 0x100000 <= s < 0x2000000:
                b.add(('sub', k), s, SUB_BYTES)
        for k, f in enumerate((p1, p2)):
            idx = struct.unpack('<i', r2[(k, 'fb90')])[0]
            if 0 <= idx < 3:
                b.add((k, 'arr'), f + ARRAYS + ARRAY_STRIDE * idx, ARRAY_BYTES)
        cm = u32(r2['ctx'], 8)
        if 0x100000 <= cm < 0x2000000:
            b.add('cam', cm, 0x40)
        if director:
            for k in range(8):
                o = k * SLOT_STRIDE + SLOT_OBJ + SLOT_REC
                rec_at = u32(r2['slots'], o) if o + 4 <= len(r2['slots']) else 0
                if 0x100000 <= rec_at < 0x2000000:
                    b.add(('rec', k), rec_at, 0x40)
            for k, f in enumerate((p1, p2)):
                b.add(('fo', k), f + F_OBJ, 4)
        b.add('t2', clock, 4)
        b.add('mark2', mark or clock, 4)
        r3 = b.run(pine)
        settled = True
        if settle:
            again.ranges += [x for x in b.ranges if x[0] in ('t2', 'mark2') or x[0][0] == 'sub']
            first = {**r2, **r3}
            settled = all(first[key] == v for key, v in again.run(pine).items())
        r4 = {}
        if director:
            b2 = Batch()
            for k in range(2):
                obj = u32(r3[('fo', k)])
                if 0x100000 <= obj < 0x2000000:
                    b2.add(k, obj, F_OBJ_BYTES)
            r4 = b2.run(pine)
        rec: dict[str, Any] = {'c': c, 'ok': (u32(r3['t2']), r3['mark2']) == last and settled, 'root_at': root, 'subs': subs}
        if vsync:
            rec['v'] = t
        if mark and not rec['ok']:
            last = None
        for key in ('views', 'ctxp'):
            rec[key] = r[key].hex()
        for key in ('root', 'ctx', 'dir', 'shake', *G_BLOCKS):
            rec[key] = r2[key].hex()
        rec['f'] = [{key: r2[(k, key)].hex() for key in F_BLOCKS} for k in range(2)]
        for k in range(2):
            if (k, 'arr') in r3:
                rec['f'][k]['arr'] = r3[(k, 'arr')].hex()
        game = [k for k in range(SUBCAMS) if ('sub', k) in r3 and u32(r3[('sub', k)]) == GAME_VTABLE + sh]
        if only_game and not any(struct.unpack_from('<f', r3[('sub', k)], 0x8c)[0] > 0.0 for k in game):
            continue
        if director and not throw and not keep_all and not any(struct.unpack_from('<f', r3[('sub', k)], 0x8c)[0] > 0.0
                                                               for k in range(SUBCAMS) if ('sub', k) in r3 and k not in game):
            continue
        if throw and not (struct.unpack_from('<i', r2['slots'], 4 * THROW_SLOT)[0] == THROW_TYPE
                          and u32(r2['slots'], THROW_SLOT * SLOT_STRIDE + SLOT_OBJ + 0x10) != 0):
            continue
        rec['sub'] = {str(k): (r3[('sub', k)] if k in game or director else r3[('sub', k)][:OTHER_BYTES]).hex()
                      for k in range(SUBCAMS) if ('sub', k) in r3}
        if director:
            rec['recs'] = {str(k): r3[('rec', k)].hex() for k in range(8) if ('rec', k) in r3}
            for k in range(2):
                rec['f'][k]['obj_at'] = u32(r3[('fo', k)])
                if k in r4:
                    rec['f'][k]['obj'] = r4[k].hex()
        if 'cam' in r3:
            rec['cam'] = r3['cam'].hex()
        out.append(rec)
        if hook and hook(rec):
            break
    return out


def shake_start(axis: int, amplitude: float) -> list[tuple[int, list[int]]]:
    """The writes (offset in the views object, u32 words) that start a camera shake, as FUN_00227a68 / 227ae0 / 227b58 leave its state
    (`remake/engine/camera_shake.gd`); the on word last, which lets the next update take the rest."""
    pending = [0.0] * 3
    pending[axis] = 0.75 * amplitude
    u32s = lambda v: list(struct.unpack('<%dI' % len(v), struct.pack('<%df' % len(v), *v)))  # noqa: E731
    return [(0x80, u32s(pending)), (0xb0, u32s(SHAKE_DECAYS)), (0xc0, [1, 0]), (0x90, [1])]


def shake_hook(pine, build: str, axis: int):
    """`capture`'s hook that starts a shake on `axis` (0 across, 1 up, 2 along) every SHAKE_EVERY kept frames: no captured bout runs command 17."""
    from pad_script import write_words
    n = 0

    def hook(_rec) -> None:
        nonlocal n
        n += 1
        if n % SHAKE_EVERY == SHAKE_EVERY // 2:
            for off, words in shake_start(axis, SHAKE_AMPLITUDES[n // SHAKE_EVERY % len(SHAKE_AMPLITUDES)]):
                write_words(pine, VIEWS + A10_SHIFT[build] + off, words)
    return hook


def poke_hook(pine, scenario):
    """`capture`'s hook that writes the scenario's `poke` at its fight frame (tools/pad_script.py); None without one."""
    from pad_script import poke
    if 'poke' not in scenario:
        return None

    def hook(rec) -> None:
        if poke(pine, scenario, *struct.unpack_from('<ii', bytes.fromhex(rec['g419d']), PHASE_OFF)):
            print('poked at fight frame %d' % scenario['poked'], file=sys.stderr)
    return hook


def player_hook(pine, build: str, then=None):
    """`capture`'s hook that makes the scripted attract bout a player's one for the cameras (--player): in the intro phase the battle kind 0,
    then the phase's timer back to its start (-1: the next update makes it 0), so the round's intro runs again as a player's (the
    great camera, the GameCamera's weight), the fight starts with the director's mode 4 and a throw's command 47 runs.  `then`:
    another hook."""
    from pad_script import WRITE16, write_words

    def hook(rec):
        block = bytes.fromhex(rec['g419d'])
        kind = BATTLE_KIND - G_BLOCKS['g419d'][0]
        if struct.unpack_from('<i', block, PHASE_OFF)[0] == INTRO_PHASE and struct.unpack_from('<H', block, kind)[0]:
            write_words(pine, BATTLE_KIND + A10_SHIFT[build], [0], WRITE16, 2)
            write_words(pine, G_BLOCKS['g419d'][0] + PHASE_OFF + 4 + A10_SHIFT[build], [0xffffffff])
        return then(rec) if then else None
    return hook


def camera_sets(pine, build: str) -> list[dict[str, Any]]:
    """Both fighters' camera sets as they lie in RAM: [{at, hex}]."""
    out: list[dict[str, Any]] = []
    for f in FIGHTERS:
        at = u32(read(pine, f + A10_SHIFT[build] + F_SETS, 4))
        if not 0x100000 <= at < 0x2000000 or any(s['at'] == at for s in out):
            continue
        n = u32(read(pine, at, 4))
        size = u32(read(pine, at + 4 + 4 * n, 4)) if n < 0x100 else 0
        if 0 < size <= SETS_MAX:
            out.append({'at': at, 'hex': read(pine, at, size).hex()})
    return out


def throw_flags(code: bytes, start: int) -> list[int]:
    """Where a script's throw cameras push the flags of a camera track (command 47's last constant, a big-endian s16)."""
    from force_commands import runs
    out = []
    for run in runs(code, start):
        for *pushes, _call in run:
            args = [struct.unpack_from('>h', code, pc + 1)[0] for pc in pushes]
            if len(args) == 3 and args[0] == THROW_COMMAND and args[2] in TRACK_FLAGS:
                out.append(pushes[2] + 1)
    return out


def force_orbits(pine, a5_dir: str, low: int) -> int:
    """Give both fighters' throw cameras in RAM the low flags `low` (the orbit's: bit 0 with the presets' bits 1 .. 8); the calls rewritten."""
    from force_commands import Forcer, F_PACK, HEAD, mv
    packs, done = Forcer(a5_dir, calls=[(THROW_COMMAND,)]).packs, set()
    for f in FIGHTERS:
        at = u32(read(pine, f + A10_SHIFT['B03'] + F_PACK, 4))
        name, c0 = packs.get(read(pine, at, HEAD), ('', b''))
        if not name or at in done:
            continue
        pack = mv.Kh11(c0)
        code = bytearray(c0)
        for start in {pack.script_off(m) for m in pack.all_ids()}:
            if 0 <= start < len(c0):
                for i in throw_flags(c0, start):
                    struct.pack_into('>h', code, i, low)
        for i in range(0, len(c0) & ~3, 4):
            if code[i:i + 4] != c0[i:i + 4]:
                pine.write32(at + i, u32(code, i))
                done.add(at)
    return len(done)


def eye_rows(reads):
    """One row per change of the drawn eye (`ctx`, which the frame's last tasks write) out of the reads of `eyes`: the root's eye then,
    the shake's words, the step, and the sides whose contact codes held `MESH_CODE` in a read since the row before."""
    rows, last, mesh = [], None, set()
    for r in reads:
        mesh |= {side for side in range(2) if MESH_CODE in r[('codes', side)]}
        if last is not None and r['ctx'] != last:
            phase, timer = struct.unpack('<ii', r['phase'])
            rows.append({'phase': phase, 'timer': timer, 'steps': struct.unpack_from('<i', r['state'], 4)[0], 'mesh': sorted(mesh),
                         **{key: r[key].hex() for key in ('eye', 'ctx', 'root_shake')}})
            mesh = set()
        last = r['ctx']
    return rows


def eyes(pine, build, scenario, timeout):
    """`eye_rows` of a scripted bout, read without a pause (about 100 reads a frame), until the script's last frame."""
    from pad_script import poke
    sh = A10_SHIFT[build]
    b = Batch()
    b.add('views', VIEWS + sh, 0x80)
    b.add('ctxp', CTX_PTR + sh, 4)
    r = b.run(pine)
    root, ctx = u32(r['views'], 0x10), u32(r['ctxp']) + CTX_OFF
    b = Batch()
    b.add('phase', G_BLOCKS['g419d'][0] + sh + PHASE_OFF, 8)
    b.add('state', VIEWS + sh + 0xc0, 8)                       # fresh, the steps
    b.add('root_shake', root + 0x300, 0x14)
    b.add('eye', root + 0x10, 12)
    for k, f in enumerate(FIGHTERS):
        b.add(('codes', k), f + sh + CONTACT_CODES, 19)
    b.add('ctx', ctx + 0x30, 12)
    reads, end, t0 = [], max(len(t) for t in scenario['tables']), time.time()
    while time.time() - t0 < timeout:
        r = b.run(pine)
        phase, timer = struct.unpack('<ii', r['phase'])
        poke(pine, scenario, phase, timer)
        if phase == 2 and timer >= end:
            break
        if not reads or r != reads[-1]:
            reads.append(r)
    return eye_rows(reads)


def save(frames: list[dict[str, Any]], out: str) -> int:
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    with open(out, 'w') as f:
        json.dump(frames, f)
    print('%d frames, %d ok -> %s' % (len(frames), sum(o['ok'] for o in frames), out), file=sys.stderr)
    return 0


def replay_hook(pad, before: int = 0):
    """`capture`'s hook of a K.O. replay: plays `REPLAY_PADS` (`pad(bits)` writes the player's pad) on phase 4's time and ends the
    capture `REPLAY_AFTER` frames into phase 5; `before`: frames of a phase 5 without a replay that end it too."""
    seen = []

    def hook(rec) -> bool:
        phase, timer = struct.unpack_from('<ii', bytes.fromhex(rec['g419d']), PHASE_OFF)
        if phase == REPLAY_PHASE:
            seen.append(timer)
            pad(next((bits for lo, hi, bits in REPLAY_PADS if lo <= timer < hi), 0))
        return phase == REPLAY_PHASE + 1 and timer >= (REPLAY_AFTER if seen else before)
    return hook


def won_round(pine, build: str, timeout: float):
    """A Standard run's first round, which the player wins on the opponent's last point of life, played up to its end (the phases 3 /
    4 before a K.O. replay); -> its legend_capture.Driver, the pad let go."""
    import legend_capture as L
    from results_capture import Driver
    d = Driver(pine)
    d.start()
    life = FIGHTERS[1] + A10_SHIFT[build] + F_LIFE
    words = G_BLOCKS['g419d'][0] + A10_SHIFT[build]
    t0, polls = time.time(), 0
    while time.time() - t0 < timeout:
        b = Batch()
        b.add('profile', words + 2, 2)
        b.add('phase', words + PHASE_OFF, 8)
        b.add('life', life, 4)
        r = b.run(pine)
        phase, timer = struct.unpack('<ii', r['phase'])
        fight = struct.unpack('<h', r['profile'])[0] == 1 and phase == 2
        if struct.unpack('<h', r['profile'])[0] == 1 and phase in (3, REPLAY_PHASE):
            break
        if fight and timer > REPLAY_FIGHT and struct.unpack('<f', r['life'])[0] > 1.0:
            pine.write32(life, struct.unpack('<I', struct.pack('<f', 1.0))[0])
        polls += 1
        d.pad(L.PAD_A | L.PAD_RIGHT if fight and polls % 6 < 3 else 0)
        d.free()
    d.pad(0)
    return d


def replay(pine, build: str, timeout: float) -> list[dict[str, Any]]:
    """The K.O. replay of `won_round`."""
    d = won_round(pine, build, timeout)
    return capture(pine, build, 1 << 30, timeout, director=True, keep_all=True, vsync=True, delay=REPLAY_DELAY, settle=True,
                   hook=replay_hook(d.pad, REPLAY_NONE))


class Scenes:
    """`capture`'s hook of a Standard run by the scenes of `scenes`: it writes the lives, the clock and both pads (`driver`: a
    legend_capture.Driver) and keeps the frames of the wanted scenes, each with the frame before it; the others become {}."""

    def __init__(self, driver):
        self.d = driver
        self.drawn = self.continued = self.over = False
        self.phase = -1
        self.stop = 0                                       # the frames of the challenger's window
        self.before: dict[str, Any] | None = None

    @staticmethod
    def wanted(phase: int, timer: int, winner: int, window: int) -> bool:
        return (phase in (ENTRANCES, CONTINUE) or phase == DRAW_PHASE and winner < 0 or window != 0
                or phase == INTRO_PHASE and timer < 2)

    def lives(self, one: float, two: float) -> None:
        word = lambda v: struct.unpack('<I', struct.pack('<f', v))[0]  # noqa: E731
        self.d._write([(f + A10_SHIFT['B03'] + F_LIFE, word(v)) for f, v in zip(FIGHTERS, (one, two), strict=True)])

    def pads(self, one: int, two: int) -> None:
        import legend_capture as L
        self.d._write([(L.PAD1 + L.PAD_STRIDE * k + o, bits) for k, bits in enumerate((one, two)) for o in L.PAD_WORDS])
        self.d.free()

    def __call__(self, rec: dict[str, Any]) -> bool:
        block = bytes.fromhex(rec['g419d'])
        phase, timer = struct.unpack_from('<ii', block, PHASE_OFF)
        winner, window = block[WINNER_OFF] - 256 * (block[WINNER_OFF] > 127), struct.unpack_from('<i', block, WINDOW_OFF)[0]
        if self.phase == CONTINUE and phase not in (CONTINUE, GAME_OVER):
            self.continued = True
        if self.phase == DRAW_PHASE and phase != DRAW_PHASE and winner < 0:
            self.drawn = True
        self.phase = phase
        pulse = START if timer % 8 < 4 else 0
        one = two = 0
        if window:
            self.stop += 1
        elif phase == FIGHT and self.continued:
            two = pulse if timer >= FIGHT_START else 0
        elif phase == FIGHT and self.drawn:
            if timer >= FIGHT_START:
                self.lives(1.0, FULL_LIFE)
        elif phase == FIGHT:
            self.lives(FULL_LIFE, FULL_LIFE)
            if timer == FIGHT_START:
                self.d._write([(SECONDS + A10_SHIFT['B03'], 1)])
        elif phase == CONTINUE and timer >= CONTINUE_FRAMES:
            one = pulse
        self.pads(one, two)
        if self.wanted(phase, timer, winner, window):
            self.before = None
        else:
            if self.before is not None:
                self.before.clear()
            self.before = rec
        return self.stop >= WINDOW_FRAMES or phase == GAME_OVER


class Join(Scenes):
    """`Scenes` of the challenge alone: the second player's start in the first fight, the window's `JOIN_FRAMES` frames, each read
    after its camera's update alone (`WATCH_COUNT` the window's own count): the emulator waits at each VSync wherever the EE stands,
    and the window's first tick runs over one, in the middle of the camera's set-up.  The frame before the first one is the last of the
    fight's own cameras, not the start's."""

    def __init__(self, driver):
        super().__init__(driver)
        self.continued = True

    @staticmethod
    def wanted(phase: int, timer: int, winner: int, window: int) -> bool:
        return window != 0

    def __call__(self, rec: dict[str, Any]) -> bool:
        window = struct.unpack_from('<i', bytes.fromhex(rec['g41a6d']), 8)[0]
        count = struct.unpack_from('<i', bytes.fromhex(rec['slots']), WATCH_COUNT)[0]
        mode = struct.unpack_from('<i', bytes.fromhex(rec['dir']), 0)[0]
        fight, self.before = self.before, None
        done = super().__call__(rec) or window >= JOIN_FRAMES
        if not rec['ok'] or (count != window if window else mode == WATCH_MODE):
            rec.clear()
            self.before = None if window else fight
        elif not window and fight is not None:
            fight.clear()
        return done


def scenes(pine, build: str, timeout: float, join: bool = False) -> list[dict[str, Any]]:
    """`Scenes` of a Standard run, from its first battle's load on; `join`: `Join` on P1's counter (the frames' `v`) and the
    window camera's count."""
    from results_capture import Driver
    d = Driver(pine)
    d.start()
    d.pad(0)
    frames = capture(pine, build, 1 << 30, timeout, director=True, keep_all=True, vsync=not join, delay=JOIN_DELAY if join else REPLAY_DELAY,
                     settle=True, hook=Join(d) if join else Scenes(d), mark=SLOTS + A10_SHIFT[build] + WATCH_COUNT if join else 0)
    return [{'v': f['c'], **f} for f in frames if f]


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--frames', type=int, default=900)
    c.add_argument('--timeout', type=float, default=600.0)
    c.add_argument('--build', default='B03', choices=sorted(A10_SHIFT))
    c.add_argument('--out', required=True)
    c.add_argument('--only-game', action='store_true', help='keep only the frames where the GameCamera has weight')
    c.add_argument('--director', action='store_true', help='keep only the frames where another sub-camera has weight, whole slots')
    c.add_argument('--throw', action='store_true', help='with --director: only the frames where the throw camera (slot 3, type 12) is on')
    c.add_argument('--vsync', action='store_true', help="step on the VSync count, not on P1's counter")
    c.add_argument('--settle', action='store_true', help='read what the cameras step on twice, `ok` only without a change')
    c.add_argument('--delay', type=float, default=STEP_DELAY, help="seconds from a new count to the reads: past the game's own work on the frame")
    c.add_argument('--pads', metavar='FILE:NAME', help="capture that scenario's scripted bout (tools/pad_script.py), every frame")
    c.add_argument('--player', action='store_true', help="with --pads: the cameras of a player's bout (the battle kind 0), the throw camera with them")
    c.add_argument('--orbits', metavar='A5_DIR', help="with --pads: the throws' camera tracks run as orbits (their flags rewritten in RAM); "
                   'restart the emulator after it')
    c.add_argument('--start-shakes', type=int, choices=(0, 1, 2), metavar='AXIS',
                   help='write a camera shake (0 across, 1 up, 2 along the view) into the state every %d frames' % SHAKE_EVERY)
    k = sub.add_parser('replay', help='the K.O. replay of a Standard bout')
    k.add_argument('--timeout', type=float, default=400.0)
    k.add_argument('--build', default='B03', choices=['B03'])
    k.add_argument('--out', required=True)
    n = sub.add_parser('scenes', help="a Standard bout's entrances, a drawn round, CONTINUE? and a challenger")
    n.add_argument('--timeout', type=float, default=600.0)
    n.add_argument('--build', default='B03', choices=['B03'])
    n.add_argument('--out', required=True)
    n.add_argument('--join', action='store_true', help='the challenge alone, in the first fight, from the window\'s first frame on')
    e = sub.add_parser('eyes', help="the root's eye against the drawn one, once a frame of a scripted bout")
    e.add_argument('--pads', metavar='FILE:NAME', required=True)
    e.add_argument('--timeout', type=float, default=600.0)
    e.add_argument('--build', default='B03', choices=sorted(A10_SHIFT))
    e.add_argument('--out', required=True)
    a = ap.parse_args(argv[1:])
    if a.cmd in ('replay', 'scenes'):
        from intro_capture import connect
        pine = connect()
        if pine is None:
            print('no PINE', file=sys.stderr)
            return 1
        return save(replay(pine, a.build, a.timeout) if a.cmd == 'replay' else scenes(pine, a.build, a.timeout, a.join), a.out)
    pine = Pine()
    if a.cmd == 'eyes':
        import motion_capture as M
        import pad_script as P
        scenario, = P.load_scenarios(a.pads)
        try:
            M.start_scripted(pine, a.build, scenario, a.timeout)
            rows = eyes(pine, a.build, scenario, a.timeout)
        finally:
            P.clear(pine)
        os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
        with open(a.out, 'w') as f:
            json.dump(rows, f)
        print('%d frames, a spark mesh in %d -> %s' % (len(rows), sum(bool(r['mesh']) for r in rows), a.out), file=sys.stderr)
        return 0
    if a.pads:
        import motion_capture as M
        import pad_script as P
        scenario, = P.load_scenarios(a.pads)
        try:                                             # a load cut short by PINE must not leave its script armed
            M.start_scripted(pine, a.build, scenario, a.timeout)
            if a.orbits:
                print('%d packs with orbits' % force_orbits(pine, a.orbits, ORBIT_FLAGS), file=sys.stderr)
            hook = poke_hook(pine, scenario)
            frames = capture(pine, a.build, a.frames, a.timeout, director=True, keep_all=True, vsync=True, delay=a.delay, settle=a.settle,
                             hook=player_hook(pine, a.build, hook) if a.player else hook)
            if a.player and frames:
                frames[0]['sets'] = camera_sets(pine, a.build)
        finally:
            P.clear(pine)
            if a.player:                                 # the attract ends its own bout at 2400 frames, a player's runs to the match's end
                P.write_words(pine, BATTLE_KIND + A10_SHIFT[a.build], [1], P.WRITE16, 2)
    else:
        frames = capture(pine, a.build, a.frames, a.timeout, a.only_game, a.director or a.throw, a.throw, vsync=a.vsync,
                         delay=a.delay, settle=a.settle, hook=None if a.start_shakes is None else shake_hook(pine, a.build, a.start_shakes))
    return save(frames, a.out)


if __name__ == '__main__':
    sys.exit(main(sys.argv))
