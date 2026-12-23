#!/usr/bin/env python3
"""Tests for intro_capture.py on a synthetic EE memory.

    python3 -I tools/test_intro_capture.py

SC3_LOAD_TASKS=<`intro_capture.py capture --attract --force STAGE --tasks` json files, comma-separated>: what a battle load does to
the stage's tasks, the lights and the wind root (docs/formats/stage-geometry.md 3.1 "The stage's clocks in a battle load"),
`load_tasks0344.json`, `load_tasks0324.json`, `load_tasks0074.json` and `load_tasks0236.json` (its two point lights).
"""
import json
import os
import struct
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import intro_capture as I  # noqa: E402
from test_swing_capture import FakePine  # noqa: E402

ROOT = 0xe00000                        # (FakePine holds 16 MB)
SUBS = (0xe10000, 0, 0xe20000)       # sub-cameras 0 and 2 stand, 1 is empty


def battle(p, frame, phase, time_, profile=2):
    p.put(I.FRAMES, struct.pack('<I', frame))
    g = bytearray(0x30)
    struct.pack_into('<h', g, 2, profile)
    struct.pack_into('<h', g, 0x1e, 1)
    struct.pack_into('<i', g, 0x28, phase)
    struct.pack_into('<i', g, 0x2c, time_)
    p.put(I.G, bytes(g))


def views(p):
    p.put(I.DIRECTOR, struct.pack('<i', 4))
    p.put(I.VIEWS + I.VIEWS_ROOT, struct.pack('<I', ROOT))
    p.put(ROOT + I.SUBCAM_TABLE, struct.pack('<8I', *SUBS, 0, 0, 0, 0, 0))
    for k, s in enumerate(SUBS):
        if s:
            p.put(s, struct.pack('<I', 0x3a0000 + k))
            p.put(s + I.WEIGHT, struct.pack('<f', 0.25 * (k + 1)))


def node(p, pool, i, nxt, parent, flags, state, vtable):
    a = pool + I.POOL_STEP * i
    p.put(a, struct.pack('<IIIHBB', nxt, 0, parent, flags, state, 0))
    p.put(a + I.TASK_VTABLE, struct.pack('<I', vtable))
    return a


