#!/usr/bin/env python3
"""Make the running game's fighters call the effect commands 5000 .. 5022, 6000 .. 6015, 6017, 6019 and 6025 .. 6027 all the time, for a capture of
effects the attract's bouts leave out (tools/sprite_capture.py commands --force): the constant arguments of the motion scripts' commands are rewritten in
both fighters' packs in RAM (B03, through PINE).

The calls are the packs' own (`command_calls`, every distinct call with constant arguments alone), so nothing of the scripts is
kept here.  A script is data (chunk 0 of the KH11 pack, fighter +0x4274), so no compiled code is written to.  A call that pushes n
constants takes the place of one or more whole calls in a straight run with n pushes and calls between them: the pushes keep their
size (3 bytes), a call between two becomes a push.
"""
from __future__ import annotations

import os
import struct
import sys
from collections.abc import Collection, Iterator
from typing import Any

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kh11_cmds as kh  # noqa: E402
from pine_dump import WRITE32  # noqa: E402
from swing_capture import BUILDS, read  # noqa: E402

mv = kh.mv
COMMANDS = frozenset((*range(5000, 5023), *range(6000, 6016), 6017, 6019, 6025, 6026, 6027))   # 5023 resets the skeleton's size: no
                                         # effect; the bouts call 6016, 6018 and 6022 on their own
F_PACK = 0x4274                          # the fighter's motion pack: its chunk 0
HEAD = 0x2000                            # the bytes that tell the packs apart
PUSH_OPS = (0x9, 0xb)                    # op and a big-endian s16
OP_CALL = 0x25                           # op, native, argument count: 3 bytes too
OP_MASK = 0x7f
MERGE_MAX = 6                            # whole calls one call may take the place of
EVERY = 8                                # one straight run of calls in so many is rewritten: with all of them the game hangs
BATCH = 2000                             # words a PINE message


def command_calls(a5_dir: str) -> list[tuple[int, ...]]:
    """Every distinct call of COMMANDS with constant arguments in the packs of `a5_dir`."""
    out = set()
    for _, c0, at, _ in kh.kh11_scripts(a5_dir):
        for _, native, _, args in kh.calls_at(c0, at):
            if native in kh.CMD_NATIVES and args and args[0] in COMMANDS and None not in args:
                out.add(tuple(args))
    return sorted(out)


def runs(code: bytes, start: int) -> Iterator[list[list[int]]]:
    """The straight runs of commands with constant arguments alone: per call its pushes' addresses, then its own."""
    flow, targets = kh.basic_blocks(code, start)
    run: list[list[int]] = []
    pushes: list[int] = []
    end = None
    for pc in sorted(flow):
        op = code[pc] & OP_MASK
        if pc in targets or pc != end:                      # a jump lands here, or code between was not reached
            if run:
                yield run
            run, pushes = [], []
        end = pc + flow[pc][1]
        if op in PUSH_OPS:
            pushes.append(pc)
        elif op == OP_CALL and code[pc + 1] in kh.CMD_NATIVES and 0 < code[pc + 2] == len(pushes):
            run.append([*pushes, pc])
            pushes = []
        else:
            if run:
                yield run
            run, pushes = [], []
    if run:
        yield run


def patched(c0: bytes, calls: list[tuple[int, ...]], every: int = EVERY) -> tuple[bytes, list[int]]:
    """(the pack's chunk 0 with the commands of one run in `every` replaced by `calls`, the least used first, how often each)."""
    pack, code = mv.Kh11(c0), bytearray(c0)
    used, done, count = [0] * len(calls), set(), 0
    by_size: dict[int, list[int]] = {}
    for i, c in enumerate(calls):
        by_size.setdefault(len(c), []).append(i)
    for motion in pack.all_ids():
        at = pack.script_off(motion)
        if not 0 <= at < len(c0) or at in done:
            continue
        done.add(at)
        for run in list(runs(c0, at)):
            count += 1
            if count % every:
                continue
            i = 0
            while i < len(run):
                best, size = None, -1
                for j in range(i, min(i + MERGE_MAX, len(run))):
                    size += len(run[j])
                    for k in by_size.get(size, []):
                        if best is None or used[k] < used[best[1]]:
                            best = (j, k)
                if best is None:
                    i += 1
                    continue
                j, k = best
                at_pcs = [pc for call in run[i:j + 1] for pc in call]
                for pc, word in zip(at_pcs, calls[k]):
                    code[pc] = c0[at_pcs[0]]
                    struct.pack_into('>h', code, pc + 1, word)
                code[at_pcs[-1] + 2] = len(calls[k])
                used[k] += 1
                i = j + 1
    return bytes(code), used


class Forcer:
    """Rewrites each pack the running game loads for its two fighters, once."""

    def __init__(self, a5_dir: str, commands: Collection[int] = (), calls: Collection[tuple[int, ...]] = (), every: int = EVERY) -> None:
        """Every call of the packs of `a5_dir`, or those of `commands` alone, or `calls` themselves; `every` as in `patched`."""
        self.calls = list(calls) or [c for c in command_calls(a5_dir) if not commands or c[0] in commands]
        self.every = every
        self.packs: dict[bytes, tuple[str, bytes]] = {}
        for name, path in kh.kh11_files(a5_dir):
            c0 = mv.load_c0(path)
            self.packs[c0[:HEAD]] = (name, c0)
        self.code: dict[str, bytes] = {}

    def step(self, pine: Any) -> list[str]:
        """The packs rewritten now."""
        out = []
        for f in BUILDS['B03']['fighters']:
            at = struct.unpack('<I', read(pine, f + F_PACK, 4))[0]
            if not at:
                continue
            name, c0 = self.packs.get(read(pine, at, HEAD), ('', b''))
            if not name:                                        # no pack, or one still loading
                continue
            if name not in self.code:
                self.code[name] = patched(c0, self.calls, self.every)[0]
            new = self.code[name]
            words = [i for i in range(0, len(c0) & ~3, 4) if new[i:i + 4] != c0[i:i + 4]]
            if not words or any(read(pine, at + i, 4) != c0[i:i + 4] for i in (words[-1], words[0])):
                continue                                          # rewritten already, or its end not loaded yet
            for a in range(0, len(words), BATCH):
                pine.call(b''.join(bytes([WRITE32]) + struct.pack('<I', at + i) + new[i:i + 4] for i in words[a:a + BATCH]))
            out.append(name)
        return out
