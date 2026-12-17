#!/usr/bin/env python3
"""joint_walks.py - the clips that make the pose step walk past a weapon slot's table parent, for every wearer: Ivy (style 0xb:
her whip's buki_2 .. buki_9 hang on each other), Night Terror (0x27: his wing links on buki_3 / buki_4) and every other fighter
under its own style's table (WeaponTable.STYLES), on the weapon joints its weapons draw.

The walk (B03 FUN_001c5d58 / FUN_001c5ed8, formats/animation.md 2.2): for each weapon slot k whose clip byte b[k] (the weapon
layer's byte where the clip has -2 / -3) is not the parent table's t[k], the evaluator walks up from b[k], and from t[t[k] - 23]
when t[k] is a joint, through the weapon joints (slots 23 and up) by the clip's own bytes.  A step through a joint is what the
whip, the wings or a weapon's other joints would show and no capture has (FighterPose.walk_steps, the most joints one walk
passes, is 0 on every captured frame); this tool lists the clips each wearer can play that take one:

  bout     its KH11's records (clip A / B), its scripts' START_SUB_CLIP (12) and, as a throw victim, every main KH11's
           THROW_HOLD (26) clip or the victim's own record's clips, mirrored (| 0x8000: the thrower's banks, slots 8 ..);
  select   the character select (scene 0xb): the common KH11 (a5/0000 chunk 0; the select's loader loads no fighter's own),
           its records and the sub clips behind RESOURCE_ID_IS (query 107) answered by the wearer's resource id, bank 2 the
           select bundle a2/0037's MOTION pack (sc3_fighter_spawn), banks 1 / 3 the common pack, bank 0 unloaded; the chain
           from its motion 0 (`reach`) or every record and script;
  vs       the battle load's VS poses (scene 8, docs/03 2.4.1): the same KH11 and answers with bank 2 the common pack
           (FUN_001e33c0(f, 2, a5/0000 chunk 1)), bank 0 the fighter's own: Night Terror stands there before the last battle;
  ending   the Standard ending (phase 0x19, a3 scenes 0x4b / 0x4c, docs/03 2.4.1): the chain from motion 0x1000, query 4004
           answered by the event id (75 / 76) and query 4006 by the fighter id, bank 3 the scene's MOTION pack.

Olcadan (0x25) has no KH11 of his own: his resource ids (+0x2322 / +0x2324, so the table, the weapon layer and the WEAP group)
are the pick's and only his fighter id is his, so his walks are the pick's but where a script asks the fighter id: the ending's
query 4006.  The select draws no weapon for him (FUN_001e6728 by FUN_001e7320, SelectPreview.NO_WEAPON_IDS), so its chain under
the id 0x25 (`olcadan_select`) moves nothing drawn.

A clip id resolves as FUN_001b5b18 does (the pack of its nibble, fighter +0x427c + 4 x nibble; an index past the pack plays
clip 0) and its data is the pack's offset (FUN_001c3318: no size check), so an empty slot (its offset the next clip's) reads the
clip after it, as the port's runtime does (FighterPose.clip_key); `alias_empty=False` reads an empty slot as no clip, the
exporter's reading (`sc3_gltf.motions_gltf`).

A clip whose bank no pack fills, or a target or clip a script computes, is counted (`unresolved`), not walked.

Usage:
    python3 -I tools/joint_walks.py <a5_dir> [<a3_dir> [<a2_dir>]]
"""
import collections
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import a5_parse as a5  # noqa: E402
import ee_motionvm as mv  # noqa: E402
import kh11_cmds as K  # noqa: E402
from chunks import split  # noqa: E402

