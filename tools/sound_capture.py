#!/usr/bin/env python3
"""Ground-truth capture of the sound engine's buses and sliders (docs/05-rendering-audio-ui.md 5.1 "The buses and sliders") from a
running PCSX2x6 (B03) via PINE (tools/pine_dump.py), for remake/tests/test_sound_bus.gd (SC3_SOUND_CAPTURE).

`capture` first polls the attract (`--attract` seconds), then joins on free play and plays a Standard bout with the driver of
tools/results_capture.py, so the capture holds the attract, the join, the mode select, the select, a battle load and a bout.
Every poll reads the frame 0x398f88 before and after, the scene 0x41a708, the battle phase 0x419728, the five sliders 0x53c008
(current, step, target each), the words of the buses 6 .. 14 (0x464484 + 4 bus) and the 32 bus volumes 0x55090c + 0x20 bus.
sc3_sound_frame writes them within a frame: a poll is kept only when two reads in one frame agree (`ok`), and `reduce` keeps the
last such poll of each frame.

`voices` polls the voices instead, of the attract or (--play) of a Standard run from the join on, for remake/tests/test_voice_mix.gd
(SC3_VOICE_CAPTURE): the key-ons asleep (the 16 task
pointers 0x528e28 and their tasks: function, frames left +0x26, the request +0x50), the bank engine 0x45f078 (its copy state +8), the
engine's shift register 0x4e49b0 and the 48 voice records 0x552578, with every bank entry a voice names.

`music` polls the first stream's words over the scene changes, for remake/tests/test_music_scenes.gd (SC3_MUSIC_CAPTURE): the attract
(`--attract` seconds), a training game whose clock is run down to its results and the ranking screen, then a Standard bout which a
challenger stops, to the versus' select.  Every frame: the scene, the one asked for, the phase, the level's words 0x464840 .. 0x464850
(level, target, the level before, step, stop at the end), the track 0x464858, the file loaded into memory 0x528eb0 (address, file, 1
once it is in), the first bytes of the stream's ADXT handle 0x45f3c0 (+1 its status), and the change itself: the scene manager's steps in
the scene 0x41a714, its tasks (+0x30 of the task 0x41a720), the list of file reads 0x39ba24 (the next scene waits for both to be empty,
FUN_00192768) with the sounds' key-ons among them (`keyed`: their tasks' update, sleep and request), the held picture 0x398f5c and the
brightness 0x41a75c; for CONTINUE? the phase's frame 0x41972c, player 1's offer +0x39b4 and his count +0x39c0 / +0x39c4.  With `--continues` (SC3_CONTINUE_CAPTURE) it plays a Standard run instead, whose word CHARACTER CHANGE
AT CONTINUE 0x437908 is held at 1 in RAM: the human loses, starts on CONTINUE? at the phase frames CONTINUE_PRESSES and picks again.

    python3 -I tools/sound_capture.py capture --out work/captures/sound_state1.json
    python3 -I tools/sound_capture.py voices --seconds 330 --out work/captures/voices_attract1.json
    python3 -I tools/sound_capture.py voices --play --seconds 90 --out work/captures/voices_standard1.json
    python3 -I tools/sound_capture.py music --out work/captures/music_scenes3.json
    python3 -I tools/sound_capture.py music --continues --out work/captures/music_continue1.json
    python3 -I tools/sound_capture.py summary work/captures/sound_state1.json
"""
from __future__ import annotations

import argparse
import json
import logging
import os
import struct
import sys
import time
from typing import Any

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import legend_capture as L  # noqa: E402
import results_capture as R  # noqa: E402

log = logging.getLogger('sound_capture')

