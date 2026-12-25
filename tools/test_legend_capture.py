#!/usr/bin/env python3
"""Tests for legend_capture.py on synthetic polls.

    python3 -I tools/test_legend_capture.py
"""
import os
import struct
import sys
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import legend_capture as L  # noqa: E402


class MemoryDriver(L.Driver):
    """The driver on a fake memory: `fetch(addr, size)` answers its reads (no emulator, no PINE)."""

    def __init__(self, fetch, karma=False, skills=False):
        self.fetch, self.karma, self.skills = fetch, karma, skills

    def read(self, addr, size):
        return self.fetch(addr, size)


def g_block(profile, counter, battle, phase, time_, mode=0x1b, lock=0, human=0, winner=-1, result=0, clock=0, fighter=0):
    g = bytearray(L.G_SIZE)
    struct.pack_into('<H', g, 0x4a, result)
    struct.pack_into('<i', g, 0x94, clock)
    struct.pack_into('<I', g, 0xd0, fighter)
    struct.pack_into('<b', g, 0x16, human)
    struct.pack_into('<b', g, 0x1a, winner)
    struct.pack_into('<h', g, 2, profile)
    struct.pack_into('<i', g, 4, counter)
    struct.pack_into('<H', g, 0x1e, mode)
    struct.pack_into('<h', g, 0x20, battle)
    struct.pack_into('<i', g, 0x28, phase)
    struct.pack_into('<i', g, 0x2c, time_)
    struct.pack_into('<i', g, 0x4c, lock)
    return g.hex()


def load_task(state, lv0, lv1, stats):
    t = bytearray(L.TASK_SIZE)
    struct.pack_into('<3i', t, 0x5c, state, lv0, lv1)
    struct.pack_into('<8i', t, 0x68, *stats)
    return {'kind': 'load', 'raw': t.hex()}


def help_task(count, closing, wstate=None, wt=0.0, vis=0):
    t = bytearray(L.TASK_SIZE)
    struct.pack_into('<i', t, 0x28, count)
    struct.pack_into('<i', t, 0x54, closing)
    d = {'kind': 'help', 'raw': t.hex()}
    if wstate is not None:
        w = bytearray(L.WINDOW_SIZE)
        struct.pack_into('<i', w, 0x8c, wstate)
        struct.pack_into('<f', w, 0x2c, wt)
        struct.pack_into('<i', w, 0x9c, vis)
        d['window'] = w.hex()
    return d


def result_task(state, timer, left, tail=bytes(13)):
    t = bytearray(L.TASK_SIZE)
    struct.pack_into('<i', t, 0x58, state)
    struct.pack_into('<f', t, 0x2c, timer)
    struct.pack_into('<f', t, 0x50, timer + 1)
    struct.pack_into('<f', t, 0x54, 19.0)
    struct.pack_into('<f', t, 0x70, 4.0)
    struct.pack_into('<I', t, 0x74, left)
    t[0x78:0x85] = tail
    return {'kind': 'result', 'raw': t.hex()}


def poll(frame, g, tasks=(), clean=True, run=None):
    s = {'frame': frame, 'clean': clean, 'scene': 8, 'g': g, 'tasks': {'%x' % (0x7a0000 + k): t for k, t in enumerate(tasks)}}
    if run is not None:
        s['run'] = run
    return s


