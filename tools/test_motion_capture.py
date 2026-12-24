#!/usr/bin/env python3
"""Tests for motion_capture.py's AI capture (--ai) on a synthetic EE memory.

    python3 -I tools/test_motion_capture.py
"""
import os
import struct
import sys
import contextlib
import io
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import motion_capture as M  # noqa: E402
import pad_script as P  # noqa: E402
from swing_capture import BUILDS  # noqa: E402
from test_swing_capture import FakePine  # noqa: E402

SHIFT = M.DATA_SHIFT['B03']
P1, P2 = BUILDS['B03']['fighters']
CMD_ADDR = 0xc00000


def cmd_bytes(tag):
    """A 7-section command file (formats/root-a1-data-tables.md 3.1) whose sections hold `tag`."""
    body = bytes([tag]) * 0x40
    offs = [0x30 + 0x40 * i for i in range(8)]
    return struct.pack('<9I', 7, *offs) + bytes(0x30 - 0x24) + body * 7


PAIRS = 7


def events(entries):
    """An event table (formats/root-a1-data-tables.md 3.1): {key: [(action, weight), ...]}."""
    out = bytes(8) + struct.pack('<2H', len(entries), PAIRS) + bytes(4)
    for key, pairs in entries.items():
        out += struct.pack('<H', key) + bytes(v for p in pairs for v in p).ljust(M.EVENT_SIZE - 2, b'\0')
    return out + bytes(-len(out) % 16)


def cmd_events(table0, tactics):
    """A command file whose section 2 is `table0` and section 5 holds the tactics' tables 1 .. n (missing ones empty)."""
    subs = [events(tactics.get(t, {})) for t in range(1, max(tactics) + 1)]
    head = 4 + 4 * len(subs)
    at, offs = head + -head % 16, []
    for b in subs:
        offs.append(at)
        at += len(b)
    sect5 = struct.pack('<%dI' % (1 + len(subs)), len(subs), *offs).ljust(head + -head % 16, b'\0') + b''.join(subs)
    out, offsets = b'', []
    for b in (bytes(16), bytes(16), events(table0), bytes(16), bytes(16), sect5, bytes(16)):
        offsets.append(0x30 + len(out))
        out += b
    return struct.pack('<9I', 7, *offsets, 0x30 + len(out)).ljust(0x30, b'\0') + out


def a1_dir(tmp):
    """Slot 8 = file 1, slot 16 = file 2, slot 9 = a command-shaped file of its own off the id x 8 grid (a text slot)."""
    for slot, data in ((8, cmd_bytes(1)), (16, cmd_bytes(2)), (9, cmd_bytes(3))):
        with open(os.path.join(tmp, '%04d.bin' % slot), 'wb') as f:
            f.write(data)
    return M.a1_index(tmp)


def ai_fighter(p, f, side, typ, ready=1, cmd=CMD_ADDR, input_flag=1, resource=1):
    p.put(f + M.F_SIDE, struct.pack('<b', side))
    p.put(f + M.F_TYPE, struct.pack('<I', typ))
    p.put(f + M.F_RESOURCE, struct.pack('<h', resource))
    p.put(f + M.F_INPUT, bytes([input_flag]))
    p.put(f + M.F_CMD, struct.pack('<Ii', cmd, ready))


class TickingPine(FakePine):
    """Moves both fighter counters on whenever a read reaches `addr` (the next tick starting during that read)."""

    def __init__(self, addr):
        super().__init__()
        self.addr, self.ticks = addr, 0

    def call(self, payload):
        out = bytearray()
        for i in range(0, len(payload), 5):
            a = struct.unpack_from('<I', payload, i + 1)[0]
            out += super().call(payload[i:i + 5])
            if a == self.addr & ~7:                    # the words read after this one see the new counter
                self.ticks += 1
                for f in (P1, P2):
                    self.put(f + M.F_COUNTER, struct.pack('<I', self.ticks))
        return bytes(out)


