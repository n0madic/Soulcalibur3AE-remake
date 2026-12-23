#!/usr/bin/env python3
"""Ground-truth capture of a Legend bout's skills, battle rules and life rate (docs/04-content-tables.md 2.2.2 "The stats in a
bout") from a running PCSX2x6 (B03) via PINE (tools/pine_dump.py), for remake/tests/test_legend.gd (SC3_LEGEND_CAPTURE).

`capture` starts a Legend run with the driver of tools/legend_capture.py and writes the stats STR / DEX / VIT / LUC of the run's
record (0x540998 + 6) and of the generated opponent's (0x540a10 + 6) while the battle loads, so both sides get skills whatever
the table holds (`--human`, `--computer`).  Once the fight runs it reads what the game made of them: both skill masks (0x540a1c /
0x540a24), the battle rules' slots, masks, words and values (engine/battle_rules.gd's addresses less the data shift), each
fighter's control byte, life scales, maximum and start life and its ability block; then the frame 0x398f88, the phase 0x419728
and both lives, a record a frame, while the round lasts (the human on random pads; no life is written).

    python3 -I tools/legend_rules_capture.py capture --out work/captures/legend_rules1.json
    python3 -I tools/legend_rules_capture.py summary work/captures/legend_rules1.json
"""
from __future__ import annotations

import argparse
import json
import logging
import os
import random
import struct
import sys
import time
from typing import Any

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import legend_capture as L  # noqa: E402

log = logging.getLogger('legend_rules_capture')

RECORDS = (0x540998, 0x540a10)            # the run's record, the generated opponent's (40 bytes each)
R_STATS = 6                               # STR, DEX, VIT, LUC
MASKS = (0x540a1c, 0x540a24)
ON, SLOT_MASKS, RULE_BITS, VALUES = 0x41a1f4, 0x4659d0, 0x4659d4, 0x465cec   # B03 (A10 - 0x600)
SLOT_IDS, SLOT_SIDES, SLOT_VALUES = 0x467cf0, 0x467d18, 0x467d40
RULES, SLOTS, VALUES_SIDE = 99, 10, 0x400
F_CTL, F_ABILITY, ABILITY_SIZE = 0x22c6, 0x26ec, 0x50
F_WORDS = {'scale': 0x3a00, 'dscale': 0x3a04, 'maxl': 0x3a08, 'start': 0x3a10}
PHASE = 0x419728
PROFILE_LOAD, PROFILE_BOUT, FIGHT = 2, 1, 2


def rule_words(blk: bytes) -> dict[str, int]:
    """The rule words that are not 0: {"side:0xid": the bit}."""
    return {'%d:0x%x' % (side, i): w for side in range(2) for i in range(RULES)
            if (w := L.u32(blk, 4 * (side * RULES + i)))}


def static(read) -> dict[str, Any]:
    """The bout's set-up as the game left it (`read(addr, size)`)."""
    rules = rule_words(read(RULE_BITS, 8 * RULES))
    values = {}
    for key, bit in rules.items():
        side = int(key.split(':')[0])
        values[key] = L.f32(read(VALUES + 4 * (side * VALUES_SIDE + bit), 4))
    fighters = []
    for f in L.FIGHTERS:
        c: dict[str, Any] = {k: L.f32(read(f + o, 4)) for k, o in F_WORDS.items()}
        c['ctl'] = read(f + F_CTL, 1)[0]
        c['ability'] = read(L.u32(read(f + F_ABILITY, 4)), ABILITY_SIZE).hex()
        fighters.append(c)
    return dict(stats=[list(read(r + R_STATS, 4)) for r in RECORDS], masks=[L.u32(read(a, 4)) for a in MASKS], rules=rules,
                values=values, slot_ids=list(struct.unpack('<%di' % SLOTS, read(SLOT_IDS, 4 * SLOTS))),
                slot_sides=list(struct.unpack('<%di' % SLOTS, read(SLOT_SIDES, 4 * SLOTS))),
                slot_values=list(struct.unpack('<%df' % SLOTS, read(SLOT_VALUES, 4 * SLOTS))),
                slot_masks=L.u32(read(SLOT_MASKS, 4)), on=L.s32(read(ON, 4)), fighters=fighters)


