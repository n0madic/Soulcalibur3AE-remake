"""Run the Godot tests of remake/tests, several at a time, each in a Godot process and a user data dir of its own.

    python3 -I tools/godot_tests.py [--jobs N] [--godot <binary>] [--user-dirs <dir>] [--timeout <s>] [remake/tests/test_x.gd ...]

`make test-godot` runs it (TEST_JOBS=N there).  Every test is its own headless Godot process
(`--headless --path remake --script res://tests/<name>`) and fails on

  - a non-zero exit code,
  - a GDScript error, a shader the dummy renderer could not compile, or any error the engine or the port prints (a line
    with SCRIPT ERROR or SHADER ERROR, or one that starts with ERROR: or USER ERROR:): a parse error does not change Godot's
    exit code, and a run of 1188 errors from textures re-imported VRAM-compressed once passed,
  - objects or resources the test leaves at its exit (remake/README.md "Scripts that stay alive at exit"),
  - running past its time limit: a script error inside a coroutine leaves a test that never quits, which stalled the
    whole run.  The test is killed and what it printed until then shown.  `--timeout` (TEST_TIMEOUT=S of make) sets the
    seconds for every test, 0 none; the default is TIMEOUT, none for an opt-in full run (LONG_RUNS).

Each process gets an empty HOME (and XDG / APPDATA dirs inside it) of its own, so its user:// is a fresh dir: no test run
at the same time reads a file another one writes, and none reads or writes the player's own saves (operator.cfg,
rankings.bin, legend_table.bin: the arcade's start reads them) or a file an earlier run left there.
`--user-dirs` keeps those dirs, one per test, for a look at what each wrote; they are removed otherwise.

The tests' outputs come in the tests' sorted order, each whole and without Godot's banner and empty lines, whichever
finished first; after them every failure and a line with the wall time and the time the tests took together.  Every test
runs even after a failure.  The environment (SC3_* captures and assets) passes through to every test.
"""
from __future__ import annotations

import argparse
import concurrent.futures
import dataclasses
import glob
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PROJECT = os.path.join(ROOT, 'remake')
TEST_GLOB = os.path.join(PROJECT, 'tests', 'test_*.gd')
GODOT = os.environ.get('GODOT', '/Applications/Godot.app/Contents/MacOS/Godot')

ERRORS = re.compile(r'SCRIPT ERROR|SHADER ERROR|^(USER )?ERROR:', re.MULTILINE)
LEAKS = re.compile(r'leaked at exit|still in use at exit')
BANNER = 'Godot Engine'
SLOWEST = 5                              # the tests the summary names with their times
TIMEOUT = 600.0                          # the default time limit of a test, s
# the opt-in full runs, without a default limit while their variable is set (test_content's takes ~40 minutes)
LONG_RUNS = {'test_content.gd': 'SC3_CONTENT', 'test_enbu_demo.gd': 'SC3_ENBU_ALL'}


@dataclasses.dataclass
class Result:
    path: str            # the test's file, as given
    code: int | None     # Godot's exit code, None: killed at the time limit
    output: str          # stdout and stderr together
    seconds: float       # the run's wall time
    limit: float = 0.0   # the run's time limit, s; 0: none

    @property
    def problems(self) -> list[str]:
        if self.code is None:
            return ['timed out after %g s' % self.limit] + problems(0, self.output)
        return problems(self.code, self.output)


def problems(code: int, output: str) -> list[str]:
    """Why a test's run failed: its exit code, its errors, its leaks at exit; empty when it passed."""
    why = []
    if code != 0:
        why.append('exit code %d' % code)
    if ERRORS.search(output):
        why.append('errors')
    if LEAKS.search(output):
        why.append('leaks at exit')
    return why


def shown(output: str) -> str:
    """A test's output as the run prints it: without Godot's banner and the empty lines."""
    return ''.join(line + '\n' for line in output.splitlines() if line and not line.startswith(BANNER))


def user_env(home: str) -> dict[str, str]:
    """The environment of a test whose user data dir lives in `home` (macOS: HOME; Linux: the XDG dirs; Windows: APPDATA)."""
    env = dict(os.environ)
    env['HOME'] = home
    env['XDG_DATA_HOME'] = os.path.join(home, '.local', 'share')
    env['XDG_CONFIG_HOME'] = os.path.join(home, '.config')
    env['XDG_CACHE_HOME'] = os.path.join(home, '.cache')
    env['APPDATA'] = os.path.join(home, 'AppData')
    return env


def time_limit(path: str, given: float | None) -> float:
    """The seconds `path`'s run may take, 0: no limit.  A `given` limit (--timeout) holds for every test."""
    if given is not None:
        return given
    long_run = LONG_RUNS.get(os.path.basename(path))
    return 0.0 if long_run and os.environ.get(long_run) else TIMEOUT