class Ranges(unittest.TestCase):
    def test_ai_ranges_are_the_b03_addresses_of_07_1_6(self):
        """The A10 ranges shifted to B03 cover the indices 0x44bd00 / 0x44bd04, both brains, the histories 0x452740 + side x
        0xd0, the move memory 0x452930 .. 0x452c48 and the libc state 0x4b0590."""
        lo, hi = M.AI_GLOBAL[0]
        self.assertEqual((M.AI_INDEX + SHIFT, M.BRAIN + SHIFT, lo + SHIFT), (0x44bd00, 0x44bd28, 0x44bd00))
        self.assertLessEqual(M.BRAIN + 2 * M.BRAIN_SIZE, hi)
        lo, hi = M.AI_GLOBAL[1]
        self.assertEqual(lo + SHIFT, 0x452740)
        self.assertLessEqual(0x452930 + 2 * 0x180 + 0x18, hi + SHIFT)
        self.assertEqual(M.LIBC_RAND + SHIFT, 0x4b0590)
        self.assertIn(M.LIBC_RAND, M.LOOSE)

    def test_older_layouts_are_kept_and_the_ai_ranges_appended(self):
        self.assertEqual(M.fighter_ranges(), M.FIGHTER_RANGES)
        self.assertEqual(M.global_ranges(True), M.WORLD_GLOBAL)
        self.assertEqual(M.fighter_ranges(True, True), M.WORLD_FIGHTER + M.AI_FIGHTER)
        self.assertEqual(M.global_ranges(False, True), M.GLOBAL_RANGES + M.AI_GLOBAL)

    def test_the_shake_takes_the_views_objects_state(self):
        self.assertEqual(M.global_ranges(True, shake=True), M.WORLD_GLOBAL + M.SHAKE_GLOBAL)
        (lo, hi), = M.SHAKE_GLOBAL                                # the views object A10 0x445820 (B03 0x445220), up to the last written step +0xc8
        self.assertEqual((lo + M.DATA_SHIFT['B03'], hi - lo), (0x445220, 0xd0))

    def test_a_scenario_starts_with_its_own_stage_unless_one_is_forced(self):
        import stage_capture
        sc = {'name': 'x', 'stage': 11, 'layout': 2, 'tables': [[0], [0]]}
        for force, layout, want in ((None, 0, (11, 2)), (5, 1, (5, 1))):
            with mock.patch.object(M, 'P') as p, mock.patch.object(stage_capture, 'force_stage') as fs, contextlib.redirect_stdout(io.StringIO()):
                p.loaded_pair.return_value = [1, 2]
                armed, loaded = M.start_scripted(None, 'B03', sc, 1.0, force, layout)
            self.assertEqual((fs.call_args[0][2], fs.call_args[0][4]), want)
            self.assertEqual((armed, loaded), (p.arm.return_value, [1, 2]))
            p.place_fighters.assert_called_once()

    def test_a_scenario_installs_its_stubs_first(self):
        """Regression: camera_capture --pads without pad_script.py install before it captured a bout of the AI."""
        sc = {'name': 'x', 'tables': [[0], [0]]}
        with mock.patch.object(M, 'P') as p, contextlib.redirect_stdout(io.StringIO()):
            p.loaded_pair.return_value = [1, 2]
            M.start_scripted('pine', 'B03', sc, 7.0)
        self.assertEqual([c for c in p.method_calls if c[0] in ('install', 'load')], [mock.call.install('pine', 7.0), mock.call.load('pine', sc)])


class Joints(unittest.TestCase):
    """--joints: the chained weapons' joint springs read with every frame (formats/model.md 5.6 "Chained weapons")."""
    J1, J2 = 0xd00000, 0xd00400

    def walker(self, p, layouts):
        """A stub of joint_layout handing out `layouts` in turn; each walk takes the frame's time (the counters move on)."""
        calls = []

        def walk(pine, build):
            calls.append(build)
            for f in (P1, P2):
                p.put(f + M.F_COUNTER, struct.pack('<I', len(calls)))
            return layouts[min(len(calls), len(layouts)) - 1]
        return walk, calls

    def test_the_ranges_take_the_spring_context_reset_floor_and_pause(self):
        self.assertEqual(M.fighter_ranges(True, False, True), M.WORLD_FIGHTER + M.JOINT_FIGHTER)
        self.assertEqual(M.global_ranges(True, True, True), M.WORLD_GLOBAL + M.AI_GLOBAL + M.JOINT_GLOBAL)
        lo, hi = M.JOINT_FIGHTER[0]
        self.assertTrue(lo <= 0xbdc and 0xbe8 <= hi and lo <= M.F_WEAPON_LIST < hi)   # mode, weight, the list head
        lo, hi = M.JOINT_GLOBAL[0]
        b = BUILDS['B03']
        self.assertTrue(lo + SHIFT <= b['floor'] and b['pause'] + 4 <= hi + SHIFT)

    def test_a_frame_keeps_both_fighters_joint_objects_after_the_walk(self):
        p = FakePine()
        p.put(self.J1, bytes(range(256)) * 2 + bytes(M.SW.JOINT_SIZE - 512))
        p.put(self.J2, b'\x5a' * M.SW.JOINT_SIZE)
        walk, calls = self.walker(p, [[[self.J1], [self.J2]]])
        with mock.patch.object(M, 'joint_layout', walk):
            cap = M.capture(p, 'B03', 1, 5.0, {}, joints=True)
        self.assertEqual(len(calls), 1)
        self.assertEqual((cap['joint_layouts'], cap['joint_size']), ([[[self.J1], [self.J2]]], M.SW.JOINT_SIZE))
        fr = cap['frames'][0]
        self.assertEqual((fr['counter'], fr['joints']), (1, 0))   # the walk's frame 0 is not kept
        j = M.unpack(fr['j'])
        self.assertEqual(j, bytes(p.mem[self.J1:self.J1 + M.SW.JOINT_SIZE]) + b'\x5a' * M.SW.JOINT_SIZE)

    def test_a_failed_walk_leaves_the_frames_without_joints_until_its_retry(self):
        p = FakePine()
        walk, calls = self.walker(p, [None])
        with mock.patch.object(M, 'joint_layout', walk):
            cap = M.capture(p, 'B03', 1, 5.0, {}, joints=True)
        self.assertEqual((len(calls), cap['joint_layouts']), (1, []))
        self.assertNotIn('j', cap['frames'][0])

    def test_the_walk_finds_the_joints_on_the_weapon_list_and_gives_up_on_another_class(self):
        import test_swing_capture as T
        p = T.maxi(T.world())
        self.assertEqual(M.joint_layout(p, 'B03'), [[T.J1, T.J2], []])
        p.put(T.J2 + 0x250, struct.pack('<I', 0x1234))
        with contextlib.redirect_stderr(io.StringIO()):
            self.assertIsNone(M.joint_layout(p, 'B03'))

    def test_merged_bouts_index_their_own_layouts(self):
        def one(lay, n):
            return dict(tables=[[{}, {}]], frames=[dict(set=0, counter=n, joints=0, j='x'), dict(set=0, counter=n + 1)],
                        unstable=0, missed=0, joint_layouts=[lay], joint_size=M.SW.JOINT_SIZE)
        cap = M.merge([one([[1], [2]], 10), one([[3], [4]], 20)])
        self.assertEqual(cap['joint_layouts'], [[[1], [2]], [[3], [4]]])
        self.assertEqual([(f['set'], f.get('joints')) for f in cap['frames']], [(0, 0), (0, None), (1, 1), (1, None)])

    def test_without_joints_nothing_changes(self):
        cap = M.capture(FakePine(), 'B03', 1, 5.0, {})
        self.assertNotIn('joint_layouts', cap)
        self.assertNotIn('j', cap['frames'][0])


