#!/usr/bin/env python3
"""Unit tests for tools/kh11_cmds.py and tools/mscript_commands.py.  Synthetic bytecode always; with SC3_A5_DIR=<dir with a5 NNNN.bin>
the real packages are scanned and every used command id must be documented; with SC3_A3_DIR=<dir with a3 NNNN.bin> every event-scene
script must decode as the KH11 VM's byte code from its header's end to its last byte.

    python3 -I tools/test_kh11_cmds.py
"""
import csv
import os
import struct
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kh11_cmds as K  # noqa: E402
import mscript_commands as M  # noqa: E402

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
CMD_CSV = os.path.join(ROOT, 'docs', 'data', 'mscript_commands.csv')
QUERY_CSV = os.path.join(ROOT, 'docs', 'data', 'mscript_queries.csv')
DOC = os.path.join(ROOT, 'docs', 'formats', 'motion-commands.md')


def differing_lines(new, old, limit=5):
    """The first lines (index, new, old) where two texts differ, and their line counts when those differ."""
    a, b = new.split('\n'), old.split('\n')
    out: list[tuple] = [(k, x[:140], y[:140]) for k, (x, y) in enumerate(zip(a, b)) if x != y][:limit]
    if len(a) != len(b):
        out.append(('lines', len(a), len(b)))
    return out


def push(v):
    return bytes([9]) + struct.pack('>h', v)


def call(native, argc, push_result=False):
    return bytes([0x25 | (0x80 if push_result else 0), native, argc])


class ScriptTests(unittest.TestCase):
    def calls(self, code):
        return list(K.calls_with_args(code + bytes([2]), 0))

    def test_cmd_constants(self):
        code = push(14) + push(8) + call(3, 2)
        self.assertEqual(self.calls(code), [(3, 2, [14, 8])])

    def test_non_constant_argument(self):
        code = bytes([0x0a]) + struct.pack('>H', 5) + push(1) + call(37, 2)   # LOAD reg5, PUSH 1
        self.assertEqual(self.calls(code), [(37, 2, [None, 1])])

    def test_binary_op_makes_unknown(self):
        code = push(1) + push(2) + bytes([0x0c]) + call(2, 1)
        self.assertEqual(self.calls(code), [(2, 1, [None])])

    def test_two_calls_keep_stack_separate(self):
        code = push(1006) + push(2) + call(3, 2) + push(2000) + push(39) + call(3, 2)
        self.assertEqual(self.calls(code), [(3, 2, [1006, 2]), (3, 2, [2000, 39])])

    def test_result_push_feeds_next_call(self):
        code = push(11) + push(2) + call(1, 2, push_result=True) + call(9, 1)
        res = self.calls(code)
        self.assertEqual(res[0], (1, 2, [11, 2]))
        self.assertEqual(res[1][0:2], (9, 1))

    def test_calls_at_gives_the_address(self):
        code = push(14) + push(8) + call(3, 2) + push(1) + call(6, 1) + bytes([2])
        self.assertEqual(list(K.calls_at(code, 0)), [(6, 3, 2, [14, 8]), (12, 6, 1, [1])])

    def test_decided_calls_take_the_answered_branch(self):
        # QUERY(4004, 64) tested at once by JZ / JNZ: the answer picks the branch, None keeps both (the ending's chains, docs/03 2.4.1)
        for jump, on_true in ((0x28, 4187), (0x29, 4213)):
            code = (push(4004) + push(64) + call(1, 2, push_result=True) + bytes([jump]) + struct.pack('>H', 19)
                    + push(4187) + call(6, 1) + bytes([8]) + push(4213) + call(6, 1) + bytes([2]))
            on_false = 4187 + 4213 - on_true
            nexts = lambda v: [c[3][0] for c in K.decided_calls(code, 0, lambda _: v) if c[1] == 6]   # noqa: E731
            self.assertEqual(nexts(True), [on_true], jump)
            self.assertEqual(nexts(False), [on_false], jump)
            self.assertEqual(sorted(nexts(None)), [4187, 4213], jump)
            self.assertEqual(K.decided_calls(code, 0, lambda _: True)[0], (6, 1, 2, [4004, 64]))


def a3_package(code, name=b'test'):
    """A one-chunk a3 container whose chunk 0 is a script header of 0x40 bytes and `code`."""
    head = struct.pack('<II', 0x74564587, 0x40) + name.ljust(32, b'\0') + bytes(0x40 - 0x28)
    c0 = head + code
    c0 += bytes(-len(c0) % 0x80)
    return struct.pack('<III', 1, 0x80, 0x80 + len(c0)) + bytes(0x80 - 12) + c0


