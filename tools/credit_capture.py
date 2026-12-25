#!/usr/bin/env python3
"""Ground-truth capture of the credit overlay sc3_hud_credit_prompts (B03 0x19d990, docs/03-engine-and-game-flow.md 2.4 "The credit
overlay") from a running PCSX2x6 (B03) via PINE, for remake/tests/test_credit_prompts.gd (SC3_CREDIT_CAPTURE).

`capture` watches the attract (the title, a demonstration bout, the ranking) without a pad, then plays a Standard run on free play
(tools/results_capture.py's driver: Start, the mode select's cursor on STANDARD, A until the battle; with `--lose-first` the first
battle is lost on purpose, its continue taken with Start; in each other fight the computer's life is set to 1.0 and the human's
pad hammers A + forward; idle pads elsewhere, through the ending and the staff roll).  Every poll reads the vsync count 0x398f88
(the vblank handler's, FUN_0012cfd0), the scene, the battle globals 0x419700 (the pause +0, the match code +0xe, the human side
+0x16, the battle kind +0x1c, the mode +0x1e, the phase +0x28 and its frame +0x2c, the challenger's window +0x4c), the HUD flag
0x419818, the overlay's layout word 0x522af0 and both fighters' +0x22c6 (0: the side plays).  `reduce` keeps the last clean poll
of each frame.

While it polls it takes screenshots of the emulator's window (`screencapture -l`, the window found by its owner name) once per
wanted state (`SHOTS`: the title, a demonstration bout's two turns, the ranking, the fight's three steps of the second side's
line, PLEASE WAIT, the continue, the ending's CANNOT JOIN), each when the blink is well inside its shown (or hidden) part; a shot
keeps the vsync counts read before and after it, and `reduce` keeps only the shots whose two counts lie in the same blink part
and step.  The picture lags behind a new scene (its load stalls the main loop while the vsync count runs on, and the window
keeps the last frame drawn), so a menu scene's shot waits `SETTLE` vsyncs after the scene word changed and a battle's only
comes from its fight phase; `demo_intro` is a demonstration bout's intro (phase 1, the attract director's black bands at the top
and the bottom, `INTRO_AGE` vsyncs in).  `--attract-only` stops after the attract's shots.  `--state SLOT` takes the pictures
from save states instead (the emulator's own, written over that slot; no window needed, so a locked screen is fine) and adds the
full-screen pictures of `PICTURES`: the logos and scene 0x10's, `game_over` after a lost run (`--game-over`: the first battle lost
and CONTINUE? run out) and `cleared` after a run's results.

    python3 -I tools/credit_capture.py capture --out work/captures/credit_standard1.json --shots work/captures/credit_shots
    python3 -I tools/credit_capture.py capture --game-over --state 10 --out work/captures/game_over1.json --shots work/captures/game_over
    python3 -I tools/credit_capture.py summary work/captures/credit_standard1.json
    python3 -I tools/credit_capture.py ladder --out work/captures/ladder_standard1.json STATE.p2s ...
        (the Standard run's words of save states taken in it, for remake/tests/test_standard_run.gd SC3_LADDER_CAPTURE)
"""
from __future__ import annotations

import argparse
import json
import logging
import os
import struct
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import legend_capture as L  # noqa: E402
import results_capture as R  # noqa: E402
from state_capture import keep_state, members  # noqa: E402

log = logging.getLogger('credit_capture')