class CommandFile(unittest.TestCase):
    def test_a1_index_keeps_the_command_slots_only(self):
        with tempfile.TemporaryDirectory() as tmp:
            index = a1_dir(tmp)
        self.assertEqual(sorted(index.values()), [8, 16])

    def test_cmd_file_matches_the_whole_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            index = a1_dir(tmp)
        p = FakePine()
        p.put(P1 + M.F_CMD, struct.pack('<I', CMD_ADDR))
        p.put(CMD_ADDR, cmd_bytes(2))
        self.assertEqual(M.cmd_file(p, P1, index), dict(addr=CMD_ADDR, size=0x1f0, a1=16, exact=True))
        p.put(CMD_ADDR + 0x100, b'\xff')                 # one byte off: no a1 file
        self.assertEqual(M.cmd_file(p, P1, index), dict(addr=CMD_ADDR, size=0x1f0, a1=None, exact=False))

    def test_cmd_file_without_a_file(self):
        p = FakePine()
        self.assertEqual(M.cmd_file(p, P1, {}), dict(addr=0, size=0, a1=None, exact=False))
        p.put(P1 + M.F_CMD, struct.pack('<I', CMD_ADDR))  # a buffer that holds no container yet
        self.assertEqual(M.cmd_file(p, P1, {}), dict(addr=CMD_ADDR, size=0, a1=None, exact=False))


