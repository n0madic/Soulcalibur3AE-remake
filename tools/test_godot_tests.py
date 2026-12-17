"""Tests of tools/godot_tests.py (`make test-godot`'s runner) on a fake Godot binary.

    python3 -I -W error tools/test_godot_tests.py

The fake binary acts by the test's name: it exits non-zero, prints an engine or script error, a leak at exit, passes
after a while or never ends; each run writes a file into its user data dir.  The runner fails exactly the runs make
test-godot failed before it ran them at the same time, and a run past its time limit, which it kills; it prints the
outputs in the tests' order whichever ended first, and gives every run a user data dir of its own.
"""
from __future__ import annotations

import contextlib
import io
import os
import stat
import sys
import tempfile
import time
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import godot_tests  # noqa: E402

FAKE = '''#!{python} -I
import os, sys, time
name = os.path.basename(sys.argv[sys.argv.index('--script') + 1])
home = os.environ['HOME']
with open(os.path.join(home, 'written.txt'), 'w') as f:      # as a test writes into user://
    f.write(name)
print('Godot Engine v4.7.2.stable.official - https://godotengine.org')
print('')
print('HOME=' + home)
if name == 'test_a_slow.gd':
    time.sleep(0.5)
if name == 'test_hang.gd':                                    # a coroutine's script error: the test never quits
    print('SCRIPT ERROR: Invalid access', flush=True)
    time.sleep(60)
out = {{
    'test_exit.gd': ('FAILED (1)', 1),
    'test_error.gd': ('ERROR: Condition "x" is true.', 0),
    'test_user_error.gd': ('USER ERROR: no sheet', 0),
    'test_script_error.gd': ('SCRIPT ERROR: Parse Error: Identifier "x" not declared.', 0),
    'test_shader_error.gd': ('SHADER ERROR: Unknown identifier', 0),
    'test_leak.gd': ('WARNING: ObjectDB instances leaked at exit (run with --verbose for details).', 0),
    'test_in_use.gd': ('ERROR: 2 resources still in use at exit.', 0),
}}.get(name, ('a line saying ERROR: in its middle\\nOK', 0))
print(out[0])
sys.exit(out[1])
'''


class Problems(unittest.TestCase):
    def test_rules(self):
        cases = [
            (0, 'OK\n', []),
            (1, 'FAILED (2)\n', ['exit code 1']),
            (0, 'ERROR: Condition "p" is true.\n', ['errors']),
            (0, 'USER ERROR: x\n', ['errors']),
            (0, 'at: SCRIPT ERROR: Parse Error\n', ['errors']),
            (0, 'SHADER ERROR: x\n', ['errors']),
            (0, 'the word ERROR: mid-line\n', []),
            (0, 'WARNING: ObjectDB instances leaked at exit\n', ['leaks at exit']),
            (0, 'ERROR: 1 RID allocations of type X were leaked at exit.\n', ['errors', 'leaks at exit']),
            (0, 'ERROR: 3 resources still in use at exit.\n', ['errors', 'leaks at exit']),
            (134, 'ERROR: crash\n', ['exit code 134', 'errors']),
        ]
        for code, out, want in cases:
            with self.subTest(out=out):
                self.assertEqual(godot_tests.problems(code, out), want)

    def test_shown(self):
        self.assertEqual(godot_tests.shown('Godot Engine v4.7\n\nOK\n\n  indented\n'), 'OK\n  indented\n')