HUD = 0x419818
LAYOUT = 0x522af0
GATE = 0x421a90                          # 0: FUN_0019e5e8 draws no overlay and only keeps the starts pressed meanwhile (FUN_0019e550 / 60)
LATCHES = 0x522af8                       # the two starts it keeps until the gate is on again (+0 P1, +4 P2)
LOAD_PHASE = 0x429ff4                    # the battle load's phase (FUN_001ead18)
F_SIDE = 0x22c6
SCENE_TITLE, SCENE_RANKING, SCENE_RESULTS, SCENE_OVER = 6, 0xa, 0x36, 0x10
PICTURES = {0x1d: 'logo_adx', 0xd: 'logo_namco', 0x24: 'logo_psoul', SCENE_OVER: 'game_over'}
AFTER_RESULTS = 120.0                    # the seconds a run with --state follows after the results, up to the cleared run's scene 0x10
# The Standard run's words (docs/04-content-tables.md 2.2.3): the course, the final opponent, the Legend boss flag, the battle, its
# opponents' and costumes' caches, the operator's FIGHT COUNT <STANDARD>, and the human's block (its pointer; the id and the costume of
# the pick, the clock struct, the score).
COURSE, FINAL, BOSS, BATTLE = 0x41a1ee, 0x41a1ef, 0x41a1f0, 0x41a0dc
OPPONENTS, COSTUMES, RUN_BATTLES, FIGHT_COUNT = 0x540980, 0x540989, 9, 0x55b758
HUMAN = 0x4197d0
F_PICK, F_CLOCK, CLOCK_WORDS, F_SCORE = 0x2368, 0x517c, 7, 0x4e84
PICTURE_AGE = 100                        # vsyncs into such a scene before its picture (its fade in is 60 frames at most)
PHASE_INTRO, PHASE_FIGHT, PHASE_CONTINUE, PHASE_ENDING = 1, 2, 8, 0x19
BLINK_MASK, BLINK_ON, STEP_SHIFT = 0x3f, 0x30, 6
SHOWN = (4, 0x24)                        # a shot in the shown part: count & 0x3f in this range at its start
HIDDEN = (0x30, 0x33)
SETTLE = 240                             # vsyncs after a scene change before its menu shot (the loads seen: up to ~3 s)
INTRO_AGE = 60                           # vsyncs into a demonstration bout's intro (phase 1, 156 frames) before its shot
MENU_HOLD = 5.0                          # the seconds the run holds the mode select and the select (their timers: 20 / 40 s)
WINDOW_OWNER = 'PCSX2'
WINID_JS = '''ObjC.import('CoreGraphics');
function run(argv) {
  var list = ObjC.castRefToObject($.CGWindowListCopyWindowInfo($.kCGWindowListOptionOnScreenOnly, 0));
  var best = 0, area = 0;
  for (var i = 0; i < list.count; i++) {
    var w = list.objectAtIndex(i);
    var o = ObjC.unwrap(w.objectForKey('kCGWindowOwnerName')) || '';
    if (o.indexOf(argv[0]) < 0 || ObjC.unwrap(w.objectForKey('kCGWindowLayer')) != 0) continue;
    var b = ObjC.deepUnwrap(w.objectForKey('kCGWindowBounds'));
    if (b.Width * b.Height > area) { area = b.Width * b.Height; best = ObjC.unwrap(w.objectForKey('kCGWindowNumber')); }
  }
  return String(best);
}'''


def decode(g: bytes, hud: bytes, layout: bytes, sides: list) -> dict:
    """The overlay's inputs and its layout word from the raw reads."""
    return {'pause': L.s32(g, 0), 'result': struct.unpack_from('<b', g, 0xe)[0], 'human': struct.unpack_from('<b', g, 0x16)[0],
            'kind': L.s32(g, 0x1c) & 0xffff, 'mode': struct.unpack_from('<H', g, 0x1e)[0], 'battle': struct.unpack_from('<h', g, 0x20)[0],
            'phase': L.s32(g, 0x28), 'phase_frame': L.s32(g, 0x2c), 'window': L.s32(g, 0x4c),
            'hud': struct.unpack_from('<h', hud, 0)[0], 'layout': L.s32(layout), 'sides': sides}


def blink_part(count: int) -> tuple:
    """(shown, step, turn) of the vsync count: shown while count & 0x3f < 0x30, the step (count >> 6) & 3."""
    return ((count & BLINK_MASK) < BLINK_ON, (count >> STEP_SHIFT) & 3, (count >> STEP_SHIFT) & 1)


def wanted(s: dict, age: int = SETTLE) -> list:
    """The shot names this poll's state may take: (name, shown) pairs.  `age`: the vsyncs for which the scene, the battle kind
    and the phase have kept their values (the menu scenes' shots wait `SETTLE`, the intro's `INTRO_AGE`, the fight's none)."""
    sc, w, c = s['scene'], s, s['frame']
    _, step, turn = blink_part(c)
    out = []
    if sc in (SCENE_TITLE, SCENE_RANKING, L.SCENE_MODES, L.SCENE_SELECT) and age < SETTLE:
        return out
    if sc == SCENE_TITLE:
        out += [('title', True), ('title_off', False)]
    elif sc == SCENE_RANKING:
        out.append(('ranking', True))
    elif sc == L.SCENE_MODES:
        out.append(('mode_select', True))
    elif sc == L.SCENE_SELECT:
        out.append(('select', True))
    elif sc == L.SCENE_BATTLE:
        if w['kind'] != 0:
            if w['phase'] == PHASE_FIGHT:
                out.append(('demo_%d' % turn, True))
            elif w['phase'] == PHASE_INTRO and age >= INTRO_AGE:
                out.append(('demo_intro', True))
        elif w['phase'] == PHASE_FIGHT:
            out.append(('fight_step%d' % step, True))
        elif w['phase'] in (3, 4, 5) and (5 <= w['result'] <= 9 or w['result'] >= 0xb):
            out.append(('wait', True))
        elif w['phase'] == PHASE_CONTINUE:
            out.append(('continue', True))
        elif w['phase'] == PHASE_ENDING:
            out.append(('ending_step%d' % step, True))
    return out