class Capture(unittest.TestCase):
    def test_one_frame_with_the_brains_and_the_command_files(self):
        with tempfile.TemporaryDirectory() as tmp:
            index = a1_dir(tmp)
        p = FakePine()
        ai_fighter(p, P1, 0, 2)
        ai_fighter(p, P2, 1, 1, ready=0, cmd=0)
        p.put(CMD_ADDR, cmd_bytes(1))
        brain1 = M.BRAIN + SHIFT + M.BRAIN_SIZE
        p.put(brain1 + M.B_ACTION, struct.pack('<I', 0x37))
        p.put(M.AI_INDEX + SHIFT, struct.pack('<II', 2, 3))
        p.put(M.LIBC_RAND + SHIFT, struct.pack('<Q', 0x1234_5678_9abc))
        cap = M.capture(p, 'B03', 1, 5.0, {}, ai_index=index)
        self.assertEqual(cap['ai'], dict(brain=M.BRAIN, brain_size=M.BRAIN_SIZE, index=M.AI_INDEX, libc_rand=M.LIBC_RAND))
        self.assertEqual([t['cmd']['a1'] for t in cap['tables'][0]], [8, None])
        self.assertTrue(cap['tables'][0][0]['cmd']['exact'])
        self.assertNotIn('cmd_retried', cap['tables'][0][1])  # P2's ready flag is down: no second read
        g = M.unpack(cap['frames'][0]['g'])
        gr = cap['global_ranges']
        self.assertEqual(M.gword(g, gr, M.BRAIN + M.BRAIN_SIZE + M.B_ACTION), 0x37)
        self.assertEqual([M.gword(g, gr, M.AI_INDEX + 4 * i) for i in (0, 1)], [2, 3])
        self.assertEqual(M.gword(g, gr, M.LIBC_RAND, '<Q'), 0x1234_5678_9abc)
        f = M.unpack(cap['frames'][0]['p1'])
        self.assertEqual(M.gword(f, cap['fighter_ranges'], M.F_CMD, '<I'), CMD_ADDR)

    def test_the_ai_actions_patch_leaves_only_the_listed_actions(self):
        """Key 9: 0xd is in table 0 and 0x6 in tactic 6; key 0xa: 0x38 is in tactic 2 alone, which the game never sets, and 0xe weighs
        0; key 0xb holds none of them."""
        data = cmd_events({9: [(1, 80), (0xd, 5)], 0xa: [(2, 90), (0xe, 0)], 0xb: [(3, 100)]},
                          {2: {0xa: [(0x38, 50)]}, 6: {9: [(6, 40)]}})
        patch = M.action_patch(data, (0x6, 0xd, 0xe, 0x38))
        self.assertEqual([p[1] for p in patch], [bytes([6, M.ACTION_WEIGHT, 0xd, M.ACTION_WEIGHT]).ljust(2 * PAIRS, b'\0')])
        o = patch[0][0]
        now = M.event_tables(data[:o] + patch[0][1] + data[o + 2 * PAIRS:])[0]
        self.assertEqual([(a, w) for _, a, w in now[9] if w], [(6, M.ACTION_WEIGHT), (0xd, M.ACTION_WEIGHT)])
        self.assertEqual([(a, w) for _, a, w in now[0xa] if w], [(2, 90)])

    def test_the_any_key_patch_gives_every_key_the_actions(self):
        """A key's own action comes first, then the rest, each key from the next one on, as many as fit."""
        acts = (0xd, 0x1b, 0x1c, 0x28, 0x2a, 0x2f, 0x3c, 0x12)
        data = cmd_events({9: [(1, 80), (0xd, 5)], 0xa: [(2, 90), (0x3c, 9)], 0xb: [(3, 100)]}, {1: {}})
        now = bytearray(data)
        for o, b in M.action_patch(data, acts, True):
            now[o:o + len(b)] = b
        got = {k: [a for _, a, w in v if w == M.ACTION_WEIGHT] for k, v in M.event_tables(bytes(now))[0].items()}
        self.assertEqual(got, {9: list(acts)[:PAIRS], 0xa: [0x3c, 0x1b, 0x1c, 0x28, 0x2a, 0x2f, 0x12],
                               0xb: list(acts[2:] + acts[:2])[:PAIRS]})

    def test_an_event_table_past_the_file_is_left_out(self):
        data = cmd_events({9: [(1, 80)]}, {1: {9: [(2, 70)]}, 3: {9: [(3, 60)]}})
        at = data.rindex(struct.pack('<2H', 1, PAIRS))                 # tactic 3's header: more keys than the file holds
        self.assertEqual(sorted(M.event_tables(data)), [0, 1, 3])
        self.assertEqual(sorted(M.event_tables(data[:at] + struct.pack('<H', 0x4000) + data[at + 2:])), [0, 1])

    def test_the_patch_is_written_once_into_the_matched_file(self):
        data = cmd_events({9: [(1, 80), (0xd, 5)]}, {1: {}})
        with tempfile.TemporaryDirectory() as tmp:
            with open(os.path.join(tmp, '0008.bin'), 'wb') as f:
                f.write(data)
            index = M.a1_index(tmp)
        p = FakePine()
        ai_fighter(p, P1, 0, 2)
        ai_fighter(p, P2, 1, 2, ready=0, cmd=0)
        p.put(CMD_ADDR, data)
        with mock.patch.object(M, 'write_patch', side_effect=lambda pine, addr, patch: [[o, b.hex()] for o, b in patch]) as wp:
            cap = M.capture(p, 'B03', 1, 5.0, {}, ai_index=index, actions=(0xd,))
        self.assertEqual(wp.call_count, 1)
        self.assertEqual(wp.call_args[0][1], CMD_ADDR)
        want = [[o, b.hex()] for o, b in M.action_patch(data, (0xd,))]
        self.assertEqual(len(want), 1)
        self.assertEqual(cap['tables'][0][0]['cmd']['patch'], want)
        self.assertNotIn('patch', cap['tables'][0][1]['cmd'])

    def test_the_abilities_are_written_into_both_blocks(self):
        log = []

        class Fake:
            def call(self, payload):
                log.extend(struct.iter_unpack('<BII', payload))

            def write32(self, addr, value):
                log.append((addr, value))

        M.write_abilities(Fake(), True)
        n = len(M.ABILITIES)
        self.assertEqual([a for _, a, _ in log[:n]], [P1 + 0x26f0 + 0x14 + 4 * i for i in range(n)])
        self.assertEqual(struct.unpack('<f', struct.pack('<I', log[3][2]))[0], 1.5)       # +0x20
        self.assertEqual(log[n], (P1 + 0x3a0c, 0x43660000))
        self.assertEqual(log[n + 1][1], P2 + 0x26f0 + 0x14)

    def test_a_file_loaded_after_the_set_start_is_matched_again_once(self):
        """The set starts before the file is in memory (no container header) while the ready flag is up: one more read."""
        with tempfile.TemporaryDirectory() as tmp:
            index = a1_dir(tmp)
        p = FakePine()
        ai_fighter(p, P1, 0, 2)
        ai_fighter(p, P2, 1, 2, ready=0, cmd=0)
        cap = M.capture(p, 'B03', 1, 5.0, {}, ai_index=index)
        t = cap['tables'][0][0]
        self.assertTrue(t['cmd_retried'])
        self.assertEqual(t['cmd'], dict(addr=CMD_ADDR, size=0, a1=None, exact=False))

    def test_a_stale_exact_match_is_read_again_for_the_fighters_slot(self):
        """Regression: the buffer still held the last bout's file (exact, slot 16) when the set started; the ready flag is up and
        the fighter's resource id 1 wants slot 8, so the file is matched once more."""
        p = FakePine()
        ai_fighter(p, P1, 0, 2)
        ai_fighter(p, P2, 1, 2, ready=0, cmd=0)
        got = [dict(addr=CMD_ADDR, size=0x1f0, a1=16, exact=True), dict(addr=0, size=0, a1=None, exact=False),
               dict(addr=CMD_ADDR, size=0x1f0, a1=8, exact=True)]
        with mock.patch.object(M, 'cmd_file', side_effect=got) as cf:
            cap = M.capture(p, 'B03', 1, 5.0, {}, ai_index={})
        self.assertEqual(cf.call_count, 3)
        self.assertEqual((cap['tables'][0][0]['cmd']['a1'], cap['tables'][0][0]['cmd_retried']), (8, True))

    def test_the_fighters_own_exact_file_is_not_read_again(self):
        p = FakePine()
        ai_fighter(p, P1, 0, 2)
        ai_fighter(p, P2, 1, 2, ready=0, cmd=0)
        got = [dict(addr=CMD_ADDR, size=0x1f0, a1=8, exact=True), dict(addr=0, size=0, a1=None, exact=False)]
        with mock.patch.object(M, 'cmd_file', side_effect=got) as cf:
            cap = M.capture(p, 'B03', 1, 5.0, {}, ai_index={})
        self.assertEqual(cf.call_count, 2)
        self.assertNotIn('cmd_retried', cap['tables'][0][0])

    def test_a_counter_moved_during_the_reads_drops_the_frame(self):
        """The next tick's fighter task counting +0x4388 while the brains are read: the reads never settle."""
        p = TickingPine(M.BRAIN + M.DATA_SHIFT['B03'])
        ai_fighter(p, P1, 0, 2)
        cap = M.capture(p, 'B03', 1, 0.3, {}, ai_index={})
        self.assertEqual(cap['frames'], [])
        self.assertGreater(cap['unstable'], 0)
        self.assertGreater(p.ticks, 0)

    def test_the_exact_generators_of_each_ai_step(self):
        """--exact: the stub's snapshot of the tick, None (left out) where a side's AI did not run in it."""
        p = FakePine()
        words = bytes(i % 253 for i in range(P.SNAP_WORDS))
        p.put(P.snapshot_at(1, 0), struct.pack('<2I', 0, 0) + words)
        p.put(P.snapshot_at(0, 0), struct.pack('<2I', 4, 4) + words)          # another tick's
        cap = M.capture(p, 'B03', 1, 5.0, {}, ai_index={}, exact=True)
        self.assertEqual(cap['rng_ranges'], [list(r) for r in P.SNAP_RANGES])
        self.assertNotIn('rng1', cap['frames'][0])
        self.assertEqual(M.unpack(cap['frames'][0]['rng2']), words)
        self.assertEqual(cap['frames'][0]['lost'], {})

    def test_the_snapshots_of_the_ticks_no_read_settled_in(self):
        p = FakePine()
        words = bytes(i % 251 for i in range(P.SNAP_WORDS))
        last = 40
        for t in range(last - P.SNAP_RING + 1, last + 1):                      # the ring after tick `last`
            p.put(P.snapshot_at(0, t), struct.pack('<2I', t, t) + words)
        p.put(P.snapshot_at(1, last - 1), struct.pack('<2I', last - 1, last - 1) + words)
        got = M.lost_snapshots(p, 3, last)
        self.assertEqual([int(t) for t in got], list(range(last - P.SNAP_RING + 1, last)))
        self.assertEqual([t for t, v in got.items() if 'rng2' in v], [str(last - 1)])
        self.assertEqual(M.unpack(got[str(last - 1)]['rng2']), words)
        self.assertEqual(M.lost_snapshots(p, last - 1, last), {})

    def test_the_pads_of_the_ticks_no_read_settled_in(self):
        """Regression: a player's press in a lost tick was guessed; the AI's step, which keeps the generators, does not run while its
        fighter lies on the floor (`ai_exact6` sets 3 and 4)."""
        p = FakePine()
        words = struct.pack('<4I', 0x400, 0x400, 0, 0x200)
        for t in (7, 8):
            p.put(P.pads_at(0, t), struct.pack('<I', t - 1) + words + struct.pack('<I', t - 1))
        p.put(P.pads_at(1, 8), struct.pack('<I', 6) + words + struct.pack('<I', 7))       # read while it was written
        self.assertEqual(M.lost_snapshots(p, 6, 9), {'7': {'pad1': words.hex()}, '8': {'pad1': words.hex()}})
        p = FakePine()
        self.assertEqual(M.lost_snapshots(p, 300, 2), {})                      # the counter started over

    def test_without_ai_nothing_changes(self):
        p = FakePine()
        cap = M.capture(p, 'B03', 1, 5.0, {})
        self.assertNotIn('ai', cap)
        self.assertNotIn('rng_ranges', cap)
        self.assertNotIn('cmd', cap['tables'][0][0])
        self.assertEqual((cap['fighter_ranges'], cap['global_ranges']), (M.FIGHTER_RANGES, M.GLOBAL_RANGES))


