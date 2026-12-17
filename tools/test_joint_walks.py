#!/usr/bin/env python3
"""Unit tests for tools/joint_walks.py.  Synthetic packs and bytes and the style tables against remake/engine/weapon_table.gd
always; with SC3_A5_DIR=<dir with a5 NNNN.bin> the real packages: Ivy's and Night Terror's clips in a bout and on the VS screen
walk through no weapon joint, with SC3_A2_DIR=<dir with a2 NNNN.bin> too Ivy's in the character select and with
SC3_A3_DIR=<dir with a3 NNNN.bin> those of the Standard ending, whichever way an empty clip slot reads; with all three every
wearer's clips walk no joint its weapons draw where the arcade shows it (formats/animation.md 2.2 "Walks through the weapon
joints").

    python3 -I tools/test_joint_walks.py
"""
import os
import re
import struct
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import joint_walks as J  # noqa: E402

IVY, NT, OLCADAN = 0xb, 0x27, 0x25
TAKI, INFERNO, LI_LONG = 0x3, 0x13, 0x1e
ENGINE = os.path.join(HERE, '..', 'remake', 'engine')
A5 = os.environ.get('SC3_A5_DIR')
A3 = os.environ.get('SC3_A3_DIR')
A2 = os.environ.get('SC3_A2_DIR')


def clip(parents, pad=0):
    """A clip of only its 28-byte header (frames 1, the nine parent bytes at +0x12), padded."""
    return struct.pack('<HHIII', 1, 2, 0, 0, 0) + struct.pack('<H', 0) + struct.pack('<9b', *parents) + bytes(1 + pad)


def pack(offsets, data):
    head = struct.pack('<II', len(offsets), 0) + struct.pack('<%dI' % len(offsets), *offsets)
    return head + bytes(-len(head) % 8) + data


def gd_const(path, name):
    """The text of `const <name> := ...` up to its closing bracket in a GDScript file."""
    with open(path) as f:
        src = f.read()
    m = re.search(r'^const %s := ([\[{])' % name, src, re.M)
    if m is None:
        raise ValueError('no const %s in %s' % (name, path))
    end = src.index({'[': ']', '{': '}'}[m.group(1)], m.end())     # no nested bracket of the same kind
    return src[m.end():end]