# WeaponTable.STYLES (remake/engine/weapon_table.gd, B03 FUN_001df440's switch): style -> the parent table's first entries
# (slot 9 te_r, 0xd te_l, 0xe koshi, 1 the root, 2 + b body bone b, 0x17 .. weapon joints), the rest the root.  The style is the
# resource id +0x2322, Night Terror's +0x2324 (his own id too); the HAND_STYLES put buki_1 in te_r or te_l by status flag 0x40
ROOT, RIGHT, LEFT, HIP = 1, 9, 0xd, 0xe
STYLES = {
    3: (RIGHT, HIP, 3, HIP),
    4: (RIGHT, 0x17),
    5: (RIGHT, LEFT), 6: (RIGHT, LEFT), 0x17: (RIGHT, LEFT), 0x2a: (RIGHT, LEFT), 0x4e: (RIGHT, LEFT), 0x4f: (RIGHT, LEFT),
    0xb: (RIGHT, 0x17, 0x18, 0x19, 0x1a, 0x1b, 0x1c, 0x1d, 0x1e), 0x4b: (RIGHT, 0x17, 0x18, 0x19, 0x1a, 0x1b, 0x1c, 0x1d, 0x1e),
    0xc: (RIGHT,), 0x26: (RIGHT,), 0x4a: (RIGHT,),
    0xe: (LEFT, RIGHT), 0x16: (LEFT, RIGHT), 0x28: (LEFT, RIGHT), 0x54: (LEFT, RIGHT),
    0xf: (RIGHT, 3), 0x43: (RIGHT, 3),
    0x14: (LEFT, RIGHT, ROOT),
    0x1c: (8, 0xc),
    0x1e: (RIGHT, RIGHT, LEFT, LEFT),
    0x22: (LEFT, LEFT, 0x18),
    0x23: (2,), 0x47: (2,), 0x48: (2,),
    0x27: (LEFT, 3, 0x18, 0x19, 3, 0x1b, 0x1c, ROOT, ROOT),
    0x29: (0x12, 0x16, 0x11, 0x15), 0x46: (0x12, 0x16, 0x11, 0x15),
    0x30: (LEFT,),
    0x31: (RIGHT, LEFT), 0x42: (RIGHT, LEFT),
    0x51: (RIGHT, RIGHT, HIP, HIP),
}
DEFAULT_STYLE = (RIGHT, HIP)
HAND_STYLES = (7, 0x11, 0x15)
JOINT = 23                                      # matrix slot of weapon joint 0 (buki_1)
SLOTS = 9
# The wearers' resource ids and fighter ids are one (the bosses' too, `a5.MOTION_REMAP` only picks their KH11) but Olcadan's: his
# +0x2322 / +0x2324 and WEAP group are the pick's, his fighter id 0x25 (docs/04 2.2.1, captured), the pick one of Roster.RANDOM_POOL
OLCADAN = 0x25
RANDOM_POOL = (1, 2, 3, 4, 5, 6, 7, 8, 9, 0xb, 0xc, 0xd, 0xe, 0xf, 0x11, 0x12, 0x14, 0x15, 0x16, 0x17, 0x1a, 0x1e, 0x22, 0x23, 0x24,
               0x30)
NIGHT_TERROR = 0x27
COMMON = 0                                      # banks 1 .. 3: a5/0000's pack
IVY_COMMON = 3                                  # bank 4: a5/0003's (IVY COMMON MOTION, every fighter's)
COMMON_KH11 = (0, 1)                            # a5/0000 / 0001: chunk 0 the common KH11 (the same bytes), no fighter's
SELECT_BUNDLE, SELECT_MOTION = 37, 5            # a2/0037's chunk 5: a KH11 file whose chunk 1 is the select's bank 2
WEAP_FIRST, WEAPONS = 368, 8                    # a roster row's WEAP group: a5 slots 368 + 8 r .. 375 + 8 r (Roster.WEAPON_FIRST)
WEAPON_KIND = 1                                 # WEAP bones 21 .. 29 of kind 1: the weapon joints buki_1 .. buki_9
MIRROR = 0x8000
CLIP_CMDS = (12, 26)                            # START_SUB_CLIP (player, clip, ..), THROW_HOLD (motion, clip)
EVENT_CMDS = (4020, 4027)                       # the a3 scenes' event motion and opponent switch
NEXT_NATIVES = (5, 6, 7, 8, 13, 21)             # NEXT_MOTION (4 channels), CALL_SCRIPT, CALL_SCRIPT_TIMED
Q_RESOURCE, Q_EVENT, Q_FIGHTER = 107, 4004, 4006
ENDINGS = {0x4b: (75, 75), 0x4c: (76, 76)}      # scene -> (a3 file, event id): Abyss's and Night Terror's
ENDING_START = 0x1000
PREVIEW_START = 0                               # the common KH11's motion the select's and the VS screen's previews start on
                                                # (remake/engine/select_preview.gd, battle_load.gd: checked on their captures)


def style_tables(style):
    """The parent tables (slots 23 .. 31) of a style: both hands' for HAND_STYLES (flag 0x40 set, clear), else its one."""
    heads = [(RIGHT, HIP), (LEFT, HIP)] if style in HAND_STYLES else [STYLES.get(style, DEFAULT_STYLE)]
    return [tuple(h) + (ROOT,) * (SLOTS - len(h)) for h in heads]