class A3Tests(unittest.TestCase):
    def test_script_starts_after_the_header(self):
        # JZ over the call: its target counts from the code start (0x40), so the flow reaches the call and the RET
        code = push(0) + bytes([0x28]) + struct.pack('>H', 15) + push(4004) + push(0x126) + call(3, 2) + bytes([2])
        with tempfile.TemporaryDirectory() as d:
            with open(os.path.join(d, '0007.bin'), 'wb') as f:
                f.write(a3_package(code))
            with open(os.path.join(d, '0008.bin'), 'wb') as f:
                f.write(b'not a container')
            scripts = list(K.a3_scripts(d))
        self.assertEqual([(s[0], s[2], s[3]) for s in scripts], [('0007', 0x40, 0)])
        flow = K.mv.decode_flow(scripts[0][1], 0x40)
        self.assertEqual(sum(L for (t, L, succ) in flow.values()), len(code))
        stats, n = K.call_stats(scripts)
        self.assertEqual(n, 1)
        self.assertEqual(stats[('cmd', 4004)]['ex'], K.collections.Counter({(0x126,): 1}))
        self.assertNotIn(('query', 0), stats)

    def test_script_header(self):
        # the cast and stage FUN_0028d7f0 [B03] reads (docs/formats/a3-scene-package.md 1): 4 actors' id and costume, the weapons, the stage
        head = struct.pack('<II', K.a3_parse.SCRIPT_MAGIC, 0x48) + '\u6b21'.encode('cp932').ljust(0x20, b'\0') + struct.pack('<I', 0x30)
        cast = bytes([35, 9, 2, 9, 1, 9, 0, 9, 36, 9, 1, 9, 0, 9, 0, 9]) + struct.pack('<4h', -1, 2, 3, -1) + struct.pack('<HH', 4, 0)
        d = K.a3_parse.parse_script(head + cast + bytes([2]))
        self.assertEqual((d['name'], d['header_size'], d['code_base'], d['code_len']), ('\u6b21', 0x48, 0x30, 1))
        self.assertEqual(d['actors'], [(35, 2, -1), (1, 0, 2), (36, 1, 3), (0, 0, -1)])
        self.assertEqual(d['stage'], 4)

    def test_event_entries_documented(self):
        self.assertEqual(M.CMDS[4004][1], 'SET_STAGE')
        self.assertEqual(M.CMDS[4010][1], 'SET_ACTOR')
        self.assertEqual(M.QUERIES[4001][1], 'EVENT_TIME_WINDOW')
        self.assertIn('| 4010 |', M.markdown_table({}))

    def test_event_commands_documented(self):
        # every id 4006 .. 4056 has a row except 4009 (no case in sc3_cmd_exec, no call); 4016 has no case but 7 a3 calls
        self.assertEqual([i for i in range(4006, 4057) if i != 4009 and i not in M.CMDS], [])
        # corrected 2026-11-21: 4023 writes the event block's word, 4050 the weapon's weight word, query 4005 reads 4024's word
        self.assertEqual((M.CMDS[4023][1], M.CMDS[4050][1], M.QUERIES[4005][1]), ('SET_EVENT_WORD', 'SET_WEAPON_WEIGHT', 'EVENT_COUNTER'))
        self.assertEqual({M.CMDS[i][0] for i in range(4006, 4057) if i in M.CMDS} - {'scene'}, {'combat'})  # 4022 only

    @unittest.skipUnless(os.environ.get('SC3_A3_DIR'), 'SC3_A3_DIR not set')
    def test_all_scenes_decode(self):
        n = 0
        stats, scenes = K.call_stats(K.a3_scripts(os.environ['SC3_A3_DIR']))
        for name, c0, start, _ in K.a3_scripts(os.environ['SC3_A3_DIR']):
            assert isinstance(start, int)
            flow = K.mv.decode_flow(c0, start)
            self.assertFalse([t for (t, L, succ) in flow.values() if t.startswith('???')], name)
            self.assertEqual(sum(L for (t, L, succ) in flow.values()), K.a3_parse.parse_script(c0)['code_len'], name)
            n += 1
        self.assertEqual((n, scenes), (90, 90))
        # two story scenes' casts: 0x40 Tira on stage 4, 0x41 Zasalamel on stage 2
        heads = {name: K.a3_parse.parse_script(c0) for name, c0, _, _ in K.a3_scripts(os.environ['SC3_A3_DIR'])}
        self.assertEqual([([a[0] for a in heads[n]['actors']].count(i), heads[n]['stage']) for n, i in (('0064', 0x23), ('0065', 0x24))],
                         [(1, 4), (1, 2)])
        self.assertEqual((stats[('cmd', 4004)]['uses'], stats[('cmd', 4010)]['uses']), (31, 31))
        self.assertEqual(stats[('query', 4001)]['uses'], 6438)
        # the a3 counts the command and query tables quote ("a3: N calls in M scenes", "N calls in M a3 scenes") are the
        # scripts', and no scene calls a command whose row says "no script uses it"
        for kind, table in (('cmd', M.CMDS), ('query', M.QUERIES)):
            for i, e in table.items():
                n = M.a3_count(e[3])
                if n:
                    s = stats[(kind, i)]
                    self.assertEqual((s['uses'], len(s['pk'])), n, (kind, i))
                if 'no script uses it' in e[3] or 'no a3 scene uses it' in e[3]:
                    self.assertNotIn((kind, i), stats, (kind, i))
        self.assertEqual(M.a3_count(M.QUERIES[27][3]), (18, 10))   # the language query: 18 calls in 10 scenes

    def test_uses_cell_carries_the_a3_count(self):
        # docs/formats/motion-commands.md 3: the uses column shows the a3 count the effect text quotes
        self.assertEqual(M.uses_cell(None, 'x; a3: 7 calls in 1 scene'), '- (a3: 7 in 1 scene)')
        self.assertEqual(M.uses_cell({'uses': 108, 'packages': 27}, 'x; a3: 126 calls in 37 scenes'), '108 (27), a3: 126 in 37 scenes')
        self.assertEqual(M.uses_cell(None, 'event scripts only: 31 calls in 21 a3 scenes'), '- (a3: 31 in 21 scenes)')
        self.assertEqual((M.uses_cell(None, 'no script uses it'), M.uses_cell({'uses': 8, 'packages': 1}, 'y')), ('-', '8 (1)'))
        self.assertIn('| 4006 | `FADE_OUT` |', M.markdown_table({}))
        self.assertIn('| - (a3: 114 in 38 scenes) |', M.markdown_table({}))
        # section 4: the queries' column is the uses alone, with the same a3 note
        self.assertEqual(M.uses_cell({'uses': 12, 'packages': 3}, 'x; a3: 18 calls in 10 scenes', '%(uses)d'), '12, a3: 18 in 10 scenes')
        mq = M.markdown_queries({8: {'uses': 470771, 'packages': 53}})
        self.assertIn('| C | 470771 |', mq)
        row = [r for r in mq.splitlines() if r.startswith('| 27 | 0x1b | `LANGUAGE_SET` |')]
        self.assertEqual(len(row), 1)
        self.assertTrue(row[0].endswith('| C | - (a3: 18 in 10 scenes) |'), row[0][-60:])