class SceneTests(unittest.TestCase):
    """The words of `--tasks`."""

    def test_the_tasks_under_the_stage_model_in_the_schedulers_order(self):
        p, mgr, pool = FakePine(), 0x786c00, 0x786da0
        at = [pool + I.POOL_STEP * i for i in range(6)]
        p.put(I.TASK_MANAGER, struct.pack('<I', mgr))
        p.put(I.STAGE_MODEL, struct.pack('<I', at[4]))
        p.put(mgr + I.M_HEAD, struct.pack('<4I', at[0], 0, 0, pool))
        node(p, pool, 0, at[4], 0, 0x300, 3, 1)                 # not under the stage
        node(p, pool, 4, at[2], at[0], 0xe, 3, 2)               # STG_MDL
        node(p, pool, 2, at[5], at[4], 0x300, 3, 3)             # its child
        node(p, pool, 5, at[1], at[2], 0x305, 1, 4)             # and grandchild
        node(p, pool, 1, 0, at[0], 0x300, 3, 5)
        self.assertEqual(I.stage_tasks(p), [[at[4], at[0], 0xe, 3, 2], [at[2], at[4], 0x300, 3, 3], [at[5], at[2], 0x305, 1, 4]])
        p.put(I.STAGE_MODEL, struct.pack('<I', 0))
        self.assertEqual(I.stage_tasks(p), [])

    def test_the_lights_of_the_first_channels(self):
        p, lists, n0, n1, light = FakePine(), 0x449000, 0x450000, 0x450100, 0x451000
        p.put(I.LIGHT_LISTS, struct.pack('<I', lists))
        p.put(lists, struct.pack('<3I', 0, n0, n1))
        p.put(n0 + I.NODE_NEXT, struct.pack('<I', n1))
        for n, at in ((n0, light), (n1, light + 0x100)):
            p.put(n + I.NODE_LIGHT, struct.pack('<I', at))
        p.put(light + I.L_KIND, bytes([7]))
        p.put(light + I.L_OWNER, bytes([1]))
        p.put(light + I.L_FADER, struct.pack('<I', 0x7a9d00))
        p.put(light + 0x100 + I.L_KIND, bytes([5]))
        first, second = [light, 7, 1, 0x7a9d00], [light + 0x100, 5, 0, 0]
        self.assertEqual(I.channel_lights(p), [[], [first, second], [second]])

    def test_the_registered_movers(self):
        p, rec, target = FakePine(), 0x900000, 0x901000
        self.assertEqual(I.stage_movers(p), [])
        p.put(I.STAGE['B03']['movers_n'], struct.pack('<I', 1))
        p.put(I.STAGE['B03']['movers'], struct.pack('<IIIHHf', rec, 0, 0, 3, 0, 0.25))
        p.put(rec + 0xc, struct.pack('<I', target))
        p.put(target + 0x30, struct.pack('<3f', 1.0, 0.5, -2.0))
        self.assertEqual(I.stage_movers(p), [[0.25, 3, 1.0, 0.5, -2.0]])

    def test_a_tick_ends_before_the_next_one_begins(self):
        """Regression: the frame state below 0 was the end by itself; the next tick begins under it."""
        for states, end in (([(0, 8, 7), (0, 8, 8)], 8),                 # the idle wait stored the count
                            ([(-2, 8, 7), (0, 8, 7), (-2, 8, 7)], 8),    # the tick 8 begun before the VSync, run, over with no idle wait
                            ([(-2, 9, 8), (0, 9, 8), (0, 9, 9)], 9)):
            p = TickPine(states)
            self.assertEqual(struct.unpack('<I', I.tick_end(p))[0], end)
            self.assertEqual(p.states, [])

    def test_the_wind_root_is_whole_until_the_next_tick_begins(self):
        for states, calm in (([(0, 8, 8)], True), ([(0, 8, 8), (-2, 9, 8)], False)):
            p = TickPine(states)
            battle(p, 100, 0, -1)
            s = I.scene_sample(p)
            self.assertEqual((s['wind_whole'], s['whole']), (calm, True), 'the rest stands until the VSync')

    def test_the_wind_root_and_its_emitters(self):
        p, root, e = FakePine(), 0x79cec0, 0x7ac000
        self.assertIsNone(I.wind_root(p))
        p.put(I.WIND['B03']['root'], struct.pack('<I', root))
        p.put(root + I.R_LIST, struct.pack('<If', e, 0.5))
        p.put(e + I.E_VTABLE, struct.pack('<II', 0x4b2b28, 0))
        self.assertEqual(I.wind_root(p), [0.5, [[e, 0x4b2b28]]])


class TickPine(FakePine):
    """The frame state's s8, the VSync counter and the idle wait's copy of it, the next triple at every read of the state."""

    def __init__(self, states):
        super().__init__()
        self.states = list(states)
        self.step()

    def step(self):
        state, vsync, idle = self.states.pop(0)
        for a, v in zip(I.TICK_WORDS, (struct.pack('<bbh', 0, state, 0), struct.pack('<I', vsync), struct.pack('<I', idle))):
            self.put(a + I.SH, v)

    def call(self, payload):
        out = super().call(payload)
        if self.states and struct.unpack_from('<I', payload, 1)[0] == (I.TICK_WORDS[0] + I.SH) & ~7:
            self.step()
        return out


STAGE_IN = 2                             # the load task's word from the frame that makes the stage's model and tasks
FADER = 0x4b1500                         # LigtCtrl (docs/formats/root-a4.md 4.1)
STAGE_WINDS = {0x4b2b28, 0x4b2af0}       # WindPara, the Ring
VS_KINDS = [5, 4, 2, 7, 7, 7, 7, 2, 1]   # the fighters' channels under the VS table: A-SPEC, .., the spots, AMBIENT
VS_SCALE = 0.2
SUN_COPY = 0x4b1e60                      # MeteoSun's AMBIENT copies (FUN_0016a978), their light objects at COPY_LIGHT
COPY_LIGHT = 0x70
LAMP, LAMP_LIGHT = 0x4b1c50, 0x90        # 0236's point lights (FUN_001652a8), their light objects at LAMP_LIGHT
LAMP_COPY = 0x4b1c20                     # huLight's dark copies (FUN_00165780), at COPY_LIGHT
POINT = 8
AMBIENT = 5
HIDDEN = 0x800                           # a task's flag: not drawn, the copies' update returns at once
DRAWN_ONCE = {0x4bbcf8, 0x4bbd28, 0x4bbb18}   # the rain with its splashes and the snow: their init writes the flags without 0x800


