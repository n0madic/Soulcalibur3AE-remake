#!/usr/bin/env python3
"""The tools close every file they open: no builtin open() outside a `with`.

    python3 -I -W error tools/test_closed_files.py

`open(path).read()` leaves the file to the garbage collector.  Under -W error the ResourceWarning it raises in a finalizer is
only printed and the run passes, and most of the tools' commands need game data no test has, so the source is checked
instead: an open() is a `with` item, entered into an ExitStack or closing(), or closed on the spot (`open(path, 'w').close()`
creates an empty file).  Read a whole file with pathlib's read_bytes / read_text, write one with write_bytes / write_text.
Image.open is not covered: Pillow closes a file after load() (convert() loads) and the tests' images come from memory.
"""
from __future__ import annotations

import ast
import glob
import os
import unittest

TOOLS = os.path.dirname(os.path.abspath(__file__))
CLOSERS = ('enter_context', 'closing')


def unclosed_opens(source: str) -> list[int]:
    """The lines of the builtin open() calls of `source` that nothing closes."""
    tree = ast.parse(source)
    parent = {child: node for node in ast.walk(tree) for child in ast.iter_child_nodes(node)}
    lines = []
    for node in ast.walk(tree):
        if not (isinstance(node, ast.Call) and isinstance(node.func, ast.Name) and node.func.id == 'open'):
            continue
        up = parent.get(node)
        if isinstance(up, ast.withitem):
            continue
        if isinstance(up, ast.Call) and getattr(up.func, 'attr', getattr(up.func, 'id', None)) in CLOSERS:
            continue
        if isinstance(up, ast.Attribute) and up.attr == 'close':
            continue
        lines.append(node.lineno)
    return sorted(lines)


class Rule(unittest.TestCase):
    def test_flags(self):
        cases = {
            "d = open(p, 'rb').read()": [1],
            "open(p, 'wb').write(d)": [1],
            "f = open(p)\nf.read()": [1],
            "self.f = open(p, 'rb')": [1],
            "out = open(p, 'w') if p else sys.stdout": [1],
            "x = 1\nparse(open(p, 'rb').read(0x800))": [2],
            "with open(a) as f, open(b).read() as g:\n    pass": [1],
        }
        for source, want in cases.items():
            with self.subTest(source=source):
                self.assertEqual(unclosed_opens(source), want)

    def test_accepts(self):
        cases = [
            "with open(p, 'rb') as f:\n    d = f.read()",
            "with open(a) as f, open(b, 'w') as g:\n    g.write(f.read())",
            "with contextlib.ExitStack() as s:\n    f = s.enter_context(open(p)) if p else sys.stdout",
            "with closing(open(p)) as f:\n    pass",
            "open(p, 'w').close()",
            "d = pathlib.Path(p).read_bytes()",
            "im = Image.open(p).convert('RGB')",
            "fd = os.open(p, os.O_RDONLY)",
        ]
        for source in cases:
            with self.subTest(source=source):
                self.assertEqual(unclosed_opens(source), [])


class Tools(unittest.TestCase):
    def test_every_open_is_closed(self):
        found = []
        for path in sorted(glob.glob(os.path.join(TOOLS, '*.py'))):
            with open(path, encoding='utf-8') as f:
                source = f.read()
            found += ['%s:%d' % (os.path.basename(path), line) for line in unclosed_opens(source)]
        self.assertEqual(found, [], 'an open() nothing closes: use `with`, or pathlib.Path(...).read_bytes() / write_bytes()')


if __name__ == '__main__':
    unittest.main()