class View(unittest.TestCase):
    """--world: the drawn view of a frame (`view`): the context's current buffer first, then the one before, then the eye."""
    CTX, BUFS = 0xe00000, (0xe10000, 0xe10200)

    def world(self) -> FakePine:
        p = FakePine()
        p.put(M.G_CONTEXT + SHIFT, struct.pack('<I', self.CTX))
        p.put(self.CTX + M.CTX_BUFFERS, struct.pack('<2I', *self.BUFS))
        for i, b in enumerate(self.BUFS):
            p.put(b + M.BUFFER_VIEW, struct.pack('<16f', *[16.0 * i + k for k in range(16)]))
        p.put(self.CTX + M.CTX_EYE, struct.pack('<4f', 1, 2, 3, 1))
        return p

    def test_the_current_view_the_one_before_and_the_eye(self):
        got = struct.unpack('<36f', M.unpack(M.view_state(self.world(), SHIFT)))
        self.assertEqual(got, tuple(float(k) for k in range(32)) + (1, 2, 3, 1))

    def test_no_context_or_buffers_that_swap_give_none(self):
        self.assertIsNone(M.view_state(FakePine(), SHIFT))
        p = self.world()
        call, order = p.call, list(self.BUFS)

        def swapping(payload):                                    # a frame ends after every read
            out = call(payload)
            order.reverse()
            p.put(self.CTX + M.CTX_BUFFERS, struct.pack('<2I', *order))
            return out
        p.call = swapping
        self.assertIsNone(M.view_state(p, SHIFT))