SLIDERS_AT, SLIDERS = 0x53c008, 5          # (current, step, target) f32 each
WORDS_AT, FIRST_WORD, WORDS = 0x464484, 6, 9   # the words of the buses 6 .. 14
BUSES_AT, BUS_STEP, BUSES = 0x55090c, 0x20, 32
PHASE = 0x419728
ASLEEP, SLEEPERS = 0x528e28, 16            # FUN_00275628's list of the key-ons that wait
TASK_READ = 0xb0
T_PARENT, T_UPDATE, T_SLEEP, T_REQUEST = 0x8, 0x14, 0x26, 0x50   # a task: the one it is under, its update, its sleep, a key-on's request
ENGINE, ENGINE_READ = 0x45f078, 0x20
REGISTER = 0x4e49b0
VOICES_AT, VOICE, VOICES = 0x552578, 0x6c, 48
V_ENTRY, ENTRY = 0x20, 0x50                # a voice's bank entry
RAM_TOP = 0x2000000
LEVEL_AT, LEVEL_READ = 0x464840, 0x1c      # the music's level, target, level before, step (f32), stop at the end (s32), -, track
MEMORY_AT = 0x528eb0                       # the file loadbgm reads: its address, its id, 1 once it is in
STREAM, STREAM_READ = 0x45f3c0, 8          # the first ADXT handle; its status at +1
NEXT_SCENE = 0x41a70c
STEPS = 0x41a714                           # the scene manager's steps since the scene's task was made
MANAGER, CHILDREN = 0x41a720, 0x30         # its task; the tasks under it (s16)
READS = 0x39ba24                           # the list of the file reads under way, 0 without one
HOLD, BRIGHT = 0x398f5c, 0x41a75c          # the picture held on the display (u8); the picture's brightness
CLOCK = 0x419794                           # the fight clock's seconds
TIMER = 0x41972c                           # the battle phase's frame, stepped before its handler; -1 at a phase change
CONTINUE = 8                               # the battle phase of CONTINUE?
CHARACTER_CHANGE = 0x437908                # CHARACTER CHANGE AT CONTINUE as the join reads it (the setting itself is not written)
F_OFFER, F_COUNT = 0x39b4, 0x39c0          # a fighter's continue offer; its count and the frames left of the number
CONTINUE_PRESSES = ((2, 9, 10, 93), (11,), (91,), (95,), (96,), (40,))   # `--continues`: the phase frames of each CONTINUE?'s starts
FIGHT, FIGHT_START = 2, 60
SCENE_RANKING = 10


def key_on(task: bytes) -> list[int]:
    """[update, frames left to sleep, the request's bank, sub-bank, entry] of a key-on's task."""
    return [L.u32(task, T_UPDATE), *struct.unpack_from('<h', task, T_SLEEP), *struct.unpack_from('<3i', task, T_REQUEST)]


def decode(r: dict[Any, bytes]) -> dict[str, Any]:
    """One read of the blocks: {sl, words, bus}."""
    return {'sl': list(struct.unpack('<%df' % (3 * SLIDERS), r['sl'])), 'words': list(struct.unpack('<%df' % WORDS, r['words'])),
            'bus': [L.f32(r['bus'], BUS_STEP * k) for k in range(BUSES)]}