class LegendCaptureTests(unittest.TestCase):
    def test_decoders_read_the_fields(self):
        self.assertEqual(L.decode_g(bytes.fromhex(g_block(2, 5, 1, 6, 7, lock=1, winner=0))), [2, 5, 0x1b, 1, 6, 7, 1, 0, 0])
        t = bytes.fromhex(load_task(2, 1, 9, [1, 1, 1, 1, 3, 5, 5, 1])['raw'])
        self.assertEqual(L.decode_load(t), [2, 1, 9, 1, 1, 1, 1, 3, 5, 5, 1])
        h = help_task(301, 1, 6, 5.0, 1)
        self.assertEqual(L.decode_help(bytes.fromhex(h['raw']), bytes.fromhex(h['window'])), [301, 1, 6, 5.0, 1])
        self.assertEqual(L.decode_help(bytes.fromhex(h['raw']), None), [301, 1, None, None, None])
        r = L.decode_result(bytes.fromhex(result_task(2, 299.0, 57760, bytes([1, 22, 1, 26, 26, 0, 0, 0, 0, 1, 1, 1, 1]))['raw']))
        self.assertEqual(r[:6], [2, 299.0, 300.0, 19.0, 4.0, 57760])
        self.assertEqual(r[6:], [1, 22, 1, 26, 26, 0, 0, 0, 0, 1, 1, 1, 1])

    def test_reduce_keeps_one_record_a_frame_and_each_distinct_state_in_order(self):
        polls = [
            poll(10, g_block(2, 0, 1, 0, -1), [help_task(0, 0)]),
            poll(10, g_block(2, 0, 1, 0, 0), [help_task(1, 0, 6, 6.0, 1), load_task(2, 1, 9, [0] * 8)], run='ab'),
            poll(10, g_block(2, 0, 1, 0, 0), [help_task(1, 0, 6, 6.0, 1)]),
            poll(11, g_block(2, 1, 1, 0, 0), [help_task(9, 9, 9, 9.0, 9)], clean=False),
            poll(11, g_block(2, 1, 1, 0, 0), [help_task(2, 0, 6, 5.0, 1), {'kind': 'skills', 'raw': '00'}]),
        ]
        frames = L.reduce(polls)
        self.assertEqual([f['frame'] for f in frames], [10, 11])
        self.assertEqual(frames[0]['help'], [[0, 0, None, None, None], [1, 0, 6, 6.0, 1]])
        self.assertEqual(frames[0]['load'], [[2, 1, 9] + [0] * 8])
        self.assertEqual(frames[0]['g'], [2, 0, 0x1b, 1, 0, 0, 0, 0, -1])
        self.assertEqual(frames[0]['run'], 'ab')
        self.assertEqual(frames[1]['help'], [[2, 0, 6, 5.0, 1]], 'a torn poll is dropped')
        self.assertNotIn('run', frames[1])
        self.assertEqual(frames[1]['result'], [])
        self.assertEqual(frames[1]['change'], [])

    def test_the_soul_points_inputs(self):
        g = bytes.fromhex(g_block(1, 0, 2, 5, 0, result=3, clock=27, fighter=L.FIGHTERS[0]))
        self.assertEqual(L.decode_score(g, [[1.0, 240.0], [1.25, 0.0]]), [3, 27, L.FIGHTERS[0], 1.0, 240.0, 1.25, 0.0])
        frames = L.reduce([dict(poll(5, g.hex()), lives=[[1.0, 200.0], [1.0, 1.0]]), poll(6, g_block(1, 1, 2, 5, 1))])
        self.assertEqual(frames[0]['score'], [3, 27, L.FIGHTERS[0], 1.0, 200.0, 1.0, 1.0])
        self.assertNotIn('score', frames[1], 'a poll without the lives (an older capture) keeps none')
        short = dict(poll(7, bytes(0x60).hex()), lives=[[1.0, 1.0], [1.0, 1.0]])
        self.assertNotIn('score', L.reduce([short])[0], 'the globals of an older capture end before the clock')

    def test_the_run_block_is_kept_where_it_changes(self):
        frames = L.reduce([poll(1, g_block(1, 0, 1, 5, 0), run='aa'), poll(2, g_block(1, 1, 1, 5, 1), run='aa'),
                           poll(3, g_block(1, 2, 1, 5, 2), run='bb')])
        self.assertEqual([f.get('run') for f in frames], ['aa', None, 'bb'])

    def test_change_decoder(self):
        t = bytearray(L.TASK_SIZE)
        struct.pack_into('<i', t, 0x50, 5)
        struct.pack_into('<f', t, 0x2c, 120.0)
        struct.pack_into('<f', t, 0x58, 20.0)
        struct.pack_into('<f', t, 0x5c, 3.0)
        struct.pack_into('<2i', t, 0x60, 190000, 189600)
        struct.pack_into('<4h', t, 0x68, 4, 6, 52, 50)
        t[0x70:0x74] = bytes([17, 16, 16, 16])
        struct.pack_into('<4b', t, 0x74, 2, -1, 0, 1)
        self.assertEqual(L.decode_change(bytes(t)), [5, 120.0, 20.0, 3.0, 190000, 189600, 4, 6, 52, 50, 17, 16, 16, 16, 2, -1, 0, 1])

    def test_summary_lists_the_changes(self):
        frames = L.reduce([
            poll(1, g_block(2, 0, 1, 0, 0), [load_task(2, 1, 9, [0] * 8)]),
            poll(2, g_block(2, 1, 1, 0, 0), [load_task(2, 1, 9, [0] * 8)]),
            poll(3, g_block(1, 1223, 1, 5, 0), [result_task(0, 49.0, 58000)]),
        ])
        lines = L.summary(frames)
        self.assertEqual(len(lines), 2)
        self.assertIn('battle 1 profile 2', lines[0])
        self.assertTrue(lines[0].endswith('load'))
        self.assertTrue(lines[1].endswith('result'))