def run_test(godot: str, path: str, home: str, limit: float = TIMEOUT) -> Result:
    """One test in its own headless Godot process, its user data dir under `home` (created here), killed after `limit`
    seconds (0: never)."""
    os.makedirs(home, exist_ok=True)
    start = time.monotonic()
    code: int | None = None
    try:
        proc = subprocess.run([godot, '--headless', '--path', PROJECT, '--script', 'res://tests/' + os.path.basename(path)],
                              cwd=ROOT, env=user_env(home), stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              stdin=subprocess.DEVNULL, check=False, timeout=limit or None)
        code, printed = proc.returncode, proc.stdout
    except subprocess.TimeoutExpired as e:          # run() killed the process and waited for it
        printed = e.stdout or b''
    output = printed.decode('utf-8', errors='replace')
    return Result(path, code, output, time.monotonic() - start, limit)


def default_jobs() -> int:
    """The tests run at a time by default: half the CPU cores.  The run's wall time is test_content's (90 s alone), which
    more jobs only slow down: on 14 cores (10 + 4) 117 tests took 146 s 4 at a time, 104 - 107 s 6 to 12, 109 - 120 s 14."""
    return max(1, (os.cpu_count() or 2) // 2)


def write_result(out, r: Result) -> None:
    """A test's block: its name, its output as shown, a line for each of its problems."""
    out.write('== %s\n%s' % (r.path, shown(r.output)))
    for why in r.problems:
        out.write('%s: %s\n' % (r.path, why))
    out.flush()


def run_all(godot: str, tests: list[str], jobs: int, user_dirs: str | None, out=None,
            timeout: float | None = None) -> list[Result]:
    """Every test of `tests`, `jobs` at a time; each output written to `out` in the list's order as soon as it and every
    test before it ended.  The user data dirs live in `user_dirs` (kept) or in a temporary dir (removed)."""
    out = sys.stdout if out is None else out
    parent = user_dirs or tempfile.mkdtemp(prefix='sc3-godot-tests-')
    results: dict[int, Result] = {}
    pool = concurrent.futures.ThreadPoolExecutor(max_workers=max(1, jobs))
    try:
        futures = {pool.submit(run_test, godot, t, os.path.join(parent, os.path.splitext(os.path.basename(t))[0]),
                               time_limit(t, timeout)): i for i, t in enumerate(tests)}
        printed = 0
        for done in concurrent.futures.as_completed(futures):
            results[futures[done]] = done.result()
            while printed in results:
                write_result(out, results[printed])
                printed += 1
    except BaseException:
        pool.shutdown(wait=False, cancel_futures=True)                  # Ctrl-C: no test starts after it
        raise
    finally:
        pool.shutdown(wait=True)
        if user_dirs is None:
            shutil.rmtree(parent, ignore_errors=True)
    return [results[i] for i in sorted(results)]


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=(__doc__ or '').split('\n')[0])
    ap.add_argument('tests', nargs='*', help='test files (default: every remake/tests/test_*.gd)')
    ap.add_argument('-j', '--jobs', type=int, default=0, help='tests at a time (default: half the CPU cores, %d)' % default_jobs())
    ap.add_argument('--godot', default=GODOT, help='the Godot binary (default: $GODOT or %s)' % GODOT)
    ap.add_argument('--user-dirs', help='keep each test\'s user data dir in <dir>/<test name>')
    ap.add_argument('--timeout', type=float, help='seconds a test may run before it is killed, 0: no limit '
                    '(default: %g, none for an opt-in full run)' % TIMEOUT)
    args = ap.parse_args(argv)
    tests = args.tests or sorted(os.path.relpath(p, ROOT) for p in glob.glob(TEST_GLOB))
    if not tests:
        sys.stderr.write('no tests in %s\n' % TEST_GLOB)
        return 2
    if args.user_dirs:
        os.makedirs(args.user_dirs, exist_ok=True)
    jobs = args.jobs or default_jobs()
    start = time.monotonic()
    results = run_all(args.godot, tests, jobs, args.user_dirs and os.path.abspath(args.user_dirs), timeout=args.timeout)
    failed = [r for r in results if r.problems]
    for r in failed:
        sys.stdout.write('FAILED %s: %s\n' % (r.path, ', '.join(r.problems)))
    if any(r.code is None for r in results):
        sys.stdout.write('a test over its time limit: TEST_TIMEOUT=<seconds> make test-godot (--timeout) sets it, '
                         '0 removes it\n')
    slowest = sorted(results, key=lambda r: -r.seconds)[:SLOWEST]
    sys.stdout.write('slowest: %s\n' % ', '.join('%s %.1f s' % (os.path.basename(r.path), r.seconds) for r in slowest))
    sys.stdout.write('%d tests, %d failed: %.1f s, %.1f s in the tests (%d at a time)\n' % (
        len(results), len(failed), time.monotonic() - start, sum(r.seconds for r in results), jobs))
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main())