def reduce(samples: list, shots: list) -> dict:
    """One record a frame (the last clean poll) and the shots whose two vsync counts lie in the same blink part and step."""
    frames: dict[int, dict] = {}
    for s in samples:
        if s['clean']:
            frames[s['frame']] = {k: v for k, v in s.items() if k != 'clean'}
    still = set(PICTURES.values()) | {'cleared'}
    good = [sh for sh in shots if sh['name'] in still or blink_part(sh['before']) == blink_part(sh['after'])]
    return {'frames': [frames[k] for k in sorted(frames)], 'shots': good}


def summary(cap: dict) -> list:
    out = []
    last = None
    for f in cap['frames']:
        key = (f['scene'], f['layout'], f['kind'], f['phase'], tuple(f['sides']))
        if key != last:
            out.append('%7d scene 0x%02x layout %d kind %d mode 0x%x phase 0x%x result %d sides %s' % (
                f['frame'], f['scene'], f['layout'], f['kind'], f['mode'], f['phase'], f['result'], f['sides']))
            last = key
    for sh in cap['shots']:
        out.append('shot %s: %s, vsync %d .. %d' % (sh['name'], sh['file'], sh['before'], sh['after']))
    return out


class Driver(R.Driver):
    def __init__(self, pine, shots_dir: str | None, state_slot: int = 0):
        super().__init__(pine)
        self.samples: list = []
        self.shots: list = []
        self.taken: set = set()
        self.shots_dir = shots_dir
        self.window = 0
        self.state_slot = state_slot
        self.full = bytes(4)                                   # the most life the human had (_keep_life)
        self.cleared = False                                   # the results have been seen: scene 0x10 comes after a cleared run
        self.state_at = (None, 0)                              # ((scene, kind, phase), the vsync count first seen at)

    def sample(self, part, with_run=False):                   # noqa: ARG002 (the base driver's signature)
        from swing_capture import Batch
        b = Batch()
        b.add('fr', L.FRAMES, 4)
        b.add('scene', L.SCENE, 4)
        b.add('g', L.G, L.G_SIZE)
        b.add('hud', HUD, 2)
        b.add('layout', LAYOUT, 4)
        b.add('gate', GATE, 4)
        b.add('latches', LATCHES, 8)
        b.add('load', LOAD_PHASE, 4)
        for k, f in enumerate(L.FIGHTERS):
            b.add('side%d' % k, f + F_SIDE, 1)
        b.add('fr2', L.FRAMES, 4)
        r = b.run(self.p)
        s = {'frame': L.u32(r['fr']), 'clean': L.u32(r['fr']) == L.u32(r['fr2']), 'part': part, 'scene': L.s32(r['scene'])}
        s.update(decode(r['g'], r['hud'], r['layout'], [r['side0'][0], r['side1'][0]]))
        s.update(gate=L.s32(r['gate']), latches=[L.s32(r['latches']), L.s32(r['latches'], 4)], load=L.s32(r['load']))
        self.samples.append(s)
        if s['clean'] and self.shots_dir:
            self._maybe_shoot(s)
        return s

    def _maybe_shoot(self, s):
        key = (s['scene'], s['kind'], s['phase'])
        if key != self.state_at[0]:
            self.state_at = (key, s['frame'])
        age = s['frame'] - self.state_at[1]
        self.cleared = self.cleared or s['scene'] == SCENE_RESULTS
        if self.state_slot and s['scene'] in PICTURES and age >= PICTURE_AGE:
            name = 'cleared' if s['scene'] == SCENE_OVER and self.cleared else PICTURES[s['scene']]
            if name not in self.taken:
                self._shoot(name, s, False)
            return
        c = s['frame'] & BLINK_MASK
        for name, shown in wanted(s, age):
            if name in self.taken:
                continue
            lo, hi = SHOWN if shown else HIDDEN
            if lo <= c < hi:
                self._shoot(name, s)
                return

    def _shoot(self, name, s, blinks=True):
        """The picture `name` of the poll `s`; `blinks`: only when the blink stood in one part meanwhile."""
        if not self.shots_dir:
            return
        if not self.window and not self.state_slot:
            self.window = int(subprocess.run(['osascript', '-l', 'JavaScript', '-e', WINID_JS, WINDOW_OWNER], capture_output=True,
                                             text=True, check=False).stdout.strip() or 0)
            if not self.window:
                log.warning('no %s window to shoot', WINDOW_OWNER)
                self.shots_dir = None
                return
        path = os.path.join(str(self.shots_dir), name + '.png')
        before = L.u32(self.read(L.FRAMES, 4))
        if self.state_slot:
            state = os.path.splitext(path)[0] + '.p2s'
            if not keep_state(self.p, self.state_slot, state):
                return
            with open(path, 'wb') as fh:
                fh.write(members(state)['Screenshot.png'])
        else:
            subprocess.run(['screencapture', '-x', '-o', '-l', str(self.window), path], check=False)
        after = L.u32(self.read(L.FRAMES, 4))
        if not blinks or blink_part(before) == blink_part(after):
            self.taken.add(name)
            self.shots.append({'name': name, 'file': path, 'before': before, 'after': after,
                               'state': {k: v for k, v in s.items() if k not in ('clean', 'part')}})
            log.info('shot %s (vsync %d .. %d)', name, before, after)

    def attract(self, seconds):
        """No pad: the title, the demonstration bout and the ranking."""
        t0 = time.time()
        want = {'title', 'title_off', 'demo_intro', 'demo_0', 'demo_1', 'ranking'}
        while time.time() - t0 < seconds and not (self.shots_dir and want <= self.taken):
            self.pad(0)
            self.free()
            self.sample('attract')

    def gated_start(self, seconds):
        """P1's Start in an attract bout while the gate is off, let go once the overlay has kept it: the join comes with the gate."""
        t0 = time.time()
        pressed = False
        while time.time() - t0 < seconds:
            s = self.sample('gate')
            if s['scene'] == L.SCENE_MODES:
                return True
            if s['latches'][0]:
                pressed = True
            at = s['scene'] == L.SCENE_BATTLE and s['kind'] == 1 and s['gate'] == 0
            self.pad(L.PAD_START if at and not pressed else 0)
            self.free()
        return False

    def _keep_life(self, fighter):
        """Puts a fighter's life back to the most it had."""
        life = self.read(fighter + L.F_LIFE, 4)
        if L.f32(life) >= L.f32(self.full):
            self.full = life
        else:
            self._write([(fighter + L.F_LIFE, L.u32(self.full))])

    def run_with_continue(self, seconds, lose_first=False, game_over=False):
        """A Standard run up to its results (`lose_first`: the human loses the first bout and continues; `game_over`: loses it and
        lets CONTINUE? run out, the run's end scene 0x10); the capture."""
        log.info('mode select %s', self.until_scene(L.SCENE_MODES, L.PAD_START, 300, 'join'))
        self.hold(0, MENU_HOLD, 'mode')
        if not self.to_standard():
            raise SystemExit('the mode select\'s cursor did not reach STANDARD')
        self.hold(0, 0.6, 'mode')
        log.info('select %s', self.until_scene(L.SCENE_SELECT, L.PAD_A, 30, 'mode'))
        self.hold(0, MENU_HOLD, 'select')
        log.info('battle %s', self.until_scene(L.SCENE_BATTLE, L.PAD_A, 90, 'select', 1.2))
        t0 = time.time()
        polls = 0
        last_battle = None
        left = None
        lost = not (lose_first or game_over)
        over = None
        cont = None
        while time.time() - t0 < seconds:
            s = self.sample('run')
            polls += 1
            if s['battle'] != last_battle:
                log.info('battle %d (scene 0x%x)', s['battle'], s['scene'])
                last_battle = s['battle']
            if game_over and s['scene'] == SCENE_OVER:
                over = over or time.time()
                if time.time() - over > 5.0:
                    break
            if s['scene'] == L.SCENE_BATTLE and s['kind'] == 0 and s['phase'] == PHASE_CONTINUE and not lost and not game_over:
                cont = cont or time.time()
                if time.time() - cont > 3.0:                     # the continue's shot first, then Start continues
                    self.pad(L.PAD_START if polls % 6 < 3 else 0)
                    self.free()
                    continue
            elif cont is not None and not lost and s['phase'] != PHASE_CONTINUE:
                lost = True
            if s['scene'] == L.SCENE_BATTLE and s['kind'] == 0 and s['phase'] in (2, 3) and s['window'] == 0:
                human = 1 if s['human'] == 1 else 0              # whose life drops to 1.0: the computer's, or the human's first
                fighter = L.FIGHTERS[1 - human if lost else human]
                if L.f32(self.read(fighter + L.F_LIFE, 4)) > 1.0:
                    self._write([(fighter + L.F_LIFE, L.ONE)])
                if lost:                                         # the human does not lose a bout of the run on the way
                    self._keep_life(L.FIGHTERS[human])
                self.pad((L.PAD_A | L.PAD_RIGHT if polls % 6 < 3 else 0) if lost else 0)
            else:
                self.pad(0)
            self.free()
            if s['scene'] == SCENE_RESULTS and left is None:
                log.info('results')
                left = time.time()
            elif left is not None and s['scene'] != SCENE_RESULTS:
                over = over or time.time()                       # scene 0x10 follows, at once or after the name entry
                if 'cleared' in self.taken or time.time() - over > (AFTER_RESULTS if self.state_slot else 5.0):
                    break
        return reduce(self.samples, self.shots)