class KarmaTests(unittest.TestCase):
    def test_msgman_and_text_decoders(self):
        t = bytearray(L.TASK_SIZE)
        struct.pack_into('<4i', t, 0xb0, 2, 1, 5, 2)
        struct.pack_into('<Hh4xf', t, 0x50 + 24, 7, 3000, 242.0)
        head, count, delay, row, entries = L.decode_msgman(bytes(t))
        self.assertEqual([head, count, delay, row], [2, 1, 5, 2])
        self.assertEqual(entries[2], [7, 3000, 242.0])
        t = bytearray(L.TASK_SIZE)
        struct.pack_into('<i', t, 0x28, 2)
        struct.pack_into('<Hh', t, 0x50, 1, 500)
        struct.pack_into('<i', t, 0x7c, 59)
        struct.pack_into('<5f', t, 0x80, 460.0, 154.0, 520.0, 400.0, 480.0)
        struct.pack_into('<iffi', t, 0x94, 1, 0.5, 1.25, 1)
        t[0x5c:0x5c + 18] = b'Counter Hit Bonus\0'
        self.assertEqual(L.decode_karma_text(0x7a0000, bytes(t)), [0x7a0000, 2, 1, 500, 59, 460.0, 154.0, 520.0, 400.0, 480.0,
                                                                    1, 0.5, 1.25, 1, 'Counter Hit Bonus'])

    def test_statistics_words_of_the_battle(self):
        block = bytes(range(256)) * 8
        block = block[:L.STATS_SIZE]
        words = L.stats_words(block, 3)
        at = L.RECORDS - L.STATS + 3 * L.RECORD_SIZE
        self.assertEqual(len(words), L.STATS_HEAD + L.RECORD_SIZE)
        self.assertEqual(words[:L.STATS_HEAD], block[:L.STATS_HEAD])
        self.assertEqual(words[L.STATS_HEAD:], block[at:at + L.RECORD_SIZE])

    def test_reduce_keeps_the_messages_and_the_statistics_where_they_change(self):
        stats = bytes(L.STATS_SIZE).hex()
        one = dict(poll(10, g_block(1, 0, 1, 2, 1)), stats=stats, msgman=[0, 1, 0, 0, []], texts=[])
        two = dict(poll(10, g_block(1, 0, 1, 2, 1)), stats=stats, msgman=[1, 0, 12, 1, []], texts=[[1]])
        three = dict(poll(11, g_block(1, 0, 1, 2, 2)), stats=stats, msgman=[1, 0, 11, 1, []], texts=[[1]])
        frames = L.reduce([one, two, three])
        self.assertEqual(len(frames[0]['msgman']), 2)
        self.assertEqual(frames[0]['texts'], [[], [[1]]])
        self.assertIn('stats', frames[0])
        self.assertNotIn('stats', frames[1])
        self.assertEqual(len(bytes.fromhex(frames[0]['stats'])), L.STATS_HEAD + L.RECORD_SIZE)

    def test_a_karma_scan_tracks_the_message_manager(self):
        pool = bytearray(L.TASKS * L.TASK_SIZE)
        for i in range(L.TASKS):
            struct.pack_into('<H', pool, i * L.TASK_SIZE + L.T_FLAGS, L.FREE)
        for i, vt in ((3, L.VT_MSGMAN), (5, 0x4b6cb0)):
            struct.pack_into('<H', pool, i * L.TASK_SIZE + L.T_FLAGS, 0)
            struct.pack_into('<I', pool, i * L.TASK_SIZE + L.T_VTABLE, vt)
        manager = 0x700000
        base = (manager + L.POOL_ALIGN) & ~0xf
        d = MemoryDriver(lambda a, n: struct.pack('<I', manager) if a == L.MANAGER_PTR else bytes(pool), karma=True)
        self.assertEqual(d.scan(), {base + 3 * L.TASK_SIZE: 'msgman', base + 5 * L.TASK_SIZE: 'result'})

    def test_the_text_tasks_are_walked_down_the_list(self):
        def task(vt, depth, nxt):
            t = bytearray(L.TASK_SIZE)
            struct.pack_into('<I', t, L.T_NEXT, nxt)
            t[L.T_DEPTH] = depth
            struct.pack_into('<I', t, L.T_VTABLE, vt)
            return bytes(t)
        memory = {0x800000: task(L.VT_KARMA_TEXT, 3, 0x801000), 0x801000: task(0x4bc000, 3, 0x802000),
                  0x802000: task(L.VT_KARMA_TEXT, 2, 0x803000)}
        d = MemoryDriver(lambda a, n: memory[a])
        got = d.children(task(L.VT_MSGMAN, 2, 0x800000))
        self.assertEqual(list(got), [0x800000])