def tick_state(p, state, vsync, idle):
    """The frame state's s8, the VSync counter and the idle wait's copy of it."""
    p.put(M.TICK_WORDS[0] + SHIFT, struct.pack('<bbbb', 0, state, 0, 0))
    p.put(M.TICK_WORDS[1] + SHIFT, struct.pack('<I', vsync))
    p.put(M.TICK_WORDS[2] + SHIFT, struct.pack('<I', idle))


class Settle(unittest.TestCase):
    def test_a_tick_is_over_in_the_idle_wait_or_behind_it(self):
        """Regression: a tick that stood still between two equal reads was kept half done (docs/07 1.7)."""
        for state, vsync, idle, whole in ((0, 8, 7, False), (1, 9, 7, False), (0, 8, 8, True), (-2, 8, 7, True), (-1, 8, 7, True)):
            p = FakePine()
            tick_state(p, state, vsync, idle)
            b = M.Batch()
            M.tick_words(b, SHIFT)
            b.add('w', 0xd00000, 4)
            b.add('c', P1 + M.F_COUNTER, 4)
            self.assertEqual(M.settle(p, b, 0) is not None, whole, (state, vsync, idle))

    def test_the_tick_words_may_move_between_the_reads(self):
        """The VSync counter and the frame state move on while a finished tick is read."""
        p = ChangingPine(M.TICK_WORDS[1] + SHIFT, 10 ** 9)
        tick_state(p, -2, 8, 7)
        b = M.Batch()
        M.tick_words(b, SHIFT)
        b.add('c', P1 + M.F_COUNTER, 4)
        self.assertIsNotNone(M.settle(p, b, 0))

    def test_settle_waits_for_two_equal_reads(self):
        """A word still changing on the first reads (the tick's last tasks) is read again until it holds still."""
        p = ChangingPine(0xd00000, 2)
        b = M.Batch()
        M.tick_words(b, SHIFT)
        b.add('w', 0xd00000, 4)
        b.add('c', P1 + M.F_COUNTER, 4)
        r = M.settle(p, b, 0)
        assert r is not None
        self.assertEqual(M.u32(r['w'], 0), 2)

    def test_settle_compares_once_even_after_a_slow_first_read(self):
        """Regression: a first read slower than SETTLE gave up without a second read (every frame unstable)."""
        b = M.Batch()
        M.tick_words(b, SHIFT)
        b.add('c', P1 + M.F_COUNTER, 4)
        clock = iter(i * 2 * M.SETTLE for i in range(100))
        with mock.patch.object(M.time, 'time', side_effect=lambda: next(clock)):
            self.assertIsNotNone(M.settle(FakePine(), b, 0))

    def test_settle_gives_up_when_the_word_never_holds(self):
        p = ChangingPine(0xd00000, 10 ** 9)
        b = M.Batch()
        M.tick_words(b, SHIFT)
        b.add('w', 0xd00000, 4)
        b.add('c', P1 + M.F_COUNTER, 4)
        self.assertIsNone(M.settle(p, b, 0))
        self.assertIsNone(M.settle(FakePine(), b, 1))      # the counter is not the frame's any more