def ladder(ee):
    """The Standard run in a save state's EE memory: its course, opponents, costumes, the human's pick, clock and score."""
    human = struct.unpack_from('<I', ee, HUMAN)[0]
    pick = struct.unpack_from('<2h', ee, human + F_PICK)
    return {'course': ee[COURSE], 'final': ee[FINAL], 'boss': ee[BOSS], 'battle': struct.unpack_from('<i', ee, BATTLE)[0],
            'opponents': list(ee[OPPONENTS:OPPONENTS + RUN_BATTLES]), 'costumes': list(ee[COSTUMES:COSTUMES + RUN_BATTLES]),
            'fight_count': ee[FIGHT_COUNT], 'human': pick[0], 'human_k': pick[1],
            'clock': list(struct.unpack_from('<%di' % CLOCK_WORDS, ee, human + F_CLOCK)),
            'score': struct.unpack_from('<f', ee, human + F_SCORE)[0]}


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--attract', type=float, default=240.0, help='the seconds of attract polls before the Start')
    c.add_argument('--seconds', type=float, default=2400.0, help='the polling time from the first battle on')
    c.add_argument('--lose-first', action='store_true', help='lose the first battle and continue')
    c.add_argument('--game-over', action='store_true', help='lose the first battle and let CONTINUE? run out')
    c.add_argument('--shots', default='', help='the folder for the screenshots (none without it)')
    c.add_argument('--state', type=int, default=0, metavar='SLOT', help='take the pictures from save states in this slot')
    c.add_argument('--gate-start', action='store_true', help='join by a Start pressed while the overlay\'s gate is off')
    c.add_argument('--attract-only', action='store_true', help='stop after the attract (no Start, no run)')
    c.add_argument('--out', required=True)
    w = sub.add_parser('ladder')
    w.add_argument('states', nargs='+')
    w.add_argument('--out', required=True)
    m = sub.add_parser('summary')
    m.add_argument('capture')
    a = ap.parse_args(argv)
    logging.basicConfig(level=logging.INFO, format='%(message)s')
    if a.cmd == 'summary':
        with open(a.capture) as fh:
            for line in summary(json.load(fh)):
                print(line)
        return 0
    if a.cmd == 'ladder':
        with open(a.out, 'w') as fh:
            json.dump([ladder(members(path)['eeMemory.bin']) for path in a.states], fh)
        return 0
    if a.shots:
        os.makedirs(a.shots, exist_ok=True)
    p = L.connect()
    d = Driver(p, a.shots or None, a.state)
    try:
        d.attract(a.attract)
        if a.gate_start:
            log.info('mode select by a kept start: %s', d.gated_start(300))
        cap = reduce(d.samples, d.shots) if a.attract_only else d.run_with_continue(a.seconds, a.lose_first, a.game_over)
    except (OSError, KeyError, struct.error):
        log.exception('the capture stopped; the frames so far are kept')
        cap = reduce(d.samples, d.shots)
    finally:
        p.close()
    with open(a.out, 'w') as fh:
        json.dump(cap, fh)
    log.info('%d frames, %d shots -> %s', len(cap['frames']), len(cap['shots']), a.out)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