class Runner(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.godot = os.path.join(self.tmp.name, 'godot')
        with open(self.godot, 'w') as f:
            f.write(FAKE.format(python=sys.executable))
        os.chmod(self.godot, os.stat(self.godot).st_mode | stat.S_IXUSR)
        self.real_home = os.environ.get('HOME')

    def tearDown(self):
        self.tmp.cleanup()

    def run_main(self, tests: list[str], *args: str) -> tuple[int, str]:
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = godot_tests.main(['--godot', self.godot, *args, *tests])
        return code, out.getvalue()

    def test_passes(self):
        code, out = self.run_main(['remake/tests/test_a_slow.gd', 'remake/tests/test_ok.gd'], '--jobs', '2')
        self.assertEqual(code, 0, out)
        self.assertNotIn('Godot Engine', out)
        self.assertRegex(out, r'\nslowest: test_a_slow.gd [0-9.]+ s, test_ok.gd [0-9.]+ s\n'
                              r'2 tests, 0 failed: [0-9.]+ s, [0-9.]+ s in the tests \(2 at a time\)\n$')
        # the slow first test ended last, its block still comes first
        self.assertLess(out.index('== remake/tests/test_a_slow.gd'), out.index('== remake/tests/test_ok.gd'))

    def test_failures(self):
        bad = ['test_exit.gd', 'test_error.gd', 'test_user_error.gd', 'test_script_error.gd', 'test_shader_error.gd',
               'test_leak.gd', 'test_in_use.gd']
        tests = ['remake/tests/' + t for t in ['test_ok.gd'] + bad]
        code, out = self.run_main(tests, '--jobs', '3')
        self.assertEqual(code, 1, out)
        for t in bad:
            self.assertIn('FAILED remake/tests/%s: ' % t, out)
        self.assertNotIn('FAILED remake/tests/test_ok.gd', out)
        self.assertIn('remake/tests/test_exit.gd: exit code 1\n', out)
        self.assertIn('remake/tests/test_leak.gd: leaks at exit\n', out)
        self.assertIn('remake/tests/test_in_use.gd: errors\nremake/tests/test_in_use.gd: leaks at exit\n', out)
        self.assertIn('8 tests, 7 failed', out)
        # every test ran (none stops the others), in order
        blocks = [line[3:] for line in out.splitlines() if line.startswith('== ')]
        self.assertEqual(blocks, tests)

    def test_one_at_a_time(self):
        code, out = self.run_main(['remake/tests/test_ok.gd', 'remake/tests/test_exit.gd'], '--jobs', '1')
        self.assertEqual(code, 1, out)
        self.assertIn('(1 at a time)', out)

    def test_user_dirs(self):
        keep = os.path.join(self.tmp.name, 'dirs')
        tests = ['remake/tests/test_ok.gd', 'remake/tests/test_a_slow.gd', 'remake/tests/test_error.gd']
        code, out = self.run_main(tests, '--jobs', '3', '--user-dirs', keep)
        self.assertEqual(code, 1, out)
        homes = [line[5:] for line in out.splitlines() if line.startswith('HOME=')]
        self.assertEqual(homes, [os.path.join(keep, n) for n in ['test_ok', 'test_a_slow', 'test_error']])
        for h, t in zip(homes, tests):
            with open(os.path.join(h, 'written.txt')) as f:
                self.assertEqual(f.read(), os.path.basename(t))
        self.assertEqual(os.environ.get('HOME'), self.real_home)

    def test_dirs_removed(self):
        code, out = self.run_main(['remake/tests/test_ok.gd'])
        self.assertEqual(code, 0, out)
        home = [line[5:] for line in out.splitlines() if line.startswith('HOME=')][0]
        self.assertTrue(os.path.basename(os.path.dirname(home)).startswith('sc3-godot-tests-'), home)
        self.assertNotEqual(home, self.real_home)
        self.assertFalse(os.path.exists(os.path.dirname(home)))

    def test_timeout(self):
        tests = ['remake/tests/' + t for t in ['test_ok.gd', 'test_hang.gd', 'test_exit.gd']]
        start = time.monotonic()
        code, out = self.run_main(tests, '--jobs', '1', '--timeout', '3')
        self.assertLess(time.monotonic() - start, 30)           # killed, not waited for: it sleeps 60 s
        self.assertEqual(code, 1, out)
        # what it printed until then is shown, its errors counted besides the limit, the kill's exit code is not
        self.assertIn('SCRIPT ERROR: Invalid access\nremake/tests/test_hang.gd: timed out after 3 s\n'
                      'remake/tests/test_hang.gd: errors\n== remake/tests/test_exit.gd\n', out)
        self.assertIn('FAILED remake/tests/test_hang.gd: timed out after 3 s, errors\n', out)
        self.assertIn('TEST_TIMEOUT=', out)
        self.assertIn('3 tests, 2 failed', out)                 # the test after the hung one ran
        home = [line[5:] for line in out.splitlines() if line.startswith('HOME=')][1]
        self.assertFalse(os.path.exists(os.path.dirname(home)))

    def test_within_limit(self):
        for limit in ['30', '0']:                               # 0: no limit
            with self.subTest(limit=limit):
                code, out = self.run_main(['remake/tests/test_a_slow.gd'], '--timeout', limit)
                self.assertEqual(code, 0, out)
                self.assertNotIn('TEST_TIMEOUT', out)

    def test_time_limit(self):
        with mock.patch.dict(os.environ):
            os.environ.pop('SC3_CONTENT', None)
            self.assertEqual(godot_tests.time_limit('remake/tests/test_content.gd', None), godot_tests.TIMEOUT)
            os.environ['SC3_CONTENT'] = '1'
            self.assertEqual(godot_tests.time_limit('remake/tests/test_content.gd', None), 0)
            self.assertEqual(godot_tests.time_limit('remake/tests/test_swing.gd', None), godot_tests.TIMEOUT)
            self.assertEqual(godot_tests.time_limit('remake/tests/test_content.gd', 900.0), 900)
            os.environ['SC3_ENBU_ALL'] = '1'
            self.assertEqual(godot_tests.time_limit('remake/tests/test_enbu_demo.gd', None), 0)

    def test_env(self):
        env = godot_tests.user_env('/x/home')
        self.assertEqual(env['HOME'], '/x/home')
        for k in ['XDG_DATA_HOME', 'XDG_CONFIG_HOME', 'XDG_CACHE_HOME', 'APPDATA']:
            self.assertTrue(env[k].startswith('/x/home/'), k)
        self.assertEqual(env.get('PATH'), os.environ.get('PATH'))


if __name__ == '__main__':
    unittest.main()