class StartingPine(FakePine):
    """The next tick starts when a read reaches `addr`: the VSync counter goes on, the frame state is 0, the fighters' counters still
    stand (they move in the middle of the tick)."""

    def __init__(self, addr):
        super().__init__()
        self.addr = addr

    def call(self, payload):
        out = bytearray()
        for i in range(0, len(payload), 5):
            a = struct.unpack_from('<I', payload, i + 1)[0]
            out += super().call(payload[i:i + 5])
            if a == self.addr & ~7:
                tick_state(self, 0, 8, 7)
        return bytes(out)


class IdleRead(unittest.TestCase):
    """Regression: what is read once behind the settled blocks (the matrix arrays, the body spheres) was kept when the next tick had
    begun, as long as the fighters' counters had not moved."""
    SPHERE = 0xd00000

    def test_a_tick_that_began_during_the_read_drops_it(self):
        b = M.Batch()
        b.add('w', self.SPHERE, 4)
        self.assertIsNone(M.idle_read(StartingPine(self.SPHERE), b, P1, 0, SHIFT))
        b = M.Batch()
        b.add('w', self.SPHERE, 4)
        self.assertIsNotNone(M.idle_read(FakePine(), b, P1, 0, SHIFT))
        self.assertIsNone(M.idle_read(FakePine(), b, P1, 1, SHIFT))

    def test_the_body_spheres_of_the_next_tick_are_none(self):
        bout = [{'shapes': {'0x%x' % M.LISTS[0]: [[self.SPHERE, '']], '0x%x' % M.LISTS[1]: []}}] * 2
        self.assertIsNone(M.shape_state(StartingPine(self.SPHERE + M.SHAPE_CENTRES), bout, P1, 0, SHIFT))
        self.assertEqual(M.shape_state(FakePine(), bout, P1, 0, SHIFT), (['', ''], ['00' * 0x20] * 2))

    def test_the_matrix_arrays_of_the_next_tick_drop_the_frame(self):
        cap = M.capture(StartingPine(P1 + M.VOLATILE[0]), 'B03', 1, 0.3, {}, world=True)
        self.assertEqual(cap['frames'], [])
        self.assertGreater(cap['unstable'], 0)


class ChangingPine(FakePine):
    """Counts the word at `addr` up on each call, `changes` times."""

    def __init__(self, addr, changes):
        super().__init__()
        self.addr, self.left = addr, changes

    def call(self, payload):
        out = super().call(payload)
        if self.left > 0:
            self.left -= 1
            n = struct.unpack_from('<I', self.mem, self.addr)[0] + 1
            self.put(self.addr, struct.pack('<I', n))
        return out


class Summary(unittest.TestCase):
    FR = [(0x22c0, 0x23a0), (0x3de0, 0x3df0)]
    GR = [(M.BRAIN, M.BRAIN + 2 * M.BRAIN_SIZE)]

    def frame(self, p1, p2):
        """p1 / p2 = (type, action, key, level, level2) of the fighter on side 0 / 1."""
        blocks, g = {}, bytearray(2 * M.BRAIN_SIZE)
        for k, (typ, act, key, lv, lv2) in enumerate((p1, p2)):
            f = bytearray(0xe0 + 0x10)
            struct.pack_into('<b', f, M.F_SIDE - 0x22c0, k)
            struct.pack_into('<I', f, M.F_TYPE - 0x22c0, typ)
            f[M.F_INPUT - 0x22c0] = 1
            struct.pack_into('<Ii', f, 0xe0, CMD_ADDR, 1)
            blocks['p%d' % (k + 1)] = M.pack(bytes(f))
            b = k * M.BRAIN_SIZE
            struct.pack_into('<I', g, b + M.B_ACTION, act)
            struct.pack_into('<h', g, b + M.B_KEY, key)
            struct.pack_into('<i', g, b + M.B_LEVEL, lv)
            struct.pack_into('<i', g, b + M.B_LEVEL2, lv2)
        return dict(blocks, g=M.pack(bytes(g)), set=0)

    def test_ai_summary_counts_served_frames_actions_and_starts(self):
        human = (1, 0, 0, 0, 0)
        fr = [self.frame((2, 0x24, 5, 3, 2), human), self.frame((2, 0x24, 5, 3, 2), human),
              self.frame((2, 0x37, 0x10, 4, 2), human), self.frame((1, 0x37, 0x10, 4, 2), human),
              self.frame((0x30, 0x37, 0x10, 4, 2), human)]
        lines = M.ai_summary(dict(fighter_ranges=self.FR, global_ranges=self.GR, frames=fr))
        self.assertEqual(lines, [
            'P1: AI step on 4 of 5 frames; levels 3/2 x2, 4/2 x2',
            '    actions by frames: 0x24 x2, 0x37 x2',
            '    actions started: 0x37 x1',          # the human frame between breaks the run: no start counted after it
            '    keys by frames: 0x5 x2, 0x10 x2',
            'P2: AI step on 0 of 5 frames; levels ',
            '    actions by frames: ',
            '    actions started: ',
            '    keys by frames: '])