class WalkTests(unittest.TestCase):
    T = J.style_tables(IVY)[0]
    LAYER = list(T)

    def test_own_chain_bytes_walk_nothing(self):
        self.assertEqual(J.walk_steps(list(self.T), self.T, self.LAYER), 0)
        self.assertEqual(J.walk_steps([-3] * 9, self.T, self.LAYER), 0)     # the layer's bytes, equal to the table
        self.assertEqual(J.walk_steps(None, self.T, self.LAYER), 0)

    def test_a_joint_byte_off_the_table_walks(self):
        b = list(self.T)
        b[2] = 0x17                     # buki_3 on buki_1: up from 0x17 to te_r, and the table slot's own walk from t[t[2] - 23]
        self.assertEqual(sorted(J.walks_of(b, self.T, self.LAYER)), [(2, 1), (2, 1)])
        self.assertEqual(J.walk_steps(b, self.T, self.LAYER), 1)
        layer = list(self.LAYER)
        layer[2] = 0x17                 # the same byte from the weapon layer (-2 / -3)
        self.assertEqual(J.walk_steps([-2] * 9, self.T, layer), 1)

    def test_the_longest_walk_counts_on_the_slots_asked(self):
        b = list(self.T)
        b[3] = 0x18                     # buki_4 on buki_2: up 0x18 -> 0x17 -> te_r, two joints; its table walk from 0x18 too
        self.assertEqual(J.walk_steps(b, self.T, self.LAYER), 2)
        self.assertEqual(J.walk_steps(b, self.T, self.LAYER, slots={23, 24, 26}), 2)
        self.assertEqual(J.walk_steps(b, self.T, self.LAYER, slots={23, 24, 25}), 0)    # buki_4 drawn by no weapon

    def test_style_tables(self):
        self.assertEqual(J.style_tables(NT), [(0xd, 3, 0x18, 0x19, 3, 0x1b, 0x1c, 1, 1)])
        self.assertEqual(J.style_tables(OLCADAN), [(9, 0xe) + (1,) * 7])                 # the switch's default
        self.assertEqual(J.style_tables(0x11), [(9, 0xe) + (1,) * 7, (0xd, 0xe) + (1,) * 7])   # flag 0x40 set, clear
        self.assertEqual(J.style_tables(0x1c), [(8, 0xc) + (1,) * 7])

    def test_styles_equal_the_port(self):
        # the port's switch (WeaponTable.STYLES, HAND_STYLES) and this tool's are one table
        path = os.path.join(ENGINE, 'weapon_table.gd')
        names = {n: str(v) for n, v in (('RIGHT', J.RIGHT), ('LEFT', J.LEFT), ('HIP', J.HIP), ('ROOT', J.ROOT))}
        body = re.sub(r'\b(RIGHT|LEFT|HIP|ROOT)\b', lambda m: names[m.group(1)], gd_const(path, 'STYLES'))
        port = {int(k, 0): tuple(int(x, 0) for x in v.split(','))
                for k, v in re.findall(r'(0x[0-9a-f]+|\d+): \[([^\]]*)\]', body)}
        self.assertEqual(port, J.STYLES)
        hands = tuple(int(x, 0) for x in gd_const(path, 'HAND_STYLES').split(','))
        self.assertEqual(hands, J.HAND_STYLES)
        default = re.sub(r'\b(RIGHT|LEFT|HIP|ROOT)\b', lambda m: names[m.group(1)], gd_const(path, 'DEFAULT'))
        self.assertEqual(tuple(int(x, 0) for x in default.split(',')), J.DEFAULT_STYLE)

    def test_body_bytes_off_the_table_walk_nothing(self):
        b = list(self.T)
        b[1] = 9                        # buki_2 in te_r: re-expressed, but through no joint
        self.assertEqual(J.walk_steps(b, self.T, self.LAYER), 0)

    def test_random_pool_equals_the_port(self):
        pool = gd_const(os.path.join(ENGINE, 'roster.gd'), 'RANDOM_POOL')
        self.assertEqual(tuple(int(x, 0) for x in pool.split(',')), J.RANDOM_POOL)

    def test_resolve_plays_clip_0_past_the_pack(self):
        banks = {0: ['a', 'b'], 4: ['c']}
        self.assertEqual(J.resolve(0x0001, banks), (banks[0], 1))
        self.assertEqual(J.resolve(0x0005, banks), (banks[0], 0))
        self.assertEqual(J.resolve(0x4000, banks), (banks[4], 0))
        self.assertIsNone(J.resolve(0x8000, banks))

    def test_pack_parents_reads_an_empty_slot_both_ways(self):
        a, b = clip(range(9), pad=4), clip([-3] * 9)            # 32 + 28 bytes: clip 0 empty, at clip 1's offset
        p = pack([24, 24, 56], a + b)
        self.assertEqual(J.pack_parents(p), [list(range(9)), list(range(9)), [-3] * 9])
        self.assertEqual(J.pack_parents(p, alias_empty=False), [None, list(range(9)), [-3] * 9])


_DATA = {}


def data(alias):
    if alias not in _DATA:
        _DATA[alias] = J.Data(A5, A3, A2, alias_empty=alias)
    return _DATA[alias]