class FlagTests(unittest.TestCase):
    def test_flag_csv_columns(self):
        st = {('flag', 3): K.collections.Counter({'set': 2, 'bank2': 2}), ('value', 9): K.collections.Counter({'q_self': 1, 'bank0': 1})}
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, 'f.csv')
            K.write_flag_csv(st, p)
            with open(p, newline='') as f:
                rows = list(csv.DictReader(f))
        self.assertEqual(rows[0]['fighter_offset'], '0x2373')
        self.assertEqual(rows[0]['set'], '2')
        self.assertEqual(rows[1]['fighter_offset'], '0x2586')


class TableTests(unittest.TestCase):
    def test_entries_are_well_formed(self):
        for i, e in M.CMDS.items():
            self.assertEqual(len(e), 6, i)
            self.assertIn(e[4], ('C', 'L', 'H'), i)
            self.assertTrue(e[1].isupper() or '_' in e[1], i)

    def test_names_unique(self):
        names = [e[1] for e in M.CMDS.values()]
        self.assertEqual(len(names), len(set(names)))

    def test_csv_roundtrip(self):
        usage = {2: {'uses': 5, 'packages': 2, 'argc': {'2', '3'}, 'ex': '0,1'}, 99999: {'uses': 1, 'packages': 1, 'argc': {'0'}, 'ex': ''}}
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, 'o.csv')
            M.write_csv(usage, p)
            with open(p, 'rb') as f:
                self.assertNotIn(b'\r', f.read())          # docs/data/mscript_commands.csv is tracked with LF line ends
            with open(p, newline='') as f:
                rows = {int(r['id']): r for r in csv.DictReader(f)}
        self.assertEqual(rows[2]['name'], 'RAMP_PLAYER_WEIGHT')
        self.assertEqual(rows[2]['uses'], '5')
        self.assertEqual(rows[99999]['name'], '')        # undocumented id still listed

    def test_query_csv_roundtrip(self):
        usage = {27: {'uses': 0, 'packages': 0, 'argc': '', 'ex': ''}, 99999: {'uses': 1, 'packages': 1, 'argc': '0', 'ex': ''}}
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, 'q.csv')
            M.write_query_csv(usage, p)
            with open(p, 'rb') as f:
                self.assertNotIn(b'\r', f.read())          # docs/data/mscript_queries.csv is tracked with LF line ends
            with open(p, newline='') as f:
                rows = {int(r['id']): r for r in csv.DictReader(f)}
        self.assertEqual((rows[27]['name'], rows[27]['category']), ('LANGUAGE_SET', 'misc'))
        self.assertEqual(rows[99999]['name'], '')        # undocumented id still listed

    def test_corrected_names(self):
        # 07 section 6.5: command 2 ramps the players' weight, 21 their speed, 14 is the pose blend; query 58 the match point
        self.assertEqual(M.CMDS[2][1], 'RAMP_PLAYER_WEIGHT')
        self.assertEqual(M.CMDS[21][1], 'RAMP_PLAYER_SPEED')
        self.assertEqual(M.CMDS[14][1], 'POSE_BLEND')
        self.assertEqual(M.QUERIES[58][1], 'MATCH_POINT')

    def test_query_table_well_formed(self):
        for i, e in M.QUERIES.items():
            self.assertEqual(len(e), 5, i)
            self.assertIn(e[4], ('C', 'L', 'H'), i)
        names = [e[1] for e in M.QUERIES.values()]
        self.assertEqual(len(names), len(set(names)))

    def test_query_csv(self):
        usage = {11: {'uses': 7, 'packages': 3, 'argc': '2', 'ex': '5'}}
        with tempfile.TemporaryDirectory() as d:
            p = os.path.join(d, 'q.csv')
            M.write_query_csv(usage, p)
            with open(p, newline='') as f:
                rows = {int(r['id']): r for r in csv.DictReader(f)}
        self.assertEqual(rows[11]['name'], 'FLAG_SET')
        self.assertEqual(rows[11]['uses'], '7')

    def test_markdown_has_all_documented_ids(self):
        md = M.markdown_table({})
        for i in M.CMDS:
            self.assertIn('| %d |' % i, md)
        mq = M.markdown_queries({})
        for i in M.QUERIES:
            self.assertIn('| %d |' % i, mq)

    def test_markdown_keeps_an_unlisted_category(self):
        # regression: markdown_queries walked a fixed category list, so a query of another category (query 119 when it moved
        # from 'training' to 'rules') vanished from the doc
        saved = dict(M.QUERIES)
        try:
            M.QUERIES[9999] = ('new-category', 'NEW_QUERY', '-', 'test row', 'H')
            mq = M.markdown_queries({})
        finally:
            M.QUERIES.clear()
            M.QUERIES.update(saved)
        self.assertIn('### new-category', mq)
        self.assertIn('| 9999 |', mq)

    @unittest.skipUnless(os.environ.get('SC3_A5_DIR'), 'SC3_A5_DIR not set')
    def test_all_used_ids_documented(self):
        seen = set()
        for pk, c0, o, _ in K.kh11_scripts(os.environ['SC3_A5_DIR']):
            for n, argc, args in K.calls_with_args(c0, o):
                if n in K.CMD_NATIVES and args and args[0] is not None:
                    seen.add(args[0])
        self.assertEqual(sorted(seen - set(M.CMDS)), [])
        self.assertFalse({4004, 4010} & seen)          # the event commands: a3 scenes only

    @unittest.skipUnless(os.environ.get('SC3_A5_DIR'), 'SC3_A5_DIR not set')
    def test_common_pack_starts_no_mirrored_clip(self):
        # 07 6.5: a mirrored clip (bit 15) comes only from THROW_HOLD (26) -> FUN_001b5378 (sc3_motion_start's mirror argument)
        # or from a clip id a script hands FUN_001b5908 (START_SUB_CLIP 12, the event motions 4020 / 4027 n | 0x3000); the
        # select's previews run the common KH11 a5/0000 alone, whose 832 scripts hold none of the first two and 180 constant
        # bank-1 clips of 12, so no select clip is mirrored
        scripts = 0
        sub_clips = set()
        for pk, c0, o, _ in K.kh11_scripts(os.environ['SC3_A5_DIR']):
            if pk != '0000':
                continue
            scripts += 1
            for n, argc, args in K.calls_with_args(c0, o):
                if n not in K.CMD_NATIVES or not args:
                    continue
                self.assertIsNotNone(args[0])
                self.assertNotIn(args[0], (26, 4020, 4027), o)
                if args[0] == 12:
                    self.assertTrue(argc > 2 and args[2] is not None and 0 <= args[2] < 0x8000, (o, args))
                    sub_clips.add(args[2] >> 12)
        self.assertEqual((scripts, sub_clips), (832, {1}))

    @unittest.skipUnless(os.environ.get('SC3_A5_DIR'), 'SC3_A5_DIR not set')
    def test_all_used_queries_documented(self):
        seen = set()
        for pk, c0, o, _ in K.kh11_scripts(os.environ['SC3_A5_DIR']):
            for n, argc, args in K.calls_with_args(c0, o):
                if n in (0, 1) and args and args[0] is not None:
                    seen.add(args[0])
                elif n == 37:
                    seen.add(8)
        self.assertEqual(sorted(seen - set(M.QUERIES)), [])