def reduce(samples: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """The last settled poll of each frame, in order."""
    out: list[dict[str, Any]] = []
    for s in samples:
        if not s['ok']:
            continue
        if out and out[-1]['frame'] == s['frame']:
            out[-1] = s
        else:
            out.append(s)
    return out


def summary(frames: list[dict[str, Any]]) -> list[str]:
    parts: dict[str, int] = {}
    moving = 0
    for f in frames:
        parts[f['part']] = parts.get(f['part'], 0) + 1
        moving += any(f['sl'][3 * k] != f['sl'][3 * k + 2] for k in range(SLIDERS))
    return ['%d frames: %s; a slider on its way on %d' % (len(frames), parts, moving)]


class Driver(R.Driver):
    """The Standard run's driver, every poll reading the sound blocks twice."""

    def sample(self, part: str, with_run: bool = False) -> dict[str, Any] | None:   # noqa: ARG002 (the base's signature)
        from swing_capture import Batch
        b = Batch()
        b.add('fr', L.FRAMES, 4)
        b.add('scene', L.SCENE, 4)
        b.add('phase', PHASE, 4)
        b.add('sl', SLIDERS_AT, 12 * SLIDERS)
        b.add('words', WORDS_AT + 4 * FIRST_WORD, 4 * WORDS)
        b.add('bus', BUSES_AT, BUS_STEP * (BUSES - 1) + 4)
        b.add('fr2', L.FRAMES, 4)
        r1, r2 = b.run(self.p), b.run(self.p)
        s = {'frame': L.u32(r1['fr']), 'ok': r1 == r2 and r1['fr'] == r1['fr2'], 'part': part, 'scene': L.s32(r1['scene']),
             'phase': L.s32(r1['phase']), **decode(r1)}
        self.samples.append(s)
        return s

    def run(self, seconds: float, attract: float = 0.0) -> list[dict[str, Any]]:
        t0 = time.time()
        while time.time() - t0 < attract:                  # no pads: the attract as it is
            self.sample('attract')
        self.start()
        t0 = time.time()
        while time.time() - t0 < seconds:
            self.pad(0)
            self.sample('battle')
        return reduce(self.samples)


class VoicePoll:
    """The voices and the key-ons asleep: `poll` keeps the last read of each frame whose blocks two reads agree on."""

    def __init__(self, p: Any) -> None:
        self.p = p
        self.frames: list[dict[str, Any]] = []
        self.entries: dict[str, str] = {}
        self.tasks: list[int] = []
        self.known: set[int] = set()

    def poll(self, part: str = 'attract') -> None:
        from swing_capture import Batch
        b = Batch()
        for key, at, size in (('fr', L.FRAMES, 4), ('phase', PHASE, 4), ('scene', L.SCENE, 4), ('asleep', ASLEEP, 4 * SLEEPERS),
                              ('engine', ENGINE, ENGINE_READ), ('reg', REGISTER, 2), ('voices', VOICES_AT, VOICE * VOICES)):
            b.add(key, at, size)
        for a in self.tasks:
            b.add(a, a, TASK_READ)
        new = sorted(self.known - {int(k) for k in self.entries})
        for a in new:
            b.add(('entry', a), a, ENTRY)
        b.add('fr2', L.FRAMES, 4)
        r1, r2 = b.run(self.p), b.run(self.p)
        for a in new:
            self.entries[str(a)] = r1[('entry', a)].hex()
        now = [L.u32(r1['asleep'], 4 * k) for k in range(SLEEPERS)]
        want = [a for a in now if 0x100000 <= a < RAM_TOP]
        settled = r1 == r2 and r1['fr'] == r1['fr2'] and all(a in self.tasks for a in want)
        self.tasks = want
        if not settled:
            return
        self.known |= {a for a in (L.u32(r1['voices'], VOICE * k + V_ENTRY) for k in range(VOICES)) if 0x100000 <= a < RAM_TOP}
        row = {'frame': L.u32(r1['fr']), 'part': part, 'scene': L.s32(r1['scene']), 'phase': L.s32(r1['phase']),
               'tasks': {str(k): [a, r1[a].hex()] for k, a in enumerate(now) if a in want}, 'engine': r1['engine'].hex(),
               'reg': r1['reg'].hex(), 'voices': r1['voices']}
        if self.frames and self.frames[-1]['frame'] == row['frame']:
            self.frames[-1] = row
        else:
            self.frames.append(row)

    def data(self) -> dict[str, Any]:
        """{frames, entries}: a frame's `voices` hold the records that changed since the frame before (all of the first's)."""
        out, last = [], None
        for f in self.frames:
            v = f['voices']
            out.append({**f, 'voices': {str(k): v[VOICE * k:VOICE * (k + 1)].hex() for k in range(VOICES)
                                        if last is None or v[VOICE * k:VOICE * (k + 1)] != last[VOICE * k:VOICE * (k + 1)]}})
            last = v
        return {'frames': out, 'entries': self.entries}


class VoiceDriver(R.Driver):
    """The Standard run's driver polling the voices."""

    def __init__(self, pine: Any) -> None:
        super().__init__(pine)
        self.voices = VoicePoll(pine)

    def sample(self, part: str, with_run: bool = False) -> None:   # noqa: ARG002 (the base's signature)
        self.voices.poll(part)


def voices(p: Any, seconds: float, play: bool = False) -> dict[str, Any]:
    """`seconds` of the attract, or with `play` a Standard run from the join on, the pads idle in the bout."""
    d = VoiceDriver(p)
    if play:
        d.start()
    t0 = time.time()
    while time.time() - t0 < seconds:
        if play:
            d.pad(0)
        d.sample('battle' if play else 'attract')
    return d.voices.data()


class MusicPoll:
    """The first stream's words: `poll` keeps the last read of each frame whose blocks two reads agree on."""

    def __init__(self, p: Any) -> None:
        self.p = p
        self.handle = 0
        self.manager = 0
        self.tasks: list[int] = []
        self.frames: list[dict[str, Any]] = []

    def poll(self, part: str) -> None:
        from swing_capture import Batch
        b = Batch()
        for key, at, size in (('fr', L.FRAMES, 4), ('scene', L.SCENE, 4), ('next', NEXT_SCENE, 4), ('phase', PHASE, 4),
                              ('level', LEVEL_AT, LEVEL_READ), ('memory', MEMORY_AT, 12), ('stream', STREAM, 4), ('steps', STEPS, 4),
                              ('manager', MANAGER, 4), ('reads', READS, 4), ('hold', HOLD, 1), ('bright', BRIGHT, 4), ('timer', TIMER, 4),
                              ('asleep', ASLEEP, 4 * SLEEPERS), ('offer', L.FIGHTERS[0] + F_OFFER, 4), ('count', L.FIGHTERS[0] + F_COUNT, 8)):
            b.add(key, at, size)
        if self.handle:
            b.add('handle', self.handle, STREAM_READ)
        if self.manager:
            b.add('children', self.manager + CHILDREN, 2)
        for a in self.tasks:
            b.add(a, a, TASK_READ)
        b.add('fr2', L.FRAMES, 4)
        r1, r2 = b.run(self.p), b.run(self.p)
        read_handle = self.handle != 0
        manager = self.manager
        want = [a for a in struct.unpack('<%dI' % SLEEPERS, r1['asleep']) if 0x100000 <= a < RAM_TOP]
        known, self.tasks = self.tasks, want
        self.handle, self.manager = (a if 0x100000 <= a < RAM_TOP else 0 for a in (L.u32(r1['stream']), L.u32(r1['manager'])))
        if r1 != r2 or r1['fr'] != r1['fr2'] or any(a not in known for a in want):
            return
        row = {'frame': L.u32(r1['fr']), 'part': part, 'scene': L.s32(r1['scene']), 'next': L.s32(r1['next']), 'phase': L.s32(r1['phase']),
               'level': list(struct.unpack_from('<4f', r1['level'])), 'stop': L.s32(r1['level'], 0x10), 'track': L.s32(r1['level'], 0x18),
               'memory': list(struct.unpack('<3i', r1['memory'])), 'status': r1['handle'][1] if read_handle else None,
               'steps': L.s32(r1['steps']), 'reads': int(L.u32(r1['reads']) != 0), 'hold': r1['hold'][0], 'bright': L.f32(r1['bright']),
               'children': struct.unpack('<h', r1['children'])[0] if 'children' in r1 else None, 'timer': L.s32(r1['timer']),
               'offer': L.s32(r1['offer']), 'count': list(struct.unpack('<2i', r1['count'])),
               'keyed': [key_on(r1[a]) for a in want if L.u32(r1[a], T_PARENT) == manager]}
        if self.frames and self.frames[-1]['frame'] == row['frame']:
            self.frames[-1] = row
        else:
            self.frames.append(row)


class MusicDriver(R.TrainingDriver):
    """A training game to its results and the ranking screen, then a Standard bout a second player's Start stops."""

    def __init__(self, pine: Any) -> None:
        super().__init__(pine)
        self.music = MusicPoll(pine)

    def sample(self, part: str, with_run: bool = False) -> None:   # noqa: ARG002 (the base's signature)
        self.music.poll(part)

    def pads(self, one: int, two: int) -> None:
        self._write([(L.PAD1 + L.PAD_STRIDE * k + o, bits) for k, bits in enumerate((one, two)) for o in L.PAD_WORDS])
        self.free()

    def until(self, scene: int, seconds: float, part: str, act: Any = None) -> bool:
        """Polls until `scene` runs, `act(frames of the last poll)` choosing both pads' bits (idle without it)."""
        t0 = time.time()
        while time.time() - t0 < seconds:
            if self.scene() == scene:
                return True
            one, two = act() if act else (0, 0)
            self.pads(one, two)
            self.sample(part)
        return False

    def in_fight(self) -> bool:
        phase, timer = struct.unpack('<2i', self.read(PHASE, 8))
        return self.scene() == L.SCENE_BATTLE and phase == FIGHT and timer >= FIGHT_START

    def run_down(self) -> tuple[int, int]:
        if self.in_fight() and L.s32(self.read(CLOCK, 4)) > 1:
            self._write([(CLOCK, 1)])
        return 0, 0

    def challenge(self) -> tuple[int, int]:
        return 0, L.PAD_START if self.in_fight() and int(time.time() * 5) % 2 else 0

    def run(self, seconds: float, attract: float = 0.0) -> list[dict[str, Any]]:
        t0 = time.time()
        while time.time() - t0 < attract:
            self.sample('attract')
        self.start()
        log.info('results %s', self.until(L.SCENE_RESULTS, seconds, 'training', self.run_down))
        log.info('ranking %s', self.until(SCENE_RANKING, seconds, 'results'))
        self.hold(0, 5.0, 'ranking')
        self.ENTRY, self.MODE, self.NAME = L.MENU_STANDARD, L.MODE_STANDARD, 'Standard'
        self.start()
        log.info('select %s', self.until(L.SCENE_SELECT, seconds, 'challenge', self.challenge))
        self.hold(0, 5.0, 'select')
        return self.music.frames


class ContinueDriver(MusicDriver):
    """A Standard run with CHARACTER CHANGE AT CONTINUE on: the human loses, starts on CONTINUE? and picks again, once for each entry of
    CONTINUE_PRESSES.  The rows of the frames whose logic had a start pressed carry `press`."""

    def lose(self) -> tuple[int, int]:
        self._write([(CHARACTER_CHANGE, 1)])
        phase = L.s32(self.read(PHASE, 4))
        if self.scene() == L.SCENE_BATTLE and phase in (FIGHT, FIGHT + 1) and L.f32(self.read(L.FIGHTERS[0] + L.F_LIFE, 4)) > 1.0:
            self._write([(L.FIGHTERS[0] + L.F_LIFE, L.ONE)])
        return 0, 0

    def to_continue(self, seconds: float) -> bool:
        t0 = time.time()
        while time.time() - t0 < seconds:
            self.pads(*self.lose())
            self.sample('run')
            if self.music.frames and self.music.frames[-1]['scene'] == L.SCENE_BATTLE and self.music.frames[-1]['phase'] == CONTINUE:
                return True
        return False

    def start_at(self, timers: tuple[int, ...], seconds: float) -> bool:
        """A start in the frame after each phase frame of `timers`, until the select's request; True once it runs."""
        left = list(timers)
        t0 = time.time()
        while time.time() - t0 < seconds:
            self.sample('continue')
            row = self.music.frames[-1]
            if row['scene'] == L.SCENE_SELECT:
                return True
            if left and row['next'] < 0 and row['phase'] == CONTINUE and row['timer'] >= left[0]:
                left.pop(0)
                self.one_frame(L.PAD_START)
            else:
                self._write([(CHARACTER_CHANGE, 1)])
                self.pads(0, 0)
        return False

    def run(self, seconds: float, attract: float = 0.0) -> list[dict[str, Any]]:   # noqa: ARG002 (the base's signature)
        self.ENTRY, self.MODE, self.NAME = L.MENU_STANDARD, L.MODE_STANDARD, 'Standard'
        self.start()
        for timers in CONTINUE_PRESSES:
            log.info('continue %s', self.to_continue(seconds))
            log.info('starts at %s: select %s', timers, self.start_at(timers, 30.0))
            self.hold(0, 2.0, 'select')
            log.info('battle %s', self.until_scene(L.SCENE_BATTLE, L.PAD_A, 90, 'select', 1.2))
        pressed = dict(self.presses)
        for row in self.music.frames:
            if row['frame'] in pressed:
                row['press'] = pressed[row['frame']]
        return self.music.frames


def music_summary(frames: list[dict[str, Any]]) -> list[str]:
    """A line for each change of the scene, the track, the stream's status or the memory file's state."""
    out, last = [], None
    for f in frames:
        key = (f['scene'], f['next'], f['track'], f['status'], tuple(f['memory'][1:]))
        if key != last:
            out.append('%6d %-9s scene %d (%d) phase %d track 0x%x status %s memory 0x%x %d level %.3f -> %.3f %+.4f' % (
                f['frame'], f['part'], f['scene'], f['next'], f['phase'], f['track'], f['status'], f['memory'][1] & 0xffffffff,
                f['memory'][2], f['level'][0], f['level'][1], f['level'][3]))
            last = key
    return out


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--attract', type=float, default=60.0, help='seconds of the attract before the join')
    c.add_argument('--seconds', type=float, default=60.0, help='seconds from the battle load on')
    c.add_argument('--out', required=True)
    v = sub.add_parser('voices')
    v.add_argument('--seconds', type=float, default=180.0)
    v.add_argument('--play', action='store_true', help='join and play a Standard run instead of the attract')
    v.add_argument('--out', required=True)
    s = sub.add_parser('music')
    s.add_argument('--attract', type=float, default=100.0, help='seconds of the attract before the join')
    s.add_argument('--seconds', type=float, default=240.0, help='the longest wait for a scene')
    s.add_argument('--continues', action='store_true', help='a Standard run lost again and again: starts on CONTINUE? into the select')
    s.add_argument('--out', required=True)
    m = sub.add_parser('summary')
    m.add_argument('capture')
    a = ap.parse_args(argv)
    logging.basicConfig(level=logging.INFO, format='%(message)s')
    if a.cmd == 'summary':
        with open(a.capture) as fh:
            frames = json.load(fh)
        log.info('\n'.join(music_summary(frames) if frames and 'memory' in frames[0] else summary(frames)))
        return 0
    p = L.connect()
    if a.cmd == 'voices':
        try:
            data = voices(p, a.seconds, a.play)
        finally:
            p.close()
        with open(a.out, 'w') as fh:
            json.dump(data, fh)
        log.info('%d frames, %d entries -> %s', len(data['frames']), len(data['entries']), a.out)
        return 0
    d = Driver(p) if a.cmd != 'music' else ContinueDriver(p) if a.continues else MusicDriver(p)
    try:
        frames = d.run(a.seconds, a.attract)
    except (OSError, KeyError, struct.error, SystemExit):
        if a.cmd != 'music':
            raise
        log.exception('the capture stopped; the frames so far are kept')
        frames = d.music.frames
    finally:
        p.close()
    with open(a.out, 'w') as fh:
        json.dump(frames, fh)
    log.info('%s -> %s', '%d frames' % len(frames) if a.cmd == 'music' else summary(frames)[0], a.out)
    return 0


if __name__ == '__main__':
    sys.exit(main())