class Standard(unittest.TestCase):
    """--standard joins through results_capture's driver, which waits on the scenes instead of fixed boot times (the fixed
    30 s of intro_capture's driver missed the join on a slow boot, 2026-11-25, and the run captured the attract)."""

    def run_main(self, *extra, start=None):
        calls = self.calls = []
        pine = mock.Mock()
        pine.close.side_effect = lambda: calls.append('close')

        def started(d):
            calls.append(('start', d.p is pine))
            if start:
                raise start

        with tempfile.TemporaryDirectory() as tmp, \
                mock.patch('legend_capture.connect', side_effect=lambda: calls.append('connect') or pine), \
                mock.patch('results_capture.Driver.start', autospec=True, side_effect=started), \
                mock.patch.object(M, 'capture', side_effect=lambda *a, **k: calls.append('capture') or {}), \
                mock.patch.object(M, 'a5_index', side_effect=lambda _: calls.append('a5') or {}), \
                mock.patch.object(M, 'a1_index', side_effect=lambda _: calls.append('a1') or {}), \
                mock.patch.object(M, 'summary'), contextlib.redirect_stderr(io.StringIO()):
            rc = M.main(['x', 'capture', '--a5', tmp, '--out', os.path.join(tmp, 'c.json'), '--standard', *extra])
        return rc, calls

    def test_the_run_starts_on_the_scene_driver_before_the_capture(self):
        """Regression: the a5 / a1 indexes (seconds) were built after the run had started, while its first bout loaded."""
        _, calls = self.run_main('--ai', '--a1', 'a1')
        self.assertEqual(calls, ['a5', 'a1', 'connect', ('start', True), 'capture', 'close'])

    def test_a_run_that_does_not_start_still_closes_the_connection(self):
        with self.assertRaises(SystemExit):
            self.run_main(start=SystemExit('no STANDARD'))
        self.assertEqual(self.calls, ['a5', 'connect', ('start', True), 'close'])

    def test_standard_refuses_forced_stages_and_other_builds(self):
        for extra in (('--force', '5'), ('--build', 'A10')):
            with self.assertRaises(SystemExit):
                self.run_main(*extra)


class Training(unittest.TestCase):
    def test_the_pads_walk_in_then_attack_and_repeat(self):
        period = sum(k for k, _ in M.TRAINING_PADS)
        self.assertEqual([M.training_pad(n) for n in (0, 23, 24, 28, 42, period, period + 24)],
                         [0x0400, 0x0400, 0x0200, 0, 0x0100, 0x0400, 0x0200])

    def test_a_mode_is_told_by_the_type_and_the_level(self):
        self.assertTrue(M.training_is(2, 4, 2, 4))
        self.assertFalse(M.training_is(2, 4, 2, 2))
        self.assertTrue(M.training_is(0x60, None, 0x60, 4))      # the dummies keep the last AI level
        self.assertFalse(M.training_is(5, None, 2, 4))

    def test_the_modes_press_start_and_right_until_the_computer_is_there(self):
        words = {'type': 2, 'level': 1}
        pressed = []

        class Driver:
            def read(self, addr, size):
                word = words['type'] if addr == 0x3fb500 + M.F_TYPE else words['level']
                return struct.pack('<I', word)

            def hold(self, bits, seconds, part):
                pressed.append(bits)
                if bits == M.PAD_START | M.PAD_RIGHT:
                    words['level'] = 2

        M.training_mode(Driver(), 'NORMAL', 2, 2)
        self.assertEqual(pressed, [M.PAD_START, M.PAD_START | M.PAD_RIGHT, M.PAD_START, 0])
        with self.assertRaises(SystemExit):
            M.training_mode(Driver(), 'STAND', 5, None)

    def test_training_runs_its_own_capture_after_the_indexes(self):
        calls = []
        pine = mock.Mock()
        with tempfile.TemporaryDirectory() as tmp, \
                mock.patch('legend_capture.connect', side_effect=lambda: calls.append('connect') or pine), \
                mock.patch.object(M, 'training_capture', side_effect=lambda *a: calls.append('training') or {}), \
                mock.patch.object(M, 'capture', side_effect=AssertionError('no bout capture of its own')), \
                mock.patch.object(M, 'a5_index', side_effect=lambda _: calls.append('a5') or {}), \
                mock.patch.object(M, 'a1_index', side_effect=lambda _: calls.append('a1') or {}), \
                mock.patch.object(M, 'summary'):
            M.main(['x', 'capture', '--a5', tmp, '--out', os.path.join(tmp, 'c.json'), '--training', '--ai', '--a1', 'a1'])
        self.assertEqual(calls, ['a5', 'a1', 'connect', 'training'])

    def test_training_needs_the_ai_state_and_no_other_run(self):
        for extra in (('--training',), ('--training', '--ai', '--a1', 'a1', '--standard'),
                      ('--training', '--ai', '--a1', 'a1', '--force', '5')):
            with self.assertRaises(SystemExit), contextlib.redirect_stderr(io.StringIO()):
                M.main(['x', 'capture', '--a5', 'a5', '--out', 'c.json', *extra])


if __name__ == '__main__':
    unittest.main()