class DriftTests(unittest.TestCase):
    """docs/data/mscript_commands.csv, mscript_queries.csv and motion-commands.md 3 / 4 are mscript_commands.py's output: the text
    is edited in CMDS / QUERIES and spread by `--refresh`."""

    def test_tracked_tables_match_the_generator(self):
        with tempfile.TemporaryDirectory() as d:
            for path, write, queries in ((CMD_CSV, M.write_csv, False), (QUERY_CSV, M.write_query_csv, True)):
                out = os.path.join(d, 'o.csv')
                write(M.table_usage(path, queries), out)
                with open(out, encoding='utf-8') as f, open(path, encoding='utf-8') as g:
                    self.assertEqual(differing_lines(f.read(), g.read()), [], path)

    def test_doc_tables_match_the_generator(self):
        with open(DOC, encoding='utf-8') as f:
            text = f.read()
        new = M.refresh_doc(text, M.table_usage(CMD_CSV), M.table_usage(QUERY_CSV, queries=True))
        self.assertEqual(differing_lines(new, text), [])

    def test_refresh_doc_keeps_the_prose(self):
        # both sections keep their heading and the prose before the tables; the tables are rebuilt
        text = ('# t\n\n## 3. Commands\n\nlead\n\n### x\n\nSTALE_CMD\n\n## 4. Queries\n\nintro\n\n### x\n\nSTALE_QUERY\n\n'
                '## 5. Notes\nkept\n')
        new = M.refresh_doc(text, {}, {})
        self.assertTrue(new.startswith('# t\n\n## 3. Commands\n\nlead\n\n### physics\n'), new[:60])
        self.assertIn('\n## 4. Queries\n\nintro\n\n### input\n', new)
        self.assertTrue(new.endswith('|\n\n## 5. Notes\nkept\n'), new[-60:])
        self.assertNotIn('STALE', new)
        self.assertEqual(M.refresh_doc(new, {}, {}), new)
        # sections without tables yet get them after their prose, one blank line apart
        bare = M.refresh_doc('# t\n## 3. C\n\nlead\n\n## 4. Q\n\n## 5. N\n', {}, {})
        self.assertTrue(bare.startswith('# t\n## 3. C\n\nlead\n\n### physics\n'), bare[:40])
        self.assertIn('|\n\n## 4. Q\n\n### input\n', bare)
        self.assertEqual(M.refresh_doc(bare, {}, {}), bare)

    def test_refresh_needs_three_paths(self):
        r = subprocess.run([sys.executable, '-I', os.path.join(ROOT, 'tools', 'mscript_commands.py'), '--refresh', CMD_CSV],
                           capture_output=True, text=True)
        self.assertNotEqual(r.returncode, 0)
        self.assertIn('usage:', r.stderr)
        self.assertNotIn('Traceback', r.stderr)

    def test_table_usage_reads_the_usage_columns(self):
        usage = M.table_usage(CMD_CSV)
        self.assertEqual(usage[2]['uses'] > 0, True)
        self.assertIsInstance(usage[2]['argc'], set)
        self.assertNotIn(4010, usage)                 # the event commands: a3 scenes only, no KH11 use
        self.assertIsInstance(M.table_usage(QUERY_CSV, queries=True)[8]['argc'], str)

    def test_cell_escapes_pipes(self):
        # the doc's cells read as the CSV does: `|` escaped, not turned into `/`
        self.assertEqual(M.cell('a | b'), 'a \\| b')
        self.assertIn('inertia Y = \\|Y\\| * 0.3', M.markdown_table({}))


if __name__ == '__main__':
    unittest.main()