def pack_parents(pack, alias_empty=True):
    """The nine weapon parent bytes (clip header +0x12 ..) of every clip slot of a motion pack; an empty slot reads the clip
    at its offset (the next one) with `alias_empty`, else None."""
    p = a5.parse_motion_pack(pack)
    return [a5.clip_header(pack[o:])['parents'] if (e > o or alias_empty) and o + 0x1c <= len(pack) else None
            for o, e in zip(p['offsets'], p['ends'])]


def walks_of(parents, table, layer):
    """(weapon slot k, joints passed) of each of FUN_001c5d58's walks for a clip's bytes under a table and weapon layer."""
    if parents is None:
        return
    b = [layer[k] if v in a5.WEAPON_LAYER_PARENTS else v for k, v in enumerate(parents)]
    for k in range(SLOTS):
        if b[k] < 0 or table[k] < 0 or b[k] == table[k]:
            continue
        for s in (b[k], table[table[k] - JOINT] if table[k] >= JOINT else 0):
            steps = 0
            while s >= JOINT and steps <= SLOTS:      # no shipped bytes cycle; the bound keeps a bad one finite
                steps += 1
                s = b[s - JOINT]
            yield k, steps


def walk_steps(parents, table, layer, slots=None):
    """The most weapon joints one walk passes (FighterPose.walk_steps) placing a weapon slot of `slots` (23 ..; all if None)."""
    return max((n for k, n in walks_of(parents, table, layer) if slots is None or JOINT + k in slots), default=0)


def drawn_joints(a5_dir, fid):
    """The matrix slots (23 ..) the fighter's weapons draw: the valid kind-1 bones 21 .. 29 of every WEAP file of its roster row
    (`extras.sc3_weapon`'s bone slots + 2); a walk that places another slot moves nothing drawn."""
    row = a5.ROSTER_IDS.index(fid)
    out = set()
    for w in range(WEAPONS):
        path = os.path.join(a5_dir, '%04d.bin' % (WEAP_FIRST + WEAPONS * row + w))
        if not os.path.exists(path):
            continue
        with open(path, 'rb') as f:
            ch = split(f.read())
        if a5.classify_file(ch) != 'WEAP':
            continue
        out |= {JOINT + b['index'] - a5.EXTRA_FIRST for b in a5.Model(ch[0]).bones
                if b['valid'] and b.get('kind') == WEAPON_KIND and a5.EXTRA_FIRST <= b['index'] < a5.EXTRA_FIRST + SLOTS}
    return out


def resolve(clip, banks):
    """FUN_001b5b18: (pack, index) of a clip id, index 0 past the pack's end; None for a bank no pack fills."""
    pk = banks.get((clip >> 12) & 0xf)
    if pk is None:
        return None
    i = clip & 0x7ff
    return pk, i if i < len(pk) else 0


def record_clips(kh, mid):
    """Clip A / B of a motion record (s16 at +0, +0x10), -1 = none."""
    r = kh.record_off(mid)
    return [struct.unpack_from('<h', kh.d, r + 0x10 * j)[0] for j in range(2)]


def scripts(kh):
    """(motion id, script offset) of every record with a script."""
    for mid in kh.all_ids():
        o = kh.script_off(mid)
        if 0 <= o < len(kh.d):
            yield mid, o