class SkillsTests(unittest.TestCase):
    def test_words(self):
        t = bytearray(L.TASK_SIZE)
        t[0x50] = 1
        struct.pack_into('<f', t, 0x2c, 79.0)
        self.assertEqual(L.decode_watcher(bytes(t)), [1, 79.0])
        t = bytearray(L.TASK_SIZE)
        struct.pack_into('<f', t, 0x2c, 19.0)
        struct.pack_into('<3f', t, 0x50, -144.0, 96.0, 0.5)
        t[0x5c:0x5f] = bytes([2, 1, 0])
        t[0x5f + 1] = t[0x5f + 19] = 1
        self.assertEqual(L.decode_shown(bytes(t)), [0, 1, 2, 19.0, -144.0, 96.0, 0.5, [1, 19]])
        t = bytearray(L.TASK_SIZE)
        struct.pack_into('<f', t, 0x2c, 20.0)
        struct.pack_into('<3f2i', t, 0x50, 32.0, 32.0, 30.0, 1, 0)
        t[0x64:0x6e] = bytes(range(10))
        self.assertEqual(L.decode_panel(bytes(t)), [32.0, 32.0, 30.0, 1, 0, 20.0, list(range(10))])

    def test_writes(self):
        w = L.ability_writes()
        self.assertEqual(len(w), 26)
        self.assertEqual((w[0][0], w[2]), (L.FIGHTERS[0] + 0x2704, (L.FIGHTERS[0] + 0x270c, L.ONE)))

    def test_folded_states(self):
        shown = [[[0, 80.0], [[0, 0, 0, 19.0, -144.0, 96.0, 0.05, [1]]]]]
        base = {'frame': 7, 'scene': 8, 'g': g_block(1, 0, 1, 2, 30), 'legend': [0, 0, 0], 'tasks': {}}
        frames = L.reduce([dict(base, skills=shown, events=[[64, 0], [0, 0]]), dict(base, skills=shown, events=[[0, 0], [0, 0]])])
        self.assertEqual(frames[0]['skills'], [shown])
        self.assertEqual(frames[0]['events'], [[[64, 0], [0, 0]], [[0, 0], [0, 0]]])


class Connect(unittest.TestCase):
    def test_a_booting_vm_is_waited_for(self):
        """Regression: PINE answered before the VM had started, its failed read (RuntimeError) ended the capture."""
        made = []

        def pine(_slot):
            p = mock.Mock()
            made.append(p)
            return p

        reads = [OSError('no socket'), RuntimeError('PINE reply failure'), struct.pack('<i', 6)]

        def read(_driver, _addr, _size):
            r = reads.pop(0)
            if isinstance(r, Exception):
                raise r
            return r

        with mock.patch('pine_dump.Pine', side_effect=pine), mock.patch.object(L.Driver, 'read', read), \
                mock.patch.object(L.time, 'sleep'):
            self.assertIs(L.connect(), made[-1])
        self.assertEqual([p.close.called for p in made], [True, True, False])

    def test_gives_up_after_the_tries(self):
        with mock.patch('pine_dump.Pine', side_effect=OSError('no socket')), mock.patch.object(L.time, 'sleep'), \
                self.assertRaises(SystemExit):
            L.connect(tries=3)