@unittest.skipUnless(os.environ.get('SC3_LOAD_TASKS'), 'SC3_LOAD_TASKS not set')
class LoadTasksTests(unittest.TestCase):
    """The battle load on the captures of `--tasks`."""

    def loads(self):
        for path in os.environ['SC3_LOAD_TASKS'].split(','):
            with open(path) as f:
                records = json.load(f)
            self.records = records
            frames = [x for x in records if x['profile'] == 2]
            self.after = next(x for x in records if x['wind_whole'] and x['profile'] == 1 and x['frame'] > frames[-1]['frame'])
            made = next(i for i, x in enumerate(frames) if x['load'][1] == STAGE_IN)
            posed = next(i for i, x in enumerate(frames) if x['wind'] and abs(x['wind'][0] - VS_SCALE) < 1e-6)
            self.assertLess(posed, made)
            yield os.path.basename(path), frames, posed, made

    def test_the_stages_tasks_and_their_faders_come_in_one_frame(self):
        for name, frames, posed, made in self.loads():
            with self.subTest(name):
                self.assertTrue(all(not x['tasks'] for x in frames[posed:made]), 'no stage model before')
                self.assertTrue(frames[made]['tasks'])
                first = next(x for x in frames[made:] if x['whole'])
                tasks = first['tasks']
                owned = {l[3] for ch in first['lights'] for l in ch if l[2] == 1}
                self.assertEqual(owned, {t[0] for t in tasks if t[4] == FADER}, 'a fader for every light of type 1')
                self.assertTrue(owned)

    def test_every_task_that_draws_is_held_back_until_the_stage_shows(self):
        for name, frames, _, made in self.loads():
            with self.subTest(name):
                for x in (x for x in frames[made:] if x['whole']):
                    self.assertEqual([hex(t[2]) for t in x['tasks'][1:] if t[2] & 0x1f and not t[2] & 0x200], [])
                    if x['load'][1] == STAGE_IN and x is not frames[made]:
                        self.assertEqual([hex(t[4]) for t in x['tasks'] if not t[2] & HIDDEN], [], 'hidden')
                late = {t[4] for t in frames[made]['tasks'] if t[3] == 3 and not t[2] & HIDDEN}
                self.assertLessEqual(late, DRAWN_ONCE)

    def test_the_fighters_lights_are_the_vs_tables_and_then_the_stages(self):
        for name, frames, posed, made in self.loads():
            with self.subTest(name):
                for x in frames[posed:made]:
                    self.assertEqual([[l[1] for l in ch] for ch in x['lights'][1:]], [VS_KINDS] * 2)
                    self.assertFalse([l for ch in x['lights'][1:] for l in ch if l[2] == 1], 'no light of type 1')
                shown = [x for x in frames[made:] if x['whole']]
                stage = [[l[0:2] for l in ch] for ch in shown[0]['lights']]
                self.assertNotEqual([k for _, k in stage[1]], VS_KINDS)
                for x in shown:
                    copies = {t[0] + COPY_LIGHT for t in x['tasks'] if t[4] == SUN_COPY and not t[2] & HIDDEN}
                    self.assertTrue(x['load'][1] != STAGE_IN or not copies, 'the copies wait for the stage to show')
                    on = [[l[0:2] for l in ch if l[0] in copies] for ch in x['lights']]
                    self.assertEqual([len(ch) for ch in on], [len(copies) // 2] * 3, 'one on the stage\'s, one on both fighters\'')
                    self.assertTrue(all(k == AMBIENT for ch in on for _, k in ch))
                    self.assertEqual([[l[0:2] for l in ch if l[0] not in copies] for ch in x['lights']], stage)

    def test_the_point_lights_of_0236_wait_for_the_stage_to_show(self):
        for name, frames, _, made in self.loads():
            with self.subTest(name):
                has = any(t[4] == LAMP for t in frames[made]['tasks'])
                self.assertEqual(has, '0236' in name)
                counts = {}
                for x in (x for x in self.records if has and x['whole'] and x['frame'] >= frames[made]['frame'] and x['tasks']):
                    hidden = {bool(t[2] & HIDDEN) for t in x['tasks'] if t[4] == LAMP}
                    self.assertEqual(len(hidden), 1)
                    own = {t[0] + LAMP_LIGHT for t in x['tasks'] if t[4] == LAMP} | {t[0] + COPY_LIGHT for t in x['tasks'] if t[4] == LAMP_COPY}
                    on = [[l[1] for l in ch if l[0] in own] for ch in x['lights']]
                    self.assertEqual(on, [[], [], []] if hidden == {True} else [[POINT], [AMBIENT, POINT], [AMBIENT, POINT]])
                    counts[hidden.pop()] = True
                self.assertEqual(len(counts), 2 if has else 0, 'seen hidden and shown')

    def test_the_wind_root_takes_the_stages_emitters_a_step_after_the_stage(self):
        for name, frames, posed, made in self.loads():
            with self.subTest(name):
                self.assertTrue(frames[made]['wind_whole'] and frames[made]['frame'] + 1 == frames[made + 1]['frame'])
                before = frames[posed]['wind'][1]
                for x in frames[posed:]:
                    self.assertAlmostEqual(x['wind'][0], VS_SCALE, 6)
                for x in frames[posed:made + 1]:
                    self.assertTrue(not x['wind_whole'] or x['wind'][1] == before, 'the scene before\'s emitters stay')
                later = [x['wind'][1] for x in frames[made + 1:] if x['wind_whole']]
                self.assertTrue(later)
                self.assertEqual({e[1] for e in later[0]}, STAGE_WINDS)
                self.assertTrue(all(w == later[0] and w != before for w in later))
                self.assertEqual(self.after['wind'][0], 1.0)


class IntroCaptureTests(unittest.TestCase):
    def test_sample_reads_the_battle_and_the_weighted_sub_cameras(self):
        p = FakePine()
        battle(p, 100, 1, 7)
        views(p)
        r = I.sample(p, None)
        assert r is not None
        self.assertEqual((r['frame'], r['profile'], r['mode'], r['phase'], r['time'], r['director']), (100, 2, 1, 1, 7, 4))
        self.assertEqual(r['subs'], [[0, SUBS[0], 0x3a0000, 0.25], [2, SUBS[2], 0x3a0002, 0.75]])
        self.assertEqual(r['frame2'], 100)

    def test_sample_reads_the_battle_load(self):
        p = FakePine()
        battle(p, 100, 0, -1)
        p.put(I.G + 4, struct.pack('<i', 0x47))
        p.put(I.LOAD_TASK, struct.pack('<ii', 2, 1))
        p.put(I.STAGE_READY, struct.pack('<i', 5))
        r = I.sample(p, None)
        assert r is not None
        self.assertEqual(r['load'], [0x47, 2, 1, 5])

    def test_sample_skips_a_frame_already_read_and_a_missing_root(self):
        p = FakePine()
        battle(p, 100, 1, 7)
        self.assertIsNone(I.sample(p, 100))
        r = I.sample(p, 99)
        assert r is not None
        self.assertEqual(r['subs'], [])
        self.assertNotIn('frame2', r)

    def test_record_runs_from_the_load_to_the_fight_frames(self):
        p = FakePine()
        views(p)
        frames = iter([(1, 0, 0, 1), (2, 0, 0, 2), (3, 1, 5, 2), (4, 2, 3, 2), (5, 2, 4, 2)])
        orig = I.sample

        def step(pine, last):
            f, ph, t, prof = next(frames)
            battle(pine, f, ph, t, prof)
            return orig(pine, last)

        I.sample = step
        try:
            out = I.record(p, 3, 5.0)
        finally:
            I.sample = orig
        self.assertEqual([r['frame'] for r in out], [2, 3, 4, 5])       # from the load (profile 2) to time 4 > 3

    def test_runs_group_equal_frames(self):
        game = 0x4b3dc8 + I.SH
        fr = [{'frame': f, 'profile': 2, 'phase': ph, 'time': f, 'director': d, 'subs': [[3, 1, game, wt]]}
              for f, ph, d, wt in [(1, 6, 1, 1.0), (2, 6, 1, 1.0), (3, 1, 3, 0.5), (5, 1, 3, 0.5)]]
        fr[2]['frame2'] = 4
        rs, gaps, torn = I.runs(fr)
        self.assertEqual([(x['frame'], w, last) for x, w, last in rs], [(1, ((3, 'Game', 1.0),), 2), (3, ((3, 'Game', 0.5),), 5)])
        self.assertEqual((gaps, torn), ([2], 1))
        self.assertIn('frames 3 .. 5 (3)', I.summary(fr))


if __name__ == '__main__':
    unittest.main()