class Driver(L.Driver):
    """A Legend run's first battle with the given stats."""

    def __init__(self, pine, stats: list[bytes]):
        super().__init__(pine)
        self.stats = stats

    def sample(self, part: str, with_run: bool = False) -> None:   # noqa: ARG002 (the base's signature): the joins' polls
        return None

    def write_stats(self) -> None:
        from pine_dump import WRITE8
        self.p.call(b''.join(bytes([WRITE8]) + struct.pack('<IB', r + R_STATS + i, v)
                             for r, s in zip(RECORDS, self.stats) for i, v in enumerate(s)))

    def frame(self) -> list | None:
        from swing_capture import Batch
        b = Batch()
        b.add('fr', L.FRAMES, 4)
        b.add('phase', PHASE, 4)
        for k, f in enumerate(L.FIGHTERS):
            b.add(k, f + L.F_LIFE, 4)
        b.add('fr2', L.FRAMES, 4)
        r = b.run(self.p)
        if r['fr'] != r['fr2']:
            return None
        return [L.u32(r['fr']), L.s32(r['phase']), L.f32(r[0]), L.f32(r[1])]

    def run(self, seconds: float) -> dict[str, Any]:
        self.start_run()
        t0 = time.time()
        cap: dict[str, Any] = {}
        frames: list = []
        rng = random.Random(1)
        polls = 0
        while time.time() - t0 < seconds:
            g = L.decode_g(self.read(L.G, L.G_SIZE))
            polls += 1
            self.free()
            if g[0] == PROFILE_LOAD and not cap:
                self.write_stats()
                self.pad(0)
            elif g[0] == PROFILE_BOUT and g[4] == FIGHT:
                if not cap:
                    cap = static(self.read)
                    log.info('battle %d: stats %s, masks %s', g[3], cap['stats'], [hex(m) for m in cap['masks']])
                if polls % L.MASH_POLLS == 0:
                    self.pad(rng.choice(L.MASH))
                fr = self.frame()
                if fr and (not frames or frames[-1][0] != fr[0]):
                    frames.append(fr)
            elif frames:
                break                                     # the round is over
            else:
                self.pad(0)
        if not cap:
            raise SystemExit('no Legend fight within %g s' % seconds)
        return dict(cap, frames=frames)


def summary(cap: dict[str, Any]) -> str:
    return 'stats %s, masks %s, %d rules, %d frames of the fight' % (
        cap['stats'], [hex(m) for m in cap['masks']], len(cap['rules']), len(cap['frames']))


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--human', type=lambda v: bytes(int(x) for x in v.split(',')), default=bytes([20, 1, 1, 200]))
    c.add_argument('--computer', type=lambda v: bytes(int(x) for x in v.split(',')), default=bytes([5, 10, 10, 1]))
    c.add_argument('--seconds', type=float, default=240.0, help='the time limit from the battle load on')
    c.add_argument('--out', required=True)
    m = sub.add_parser('summary')
    m.add_argument('capture')
    a = ap.parse_args(argv)
    logging.basicConfig(level=logging.INFO, format='%(message)s')
    if a.cmd == 'summary':
        with open(a.capture) as fh:
            log.info(summary(json.load(fh)))
        return 0
    p = L.connect()
    try:
        cap = Driver(p, [a.human, a.computer]).run(a.seconds)
    finally:
        p.close()
    with open(a.out, 'w') as fh:
        json.dump(cap, fh)
    log.info('%s -> %s', summary(cap), a.out)
    return 0


if __name__ == '__main__':
    sys.exit(main())