class EndsTest(unittest.TestCase):
    """How the driver ends the battles (`--ends`)."""

    def test_the_names_take_turns(self):
        self.assertEqual([L.end_of(b, ('ring', 'hurt')) for b in (1, 2, 3)], ['ring', 'hurt', 'ring'])

    def test_what_a_poll_writes(self):
        life = [f + L.F_LIFE for f in L.FIGHTERS]
        full, hurt = L.float_word(L.FULL_LIFE), L.float_word(L.HURT_LIFE)
        self.assertEqual(L.fight_writes('perfect', 2, False, False, True, 0), [(life[0], full)])
        self.assertEqual(L.fight_writes('perfect', 2, True, False, True, 0), [(life[1], L.ONE), (life[0], full)])
        self.assertEqual(L.fight_writes('perfect', 3, True, True, True, 0), [])
        self.assertEqual(L.fight_writes('hurt', 2, True, True, False, 0), [(life[0], hurt)])
        self.assertEqual(L.fight_writes('time', 2, True, False, True, 0), [(life[0], full)])
        self.assertEqual(L.fight_writes('ring', 3, True, False, True, 0x00030201), [(L.FIGHTERS[1] + 0x23a0, 0x01030201)])

    def test_the_writes_follow_the_human_side(self):
        life = [f + L.F_LIFE for f in L.FIGHTERS]
        full = L.float_word(L.FULL_LIFE)
        self.assertEqual(L.fight_writes('perfect', 2, True, False, True, 0, 1), [(life[0], L.ONE), (life[1], full)])
        self.assertEqual(L.fight_writes('ring', 3, True, False, True, 0, 1), [(L.FIGHTERS[0] + 0x23a0, 0x01000000)])

    def test_a_lost_battle_puts_the_human_out(self):
        self.assertEqual([L.out_side(e, h) for e in ('ring', 'lost') for h in (0, 1)], [1, 0, 0, 1])
        self.assertEqual(L.fight_writes('lost', 3, True, False, True, 0x00030201, 1), [(L.FIGHTERS[1] + 0x23a0, 0x01030201)])


class ResultsTests(unittest.TestCase):
    """Scene 0x36: the summary, its name entry, the ranking name entry; the dim's words."""

    def test_summary_and_entry_decoders(self):
        t = bytearray(L.TASK_SIZE)
        t[0x58] = 1
        for o, v in ((0x2c, 119.0), (0x50, 120.0), (0x54, 19.0), (0x70, 3.0)):
            struct.pack_into('<f', t, o, v)
        struct.pack_into('<2i', t, 0x74, 2820, 797180)
        self.assertEqual(L.decode_summary(bytes(t)), [1, 119.0, 120.0, 19.0, 3.0, 2820, 797180])
        t = bytearray(L.TASK_SIZE)
        t[0x84], t[0x85] = 1, 0
        struct.pack_into('<f', t, 0x2c, 12.0)
        self.assertEqual(L.decode_entry(bytes(t), None), [1, 12.0, 0] + [None] * 8)
        parts = {'seconds': 98, 'slot': 1, 'blink': 30.0, 'chars': [65] + [32] * 9, 'cycle': 5.0, 'pulse': 10.0,
                 'key': [66, 95.0, 203.0, 95.0, 190.0, 1.5, -6.0, 12.0, 1, 2], 'pulses': [0.0] * 10}
        self.assertEqual(L.decode_entry(bytes(t), parts), [1, 12.0, 0, 98, 1, 30.0, [65] + [32] * 9, 5.0, 10.0, parts['key'], [0.0] * 10])
        self.assertEqual(L.pressed_words(L.decode_entry(bytes(t), parts)), [1, [65] + [32] * 9, 66, 95.0, 203.0, 1, 2])
        self.assertEqual(L.pressed_words(L.decode_entry(bytes(t), None)), [1, None])

    def test_the_ranking_entrys_words(self):
        w = struct.pack('<i8x2f', 3, 320.0, 60.0)
        e = struct.pack('<11i', 2, 0x23, 1, 77, 5, 3, 58, 14, 0x1000, -9, 0) + b'ABC\0' + bytes(16)
        self.assertEqual(L.decode_rank_in(w, e), [3, 320.0, 60.0, 2, 0x23, 1, 77, 5, 3, 58, 14, 0x1000, -9, 0, 'ABC'])

    def test_reduce_keeps_the_dim_and_the_ranking_words(self):
        f = L.reduce([dict(poll(1, g_block(1, 0, 1, 5, 0)), dim=[1, 0.5, 1, 7, 8], rank_in=[[0], [3]])])[0]
        self.assertEqual((f['dim'], f['rank_in']), ([1, 0.5, 1, 7, 8], [[0], [3]]))
        self.assertNotIn('dim', L.reduce([poll(1, g_block(1, 0, 1, 5, 0))])[0], 'an older capture has none')

    def test_the_presses_go_to_the_frames(self):
        frames = [{'frame': 5}, {'frame': 6}, {'frame': 9}]
        L.attach_presses(frames, [(5, 1), (7, 2), (9, 3), (12, 4)])
        self.assertEqual([f.get('pads') for f in frames], [[1], None, [2, 3]])


if __name__ == '__main__':
    unittest.main()