@unittest.skipUnless(A5, 'SC3_A5_DIR not set')
class DataTests(unittest.TestCase):
    def test_clip_starts_are_constant(self):
        # every START_SUB_CLIP / THROW_HOLD of the 81,628 scripts has constant arguments, no SCHEDULE carries one and no script
        # starts an event motion (4020 / 4027 are the a3 scenes'): the clip sets below are complete
        self.assertEqual(dict(J.clip_calls(A5)), {('const', 12): 918, ('const', 26): 339})

    def test_wearers_and_their_joints(self):
        d = data(True)
        self.assertEqual(len(d.wearers), 29)                # the 27 main KH11s' ids and the two bosses
        self.assertEqual((d.wearers[IVY], d.wearers[NT], d.wearers[0x11], d.wearers[0x26], d.wearers[0x24]),
                         (625, 635, 635, 656, 656))
        joints = {fid: sorted(d.joints(fid)) for fid in list(d.wearers) + [OLCADAN]}
        self.assertEqual(joints[IVY], list(range(23, 32)))   # the whip's nine links
        self.assertEqual(joints[NT], list(range(23, 30)))    # the sword and the wing links
        self.assertEqual((joints[TAKI], joints[LI_LONG], joints[0x22]), (list(range(23, 27)), list(range(23, 27)),
                                                                          [23, 24, 25]))
        self.assertEqual(joints[OLCADAN], [23])
        self.assertEqual(sum(len(j) > 2 for j in joints.values()), 5)

    def test_bouts_walk_no_joint(self):
        for alias in (True, False):
            for fid in (IVY, NT):
                cl = data(alias).bout_clips(fid)
                kinds = {s.split()[0] for s, _, _ in cl}
                self.assertEqual(kinds, {'record', 'START_SUB_CLIP', 'THROW_HOLD'}, (alias, fid))
                self.assertEqual(J.Data.unresolved(cl), [], (alias, fid))
                self.assertEqual(data(alias).walks(fid, cl), {}, (alias, fid))

    def test_common_kh11_is_one_table(self):
        # a5/0000 and a5/0001 hold the same KH11 (chunk 0), the one the select and the VS screen run
        self.assertEqual(data(True).kh11[0].d, data(True).kh11[1].d)

    def _previews(self, scene, fids):
        # the common KH11's per-fighter sub clips sit behind RESOURCE_ID_IS: Ivy's (11) is 992, which walks nothing under her
        # table, 1006 (17) and 1023 (30 / 81) would; none of the clips that would walk Night Terror's wings (992, 1023, 1024:
        # 11, 30 / 81, 75) is his (39)
        others = {IVY: {0x13ee, 0x13ff}, NT: {0x13e0, 0x13ff, 0x1400}}
        for alias in (True, False):
            d = data(alias)
            for fid in fids:
                cl = d.preview_clips(fid, scene)
                self.assertEqual(J.Data.unresolved(cl), [], (scene, alias, fid))
                self.assertEqual(d.walks(fid, cl), {}, (scene, alias, fid))
                open_ = d.walks(fid, d.preview_clips(fid, scene, decided=False))
                self.assertEqual({c for _, c in open_}, others[fid], (scene, alias, fid))

    def test_vs_screen_walks_only_behind_other_resource_ids(self):
        # the battle load's VS poses (bank 2 the common pack): both wearers, Night Terror before the last Standard battle
        self._previews('vs', (IVY, NT))

    @unittest.skipUnless(A2, 'SC3_A2_DIR not set')
    def test_select_walks_only_behind_other_resource_ids(self):
        # the select (bank 2 a2/0037's MOTION pack): Ivy alone, Night Terror is on no cell
        self._previews('select', (IVY,))

    @unittest.skipUnless(A3, 'SC3_A3_DIR not set')
    def test_ending_walks_no_joint(self):
        # the chain picks the scene's clip by the fighter id (query 4006(39)): 0x3004, whose bytes are Night Terror's table, for
        # him alone; Ivy (also through Olcadan) ends on 0x3003 (all -3)
        for alias in (True, False):
            d = data(alias)
            for scene in J.ENDINGS:
                for fid, fighter in ((IVY, IVY), (IVY, OLCADAN), (NT, NT)):
                    cl = d.ending_clips(fid, scene, fighter)
                    self.assertEqual(J.Data.unresolved(cl), [], (alias, scene, fighter))
                    self.assertEqual(d.walks(fid, cl), {}, (alias, scene, fighter))
            ivy = {(s, c) for s, c, _ in d.ending_clips(IVY, 0x4c, IVY)}
            nt = {(s, c) for s, c, _ in d.ending_clips(NT, 0x4c, NT)}
            self.assertIn(('record 0x115b', 0x3003), ivy)
            self.assertNotIn(('record 0x115a', 0x3004), ivy)
            self.assertIn(('record 0x1165', 0x3004), nt)
            # the guard is what keeps her off it: Ivy's chain under Night Terror's id walks three links of the whip
            self.assertEqual(d.walks(IVY, d.ending_clips(IVY, 0x4c, NT)), {('record 0x115a', 0x3004): 3})

    @unittest.skipUnless(A2 and A3, 'SC3_A2_DIR / SC3_A3_DIR not set')
    def test_no_wearer_walks_a_drawn_joint(self):
        # every fighter on the joints its weapons draw (Olcadan, in the ending, with every pick's), empty slots read as the
        # game reads them: no clip of a bout, of the Standard ending as itself or of the VS screen's chain walks one; in the
        # select's chain only Inferno and Night Terror would (the common KH11's records 0xa3 .. 0xa6 under their resource ids),
        # and neither is on the arcade's grid
        d = data(True)
        grid = {int(x, 0) for x in gd_const(os.path.join(ENGINE, 'roster.gd'), 'GRID').split(',')}
        select = {}
        for fid in list(d.wearers) + [OLCADAN]:
            for name, cl, kw in d.scopes(fid):
                self.assertEqual(J.Data.unresolved(cl), [], (fid, name))
                w = d.walks(fid, cl, **kw)
                if name == 'select' and w:
                    select[fid] = (max(w.values()), sorted({s for s, _ in w}))
                else:
                    self.assertEqual(w, {}, (fid, name))
        records = ['record 0xa3', 'record 0xa4', 'record 0xa5', 'record 0xa6']
        self.assertEqual(select, {INFERNO: (1, records), NT: (4, records)})
        self.assertEqual(set(select) & grid, set())
        self.assertIn(OLCADAN, grid)
        self.assertEqual(set(J.RANDOM_POOL) & {INFERNO, NT}, set())

    @unittest.skipUnless(A2, 'SC3_A2_DIR not set')
    def test_olcadan_draws_no_weapon_in_the_select(self):
        # under his id 0x25 the select's chain reaches the records 0xa3 .. 0xa6 too, which would walk up to three joints of a
        # pick's weapon (Taki's, Li Long's); the select draws none of his (FUN_001e6728 by FUN_001e7320)
        walks = data(True).olcadan_select()
        self.assertEqual(max(max(w.values()) for w in walks.values()), 3)
        self.assertEqual({p for p, w in walks.items() if max(w.values()) == 3}, {TAKI, LI_LONG})
        self.assertEqual({s for w in walks.values() for s, _ in w}, {'record 0xa3', 'record 0xa4', 'record 0xa5', 'record 0xa6'})
        no_weapon = gd_const(os.path.join(ENGINE, 'select_preview.gd'), 'NO_WEAPON_IDS')
        self.assertIn(OLCADAN, {int(x, 0) for x in no_weapon.split(',')})

    @unittest.skipUnless(A3, 'SC3_A3_DIR not set')
    def test_ending_guard_keeps_others_off_night_terrors_clip(self):
        # the ending's 4006(39) branch would walk the drawn joints of three fighters, were they Night Terror
        d = data(True)
        for fid, rec, n in ((TAKI, 0x115e, 2), (IVY, 0x115a, 3), (LI_LONG, 0x116a, 2)):
            self.assertEqual(d.walks(fid, d.ending_clips(fid, 0x4c, NT), d.joints(fid)), {('record 0x%x' % rec, 0x3004): n})
            self.assertEqual(d.walks(fid, d.ending_clips(fid, 0x4c, fid), d.joints(fid)), {})

    def test_controls_find_walks(self):
        # the same rule over whole packs finds the walks the wearers never play (an empty slot read as the next clip / as none)
        for alias, want in ((True, (226, 197, 33)), (False, (91, 100, 33))):
            got = tuple(len(data(alias).pack_walks(fid, slot)) for fid, slot in ((IVY, 651), (NT, 625), (NT, J.IVY_COMMON)))
            self.assertEqual(got, want, alias)


if __name__ == '__main__':
    unittest.main()