class Data:
    """The a5 (and a3, a2) files the analysis reads, cached."""

    def __init__(self, a5_dir, a3_dir=None, a2_dir=None, alias_empty=True):
        self.a5_dir, self.a3_dir, self.a2_dir, self.alias = a5_dir, a3_dir, a2_dir, alias_empty
        self.kh11 = {}
        self.packs = {}
        self._layers, self._joints, self._holds = {}, {}, {}
        for pk, path in K.kh11_files(a5_dir):
            try:
                self.kh11[int(pk)] = mv.Kh11(mv.load_c0(path))
            except AssertionError:
                continue
        self.main = sorted(p for p, kh in self.kh11.items() if p not in COMMON_KH11 and a5.kh11_info(kh.d)['main'])
        if len(self.main) != len(a5.KH11_IDS):
            raise ValueError('%d main KH11 files, %d ids' % (len(self.main), len(a5.KH11_IDS)))
        own = dict(zip(a5.KH11_IDS, self.main))
        # resource id -> KH11 slot: the main files in id order, the bosses their donors' (sc3_motion_slot)
        self.wearers = {**own, **{b: own[d] for b, d in a5.MOTION_REMAP.items()}}
        with open(os.path.join(a5_dir, '%04d.bin' % COMMON), 'rb') as f:
            self._common = f.read()

    def layer(self, fid):
        """The weapon layer's parent bytes of fighter id `fid` (a5/0000 chunk 9), all -1 without one."""
        if fid not in self._layers:
            clip = a5.weapon_layer_clip(self._common, fid)
            self._layers[fid] = a5.clip_header(clip)['parents'] if clip else [-1] * SLOTS
        return self._layers[fid]

    def joints(self, fid):
        if fid not in self._joints:
            self._joints[fid] = drawn_joints(self.a5_dir, fid)
        return self._joints[fid]

    def _file_pack(self, path, chunk=None):
        with open(path, 'rb') as f:
            ch = split(f.read())
        if chunk is not None:
            ch = split(ch[chunk][1] if isinstance(ch[chunk], tuple) else ch[chunk])
        c1 = ch[1][1] if isinstance(ch[1], tuple) else ch[1]
        return pack_parents(c1, self.alias)

    def pack(self, slot):
        if slot not in self.packs:
            self.packs[slot] = self._file_pack(os.path.join(self.a5_dir, '%04d.bin' % slot))
        return self.packs[slot]

    def scene_pack(self, a3):
        if self.a3_dir is None:
            raise ValueError('the ending needs the a3 directory')
        key = 'a3/%04d' % a3
        if key not in self.packs:
            self.packs[key] = self._file_pack(os.path.join(self.a3_dir, '%04d.bin' % a3))
        return self.packs[key]

    def select_pack(self):
        if self.a2_dir is None:
            raise ValueError('the select needs the a2 directory')
        key = 'a2/%04d' % SELECT_BUNDLE
        if key not in self.packs:
            self.packs[key] = self._file_pack(os.path.join(self.a2_dir, '%04d.bin' % SELECT_BUNDLE), SELECT_MOTION)
        return self.packs[key]

    def banks(self, own, opp=None, bank3=None):
        """A fighter's pack slots by clip nibble: 0 its own (none for `own` None), 1 .. 3 the common pack (bank 3 an event
        scene's in phase 0x19), 4 IVY COMMON MOTION, 8 .. 12 the opponent's 0 .. 4."""
        out = {1: self.pack(COMMON), 2: self.pack(COMMON), 3: bank3 or self.pack(COMMON), 4: self.pack(IVY_COMMON)}
        if own is not None:
            out[0] = self.pack(own)
        if opp is not None:
            out.update({8: self.pack(opp), 9: self.pack(COMMON), 10: self.pack(COMMON), 11: self.pack(COMMON),
                        12: self.pack(IVY_COMMON)})
        return out

    def walks(self, fid, clips, slots=None, styles=None, layers=None):
        """{(source, clip id): joints} of the clips (source, clip id, banks) whose longest walk placing a slot of `slots` (all if
        None) passes a joint, under the tables of `styles` (fid's) and the weapon layers of `layers` (fid's)."""
        tables = [t for st in (styles or (fid,)) for t in style_tables(st)]
        lays = [self.layer(x) for x in (layers or (fid,))]
        out = {}
        for src, clip, banks in clips:
            r = resolve(clip, banks) if clip is not None else None
            n = max((walk_steps(r[0][r[1]], t, lay, slots) for t in tables for lay in lays), default=0) if r else 0
            if n:
                out[(src, clip)] = n
        return out

    @staticmethod
    def unresolved(clips):
        """The clips (source, clip id) a script computes or no pack backs: the walks above cannot see them."""
        return [(src, clip) for src, clip, banks in clips if clip is None or resolve(clip, banks) is None]

    def _throw_holds(self, q):
        """(motion id, victim's motion id, clip) of every THROW_HOLD in KH11 `q`'s scripts."""
        if q not in self._holds:
            kh = self.kh11[q]
            self._holds[q] = [(mid, args[1] & 0xffff, args[2]) for mid, o in scripts(kh)
                              for n, _, args in K.calls_with_args(kh.d, o) if n in K.CMD_NATIVES and args[0] == 26]
        return self._holds[q]

    def bout_clips(self, fid):
        """(source, clip id, banks) of every clip the wearer (by its KH11: Olcadan's pick's) can play in a bout."""
        own = self.wearers[fid]
        kh = self.kh11[own]
        mine = self.banks(own)
        out = [('record 0x%x' % mid, c & 0xffff, mine) for mid in kh.all_ids() for c in record_clips(kh, mid) if c != -1]
        for mid, o in scripts(kh):
            for n, _, args in K.calls_with_args(kh.d, o):
                if n in K.CMD_NATIVES and args[0] == 12:
                    out.append(('START_SUB_CLIP 0x%x' % mid, args[2] & 0xffff, mine))
        for q in self.main:                       # thrown by q: THROW_HOLD's clip, else the victim's own record, mirrored
            theirs = self.banks(own, q)
            for mid, victim, clip in self._throw_holds(q):
                a, b = record_clips(kh, victim)
                for c in (clip if clip != -1 else a, b):
                    if c != -1:
                        out.append(('THROW_HOLD %04d:0x%x' % (q, mid), (c | MIRROR) & 0xffff, theirs))
        return out

    def chain(self, kh, starts, banks, decide):
        """(source, clip id, banks) of the records and START_SUB_CLIP clips of the motions reached from `starts` through the
        NEXT_MOTION / CALL_SCRIPT targets (a computed one counted unresolved), each QUERY answered by `decide`."""
        ids = set(kh.all_ids())
        seen, work, out = set(), list(starts), []
        while work:
            mid = work.pop()
            if mid in seen or mid not in ids:
                continue
            seen.add(mid)
            out += [('record 0x%x' % mid, c & 0xffff, banks) for c in record_clips(kh, mid) if c != -1]
            o = kh.script_off(mid)
            if not 0 <= o < len(kh.d):
                continue
            for _, n, _, args in K.decided_calls(kh.d, o, decide):
                if n in NEXT_NATIVES and args and args[0] is not None:
                    work.append(args[0] & 0xffff)
                elif n in NEXT_NATIVES:
                    out.append(('computed target 0x%x' % mid, None, banks))
                elif n in K.CMD_NATIVES and args[0] == 12:
                    out.append(('START_SUB_CLIP 0x%x' % mid, args[2] & 0xffff if args[2] is not None else None, banks))
        return out

    def preview_clips(self, fid, scene, decided=True, reach=False):
        """(source, clip id, banks) of the common KH11's records and sub clips in the select (`scene` 'select') or on the VS
        screen ('vs'), query 107 answered by the resource id (`decided`): the chain from motion 0 (`reach`) or every motion."""
        if scene == 'select':
            banks = self.banks(None)
            banks[2] = self.select_pack()
        else:
            banks = self.banks(self.wearers.get(fid))
        decide = (lambda a: a[1] == fid if a[0] == Q_RESOURCE and len(a) == 2 else None) if decided else (lambda _: None)
        kh = self.kh11[COMMON]
        return self.chain(kh, [PREVIEW_START] if reach else kh.all_ids(), banks, decide)

    def ending_clips(self, fid, scene, fighter_id, pin_fighter=True):
        """(source, clip id, banks) of the motions the ending's chain reaches from 0x1000 for a wearer whose fighter id is
        `fighter_id`: query 4004 by the scene's event id, 4006 by the fighter id (`pin_fighter`), other branches both ways."""
        a3, event = ENDINGS[scene]
        own = self.wearers[fid]

        def decide(a):
            if a[0] == Q_EVENT and len(a) == 2:
                return a[1] == event
            if a[0] == Q_FIGHTER and len(a) > 1 and pin_fighter:
                return fighter_id in a[1:]
            return None
        return self.chain(self.kh11[own], [ENDING_START], self.banks(own, bank3=self.scene_pack(a3)), decide)

    def olcadan_select(self):
        """{pick: walks} of the select's chain under Olcadan's id 0x25 with each pick's table, layer and joints: what the
        select would show, did it draw his weapon."""
        cl = self.preview_clips(OLCADAN, 'select', reach=True)
        out = {p: self.walks(p, cl, self.joints(p)) for p in RANDOM_POOL}
        return {p: w for p, w in out.items() if w}

    def pack_walks(self, fid, slot):
        """Clip indices of an a5 pack that walk through a joint under fid's table: the analysis' positive control."""
        return [i for i, p in enumerate(self.pack(slot)) if any(walk_steps(p, t, self.layer(fid)) for t in style_tables(fid))]

    def scopes(self, fid):
        """(name, clips, walks kwargs) of every place wearer `fid` plays clips, on the joints its weapons draw: its bout, the
        Standard ending as itself, the select's and the VS screen's chains from motion 0.  Olcadan's: per pick of the pool, under
        the pick's table, weapon layer and joints, the ending as 0x25 (his bout and VS screen, under the pick's resource id, are
        the pick's own; the select draws no weapon of his)."""
        if fid == OLCADAN:
            if not self.a3_dir:
                return []
            return [('ending 0x%x (pick 0x%x)' % (scene, p), self.ending_clips(p, scene, fid),
                     dict(slots=self.joints(p), styles=(p,), layers=(p,))) for p in RANDOM_POOL for scene in ENDINGS]
        kw = dict(slots=self.joints(fid))
        out = [('bout', self.bout_clips(fid), kw)]
        if self.a3_dir:
            out += [('ending 0x%x' % scene, self.ending_clips(fid, scene, fid), kw) for scene in ENDINGS]
        if self.a2_dir:
            out.append(('select', self.preview_clips(fid, 'select', reach=True), kw))
        out.append(('vs', self.preview_clips(fid, 'vs', reach=True), kw))
        return out


