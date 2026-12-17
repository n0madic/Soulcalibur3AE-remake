#!/usr/bin/env python3
"""The hit log of a motion capture (tools/motion_capture.py; docs/09-hit-resolution-and-stun.md 9.1): one event per frame and
fighter whose 2ND task applied a hit type (+0x3acc, written by FUN_001dacc0 and cleared by the next frame's contact pass) or
whose life +0x3a0c changed since the frame before.  An event holds the fields FIELDS read at the end of the tick, the same ones
remake/engine/hit_log.gd records from the port's bout (keep the two tables equal).

A capture set holds several rounds; each counts its frames (the fighters' task counter +0x4388) from 1, so an event is keyed by
(set, round, frame, side).  A life change is only an event when the frame before was captured (the capture drops frames).

    python3 -I tools/hit_log.py summary work/captures/motion_world2.json
    python3 -I tools/hit_log.py list work/captures/motion_world2.json [--set N] [--round N]
"""
import argparse
import json
import os
import struct
import sys
from collections import Counter

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from motion_capture import expand, unpack  # noqa: E402

# name, fighter offset, struct format (docs/09 sections 3 - 7)
FIELDS = [
    ('type', 0x3acc, 'i'),        # the applied hit type (section 5)
    ('contact', 0x3ac8, 'i'),     # the contact pass's result
    ('record', 0x3b50, 'I'),      # the attacker's attack record (address)
    ('hit_side', 0x3b4c, 'i'),    # the hit side 0 front, 1 right, 2 left, 3 back
    ('cls', 0x3a68, 'i'),         # the hit-strength class at the hit (section 4)
    ('ratio', 0x3a70, 'f'),       # the damage ratio
    ('pool0', 0x3a20, 'f'),       # the damage pools
    ('pool1', 0x3a24, 'f'),
    ('pool2', 0x3a28, 'f'),
    ('life', 0x3a0c, 'f'),
    ('stun', 0x3a48, 'f'),        # the stun clock and its previous value (section 3)
    ('stun_prev', 0x3a4c, 'f'),
    ('hits', 0x3a58, 'i'),        # the hits since the last neutral state
    ('combo', 0x3a5c, 'i'),       # the juggle / combo counter
    ('value9', 0x2586, 'H'),      # the reaction state selector (section 5.2)
    ('motion0', 0x0a, 'H'),       # the channels' motion ids
    ('motion1', 0x412, 'H'),
    ('kb_x', 0x3ab0, 'f'),        # the knockback (section 6)
    ('kb_y', 0x3ab4, 'f'),
    ('kb_z', 0x3ab8, 'f'),
]
TYPE_NAMES = {1: 'guard', 2: 'forced recover', 4: 'hit', 5: 'heavy hit', 6: 'combo hit', 7: 'down hit', 8: 'clash', 9: 'trade',
              0xa: 'impact clash', 0xb: 'just impact', 0xc: 'guard impact', 0xd: 'ground bounce', 0xe: 'state hit',
              0xf: 'throw', 0x12: 'special impact'}
F_COUNTER = 0x4388


def entry(f):
    """The fields of a fighter object `f` (bytes, offset 0 = the fighter)."""
    return {n: struct.unpack_from('<' + t, f, o)[0] for n, o, t in FIELDS}


def is_event(e, life_before):
    return e['type'] != 0 or (life_before is not None and e['life'] != life_before)


def rounds(cap):
    """[(set, round, [frames in capture order])]: a round starts where the counter does not go up."""
    out, cur = [], {}
    for fr in cap['frames']:
        s = fr['set']
        if s not in cur or fr['counter'] <= cur[s][2][-1]['counter']:
            cur[s] = (s, sum(1 for x in out if x[0] == s), [])
            out.append(cur[s])
        cur[s][2].append(fr)
    return out


def missing(ranges):
    """The FIELDS that the fighter ranges of a capture do not cover."""
    return [n for n, o, t in FIELDS if not any(lo <= o and o + struct.calcsize('<' + t) <= hi for lo, hi in ranges)]


def events(cap):
    """Every event of the capture: dicts of set, round, frame, side and FIELDS."""
    out = []
    ranges = cap['fighter_ranges']
    if missing(ranges):
        raise ValueError('the capture holds no %s (fighter ranges %s)' % (', '.join(missing(ranges)), ranges))
    for s, r, frames in rounds(cap):
        prev = None
        for fr in frames:
            es = [entry(expand(unpack(fr[k]), ranges)) for k in ('p1', 'p2')]
            for side, e in enumerate(es):
                before = prev[1][side]['life'] if prev is not None and prev[0] == fr['counter'] - 1 else None
                if is_event(e, before):
                    out.append(dict(set=s, round=r, frame=fr['counter'], side=side, **e))
            prev = (fr['counter'], es)
    return out


def type_name(t):
    return TYPE_NAMES.get(t, 'none' if t == 0 else 'type %#x' % t)


def summary(cap):
    ev = events(cap)
    by_set = {}
    for e in ev:
        by_set.setdefault(e['set'], Counter())[type_name(e['type']) if e['type'] else 'life only'] += 1
    print('%d events in %d frames' % (len(ev), len(cap['frames'])))
    for s in sorted(by_set):
        print('set %d: %s' % (s, ', '.join('%s %d' % kv for kv in sorted(by_set[s].items()))))
    return ev


def show(e):
    return ('set %d round %d frame %d P%d %s: contact %d hit side %d class %d ratio %.3f pools %.2f / %.2f / %.2f life %.2f stun %.1f '
            '(%.1f) hits %d combo %d value9 %#x motions %#x / %#x knockback (%.4f, %.4f, %.4f) record %#x') % (
        e['set'], e['round'], e['frame'], e['side'] + 1, type_name(e['type']), e['contact'], e['hit_side'], e['cls'], e['ratio'],
        e['pool0'], e['pool1'], e['pool2'], e['life'], e['stun'], e['stun_prev'], e['hits'], e['combo'], e['value9'],
        e['motion0'], e['motion1'], e['kb_x'], e['kb_y'], e['kb_z'], e['record'])


def main(argv):
    ap = argparse.ArgumentParser(description=(__doc__ or '').split('\n')[0])
    sub = ap.add_subparsers(dest='cmd', required=True)
    s = sub.add_parser('summary', help='events per set by hit type')
    s.add_argument('path')
    lst = sub.add_parser('list', help='every event')
    lst.add_argument('path')
    lst.add_argument('--set', type=int)
    lst.add_argument('--round', type=int)
    a = ap.parse_args(argv[1:])
    with open(a.path) as f:
        cap = json.load(f)
    if a.cmd == 'summary':
        summary(cap)
        return 0
    for e in events(cap):
        if (a.set is None or e['set'] == a.set) and (a.round is None or e['round'] == a.round):
            print(show(e))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