def clip_calls(a5_dir):
    """Counter of the clip-starting calls over every KH11 script: ('const' | 'not const', command) for CMD 12 / 26 / 4020 /
    4027, ('schedule', command) for a SCHEDULE (frame, command, ..) carrying one or a non-constant command, ('cmd id', None)
    for a CMD whose command id is not constant."""
    out = collections.Counter()
    for _, c0, o, _ in K.kh11_scripts(a5_dir):
        for n, _, args in K.calls_with_args(c0, o):
            if n in K.CMD_NATIVES:
                if not args or args[0] is None:
                    out[('cmd id', None)] += 1
                elif args[0] in CLIP_CMDS + EVENT_CMDS:
                    out[('const' if None not in args[:3] else 'not const', args[0])] += 1
            elif n in K.SCHED_NATIVES and (len(args) < 2 or args[1] is None or args[1] in CLIP_CMDS + EVENT_CMDS):
                out[('schedule', args[1] if len(args) > 1 else None)] += 1
    return out


def main(argv):
    if len(argv) not in (2, 3, 4):
        print(__doc__)
        return 2
    for alias in (True, False):
        d = Data(argv[1], *argv[2:], alias_empty=alias)
        print('== empty slots %s' % ('read the next clip' if alias else 'play nothing'))
        for fid in sorted(d.wearers) + [OLCADAN]:
            print('0x%x (KH11 %s) drawn joints %s' % (fid, d.wearers.get(fid, 'of the pick'), sorted(d.joints(fid))))
            for name, cl, kw in d.scopes(fid):
                w = d.walks(fid, cl, **kw)
                if w or d.unresolved(cl):
                    print('  %s: %d clips, unresolved %d, walks %s' % (name, len(cl), len(d.unresolved(cl)), w))
        if d.a2_dir:
            print('Olcadan in the select (no weapon drawn) under the id 0x25, by pick: %s'
                  % {hex(p): max(w.values()) for p, w in d.olcadan_select().items()})
        for fid in (0xb, NIGHT_TERROR):            # every slot, every record and sub clip of the common KH11
            for sc in (['select'] if d.a2_dir and fid != NIGHT_TERROR else []) + ['vs']:
                for decided in (True, False):
                    cl = d.preview_clips(fid, sc, decided)
                    print('0x%x %s, every motion%s: %d clips, walks %s' % (fid, sc, '' if decided else ', query 107 open',
                                                                          len(cl), d.walks(fid, cl)))
            if d.a3_dir:
                for scene in ENDINGS:
                    cl = d.ending_clips(fid, scene, NIGHT_TERROR)
                    print('0x%x ending 0x%x as Night Terror: walks %s' % (fid, scene, d.walks(fid, cl, d.joints(fid))))
        for fid, slot in ((0xb, 651), (NIGHT_TERROR, 625), (NIGHT_TERROR, IVY_COMMON)):
            print('control 0x%x a5/%04d: %d of %d clips walk' % (fid, slot, len(d.pack_walks(fid, slot)), len(d.pack(slot))))
    print('clip calls:', dict(clip_calls(argv[1])))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
