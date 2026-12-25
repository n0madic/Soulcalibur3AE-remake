#!/usr/bin/env python3
"""Decoder / exporter for root.olk sub-archive 5 (character packages). See docs/formats/root-a5.md, model.md, animation.md.

Library + CLI:
    python3 -I tools/a5_parse.py classify <a5dir>              # family histogram
    python3 -I tools/a5_parse.py catalog  <a5dir> [out.csv]    # one row per file
    python3 -I tools/a5_parse.py model    <file|chunk.bin> [outdir] [packchunk:clip:frame]   # bones.csv, textures/*.png, model.obj/.mtl
    python3 -I tools/a5_parse.py clip     <motion-pack chunk file> <clip> <out.csv>          # per-frame rotations of one clip
    python3 -I tools/a5_parse.py summary  <a5dir> [all]        # decode every model/texture/KH11 pack, coverage statistics
"""
import os
import pathlib
import struct
import sys
import collections
import hashlib
from collections.abc import Iterator
from typing import Any

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from chunks import split, parse_container  # noqa: E402
import a2_gstx  # noqa: E402

MODEL_MAGIC = b'\x09'          # bytes 09 xx 1c 0b


# ------------------------------------------------------------------------------------------------ names
def decode_name(b):
    """Bone / material names use a custom character map (docs/formats/model.md section 5)."""
    out = []
    for x in b:
        if 0x81 <= x <= 0x9a:
            out.append(chr(x - 0x81 + 97))
        elif 0xa1 <= x <= 0xba:
            out.append(chr(x - 0xa1 + 65))
        elif 0x70 <= x <= 0x79:
            out.append(chr(x - 0x70 + 48))
        elif x == 0x9f:
            out.append('_')
        else:
            out.append('?')
    return ''.join(out)


def read_name(c, p):
    e = c.find(b'\x40', p)
    if e < 0 or e - p > 128:
        return None
    return decode_name(c[p:e])


# ------------------------------------------------------------------------------------------------ model header
class ModelError(Exception):
    pass


def parse_header(c) -> dict[str, Any]:
    if len(c) < 0x100 or c[0] != 0x09 or c[2:4] != b'\x1c\x0b':
        raise ModelError('bad model magic')
    w = struct.unpack_from('<20I', c, 0)
    h: dict[str, Any] = dict(words=w, kind=c[1], flavour=w[1], node_size=w[3], vtx_end=w[8], pack=w[9], node_start=w[10],
                             footer=w[13], size=len(c))
    h['node_end'] = w[10] + w[3]
    if not (h['node_start'] <= h['node_end'] <= h['vtx_end'] <= h['pack'] <= h['footer'] <= len(c)):
        raise ModelError('header offsets not monotonic')
    return h


# ------------------------------------------------------------------------------------------------ skeleton
def parse_bones(c, h):
    """Bone table at [vtx_end, pack): 0x40-byte records (model.md 5.1).
        +0x00 f32[4] 'q': parameter vector (not a quaternion; the target point of a kind-7 aim rule)   +0x10 f32[3] translation
        +0x20 f32[3] 'ext': rest rotation, Euler angles in turns (`euler_turns`)   +0x2c u32 name pointer (0 = unused slot)
        +0x30 f32[3] 'wt': rule weights   +0x3a u8 'ref_a', +0x3b u8 'ref_b' (rule bones / axis)
        +0x3c u8 driver, u8 parent (0xff = root), u8 index, u8 kind"""
    w8, w9 = h['vtx_end'], h['pack']
    n = (w9 - w8) // 0x40
    bones = []
    for i in range(n):
        o = w8 + i * 0x40
        ptr = struct.unpack_from('<I', c, o + 0x2c)[0]
        b = c[o + 0x3c:o + 0x40]
        q = struct.unpack_from('<4f', c, o)
        t = struct.unpack_from('<3f', c, o + 16)
        name = read_name(c, ptr) if ptr and ptr < len(c) else None
        bones.append(dict(i=i, q=q, t=t, ext=struct.unpack_from('<3f', c, o + 32), ptr=ptr, name=name,
                          wt=struct.unpack_from('<3f', c, o + 0x30), ref_a=c[o + 0x3a], ref_b=c[o + 0x3b],
                          driver=b[0], parent=b[1], index=b[2], kind=b[3], valid=name is not None))
    return bones


def quat_to_mat(q):
    x, y, z, w = q
    n = x * x + y * y + z * z + w * w
    if n == 0:
        return np.eye(3)
    s = 1.0 / np.sqrt(n)
    x, y, z, w = x * s, y * s, z * s, w * s
    return np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                     [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                     [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])


def mat_to_quat(R):
    """3x3 rotation -> quaternion (x, y, z, w), w >= 0 (inverse of `quat_to_mat`)."""
    R = np.asarray(R, float)
    t = np.trace(R)
    if t > 0:
        s = 2.0 * np.sqrt(t + 1.0)
        q = [(R[2, 1] - R[1, 2]) / s, (R[0, 2] - R[2, 0]) / s, (R[1, 0] - R[0, 1]) / s, 0.25 * s]
    else:
        i = int(np.argmax([R[0, 0], R[1, 1], R[2, 2]]))
        j, k = (i + 1) % 3, (i + 2) % 3
        s = 2.0 * np.sqrt(1.0 + R[i, i] - R[j, j] - R[k, k])
        q = [0.0, 0.0, 0.0, (R[k, j] - R[j, k]) / s]
        q[i] = 0.25 * s
        q[j] = (R[j, i] + R[i, j]) / s
        q[k] = (R[k, i] + R[i, k]) / s
    q = np.array(q)
    q /= np.linalg.norm(q)
    return -q if q[3] < 0 else q


REST_AT_PARAM = (2, 3)            # finger / face bones keep their rest Euler angles at +0x00 instead of +0x20 (model.md 5.1)
EYE_BONES = (0x3e, 0x46)          # FUN_001ca468: the face bones (kind 3) with an eye object (FUN_001d1bc8) by bone index


def face_records(model):
    """The face bones' objects of a model (kind 3, FUN_001ca468; model.md 5.7): every face bone keeps its bone-table rest pose (FUN_001d1fd8
    / FUN_001d20b0), the eyes (bones 62 / 70, FUN_001d1bc8) also turn toward the look target.  dict(i, name, parent, rot = Euler +0x20
    x Euler +0x00 (3x3), t (+0x10), scale (+0x30), eye)"""
    out = []
    for b in model.bones:
        if b['valid'] and b.get('kind') == 3:
            out.append(dict(i=b['i'], name=b['name'], parent=b['parent'], rot=euler_turns(b['ext']) @ euler_turns(b['q'][:3]),
                            t=[float(x) for x in b['t'][:3]], scale=[float(x) for x in b['wt'][:3]], eye=b['i'] in EYE_BONES))
    return out


# The weapon mechanics (model.md 5.8): bone kind -> the object FUN_001ca468 gives it (15 static FUN_001d2118, 16 a blinking lid
# FUN_001d2310, 17 an eye staring at the opponent FUN_001d2598, 19 `__SPIN_` FUN_001d2938, 20 `__SCISSOR_` FUN_001d2d08)
MECH_KINDS = (15, 16, 17, 19, 20)
MECH_SIDES = (21, 22)                  # the weapon joints whose mechanisms the script values 35..38 switch (DAT_004c4268 / 0x4c4270)
STARE_LIMIT = 0.79999995               # FUN_001d2598: the turn limit = 0.8 x min(+0x30, +0x34) turns


def mechanisms(w):
    """The mechanism bones of a weapon model (WEAP, model.md 5.8): dict(i, name, kind, parent (WEAP index), rot = Euler +0x20 x
    Euler +0x00 (3x3), t, a = +0x30, b = +0x34, side = 0 / 1 for the weapon joint 21 / 22 that groups it (a spin: its parent; a
    scissor: its grandparent, or its parent 21 with `direct`), else -1)."""
    out = []
    if w is None:
        return out
    joint = {b['i']: b['index'] for b in w.bones if b['valid'] and b['index'] in MECH_SIDES}
    for b in w.bones:
        if not (b['valid'] and b.get('kind') in MECH_KINDS):
            continue
        par = _parent(w.bones, b['i'])
        grand = _parent(w.bones, par) if par is not None else None
        side, direct = -1, False
        if b['kind'] == 19 and par in joint:
            side = MECH_SIDES.index(joint[par])
        elif b['kind'] == 20:
            if grand in joint:
                side = MECH_SIDES.index(joint[grand])
            elif joint.get(par) == MECH_SIDES[0]:
                side, direct = 0, True
        out.append(dict(i=b['i'], name=b['name'], kind=b['kind'], parent=par,
                        rot=euler_turns(b['ext']) @ euler_turns(b['q'][:3]), t=[float(x) for x in b['t'][:3]],
                        a=float(b['wt'][0]), b=float(b['wt'][1]), side=side, direct=direct))
    return out


# The weapon glare (WEAP chunk 2, the GlareMan task FUN_002945c8 / FUN_002952c8; model.md 5.10): a word 0x3fd, a version float,
# a big-endian record count; read from version 1.3 (the files: 1.31 / 1.4, and 22 old ones 0x3e8 / 1.2 the game skips).
GLARE_VERSION = struct.unpack('<f', struct.pack('<f', 1.3))[0]     # the game's single-precision 1.3f
GLARE_HEADER = 0x78                    # FUN_00294a70: flag, 4, speed, rate, segments (low byte), loop, alpha, RGB, 0x50 unread
GLARE_SPINS = {9: 0, 0x12: 1}          # FUN_00294880's bone codes -> the spin of joint 21 / 22 (fighter +0xbe8 / +0xbec)
GLARE_SCISSORS = {10: (0, 0), 0xb: (0, 1), 0x13: (1, 0), 0x14: (1, 1)}   # -> (joint, k): scissor k of the joint's group (+0xbf0 / +0xc10)


def _glare_bone(w, code):
    """FUN_00294880: a glare record's bone code -> the WEAP bone's name, or None when the weapon has none there (the game then
    uses slot -1).  The spins and scissors are the mechanism objects' bones (their +0x10 = the bone's engine number, + 2 the
    slot); the groups fill in bone order (FUN_001ca440).  Any other code c is slot 0x17 + c, the kind-1 bone 21 + c (buki_<c + 1>)."""
    mech = mechanisms(w)
    if code in GLARE_SPINS:
        found = [m['name'] for m in mech if m['kind'] == 19 and m['side'] == GLARE_SPINS[code]]
        return found[0] if found else None
    if code in GLARE_SCISSORS:
        side, k = GLARE_SCISSORS[code]
        found = [m['name'] for m in mech if m['kind'] == 20 and m['side'] == side]
        return found[k] if k < len(found) else None
    if w is None:
        return None
    for b in w.bones:
        if b['valid'] and b.get('kind') == 1 and b['index'] == EXTRA_FIRST + code:
            return b['name']
    return None


def glare(chunk, w):
    """WEAP chunk 2 -> the glare records (model.md 5.10), [] when the game reads none.  Each record: dict(type, ...):
    type 0 (FUN_00294df8) `part`; type 1 (FUN_00294e28) `parts`, the first a type-0 part, the others drawn on its bone and flag;
    type 3 (FUN_00295018) `bone`, `speed` and `parts` (a set: one spline through the parts, n + 1 points).  A part: dict(bone
    (name or None), code (the file's), flag, speed, rate, segments, loop, alpha, colour (RGB), points [[x, y, z, w]])."""
    if len(chunk) < 12:
        return []
    be = lambda o: struct.unpack_from('>i', chunk, o)[0]     # noqa: E731
    f32 = lambda o: struct.unpack_from('<f', chunk, o)[0]    # noqa: E731
    version, count = f32(4), be(8)
    if count == 0 or version < GLARE_VERSION:
        return []

    def header(o: int) -> tuple:
        h: dict = dict(flag=0 if be(o) == 0 else 1 if be(o) == 1 else -1, speed=f32(o + 8), rate=f32(o + 12), segments=chunk[o + 19],
                    loop=int(be(o + 20) > 0), alpha=f32(o + 24), colour=[f32(o + 28), f32(o + 32), f32(o + 36)])
        return h, o + GLARE_HEADER

    def part(o):                       # (type, code) + header + points + 4 (FUN_00294880, FUN_00294a70, FUN_00294678)
        code = be(o + 4)
        p, o = header(o + 8)
        n = be(o)
        p['points'] = [list(struct.unpack_from('<4f', chunk, o + 4 + 16 * i)) for i in range(n)]
        p.update(bone=_glare_bone(w, code), code=code)
        return p, o + 4 + 16 * n + 4

    out, o = [], 12
    for _ in range(count):
        kind, code = be(o), be(o + 4)
        if kind == 0:
            p, o = part(o)
            out.append(dict(type=0, part=p))
        elif kind == 1:
            o += 8 + GLARE_HEADER + 4  # the record's own header is read and dropped
            n, o = be(o), o + 4
            parts = []
            for _ in range(n):
                p, o = part(o)
                parts.append(p)
            out.append(dict(type=1, parts=parts))
        elif kind == 3:
            h, o = header(o + 8)
            n, o = be(o + 4), o + 8
            parts = []
            for _ in range(n):
                p, o = part(o)
                parts.append(p)
            out.append(dict(type=3, bone=_glare_bone(w, code), code=code, speed=h['speed'], parts=parts))
        else:                          # FUN_002952c8 stops at an unknown type
            break
    return out


# FUN_001cbb98's channel table 0x4c3500 (the face pose sampler, animation.md 7): one entry per mask bit of the 22 expression
# clips; 0x17 = translation x 7.8125e-6 m, 2 = axis-angle rotation, 0x11 = scale / 4096, each to the next of the 26 face
# records (slots 62..87 = face bones 60..85); 0x18 takes no data and steps back one record (its next channel adds to the same).
FACE_TYPES = (0x17, 0x17, 2, 2, 0x17, 0x17, 2, 0x18, 0x17, 0x17, 0x17, 0x17, 2, 2, 0x17, 0x17, 2, 0x18, 0x17, 0x17, 2, 0x18,
              0x17, 2, 0x18, 0x17, 2, 0x18, 0x17, 2, 0x18, 0x17, 2, 0x18, 0x17, 2, 0x18, 0x17, 2, 0x18, 0x17, 2, 0x18, 0x17, 2, 0x18,
              0x11, 2, 0x18, 0x11)
FACE_SLOTS = 26
FACE_UNIT = 7.8124995e-06


def face_poses(chunk4) -> dict[str, Any] | None:
    """CHAR chunk 4 (animation.md 7): sub-chunk 0 = 22 one-frame expression clips, sub-chunk 1 = the 128-byte selector
    (fighter +0x4304: expression slot -> clip, `& 0x7f`).  dict(selector=[128], poses=[22 x 26 records {t: metres, r: quaternion
    (x, y, z, w), s: scale} with the components the clip stores, the absolute local transform of face bone 60 + k])."""
    try:
        sub = split(chunk4, strict=False)
    except ValueError:
        return None                                   # a CHAR file without the expression chunk (e.g. 0091, 0104)
    if len(sub) < 2 or len(sub[1]) < 128:
        return None
    pk = parse_motion_pack(sub[0])
    poses = []
    for o, e in zip(pk['offsets'], pk['ends']):
        clip = sub[0][o:e]
        if clip_header(clip)['S'] != 114:
            return None
        T = struct.unpack_from('<H', clip, 0x1c)[0]
        row = decode_group(clip, 114, 0x1c + T, 1, len(clip))[0][0].astype(float)
        recs = [dict() for _ in range(FACE_SLOTS)]
        p = k = 0
        for t in FACE_TYPES:
            if t == 0x18:
                p -= 1
                continue
            v = row[k:k + 3]
            k += 3
            if t == 0x17:
                recs[p]['t'] = [float(x) for x in v * FACE_UNIT]
            elif t == 2:
                recs[p]['r'] = [float(x) for x in quat_axis_angle(*v)]
            else:
                recs[p]['s'] = [float(x) for x in v / 4096.0]
            p += 1
        poses.append(recs)
    return dict(selector=list(sub[1][:128]), poses=poses)


# FUN_001c8b20's channel table 0x4c33c8 (the hands, animation.md 2.5): per finger (thumb oya, index hito, middle naka, ring
# kusu, little ko; bones 30..44 right, 45..59 left, joints 3 -> 2 -> 1) an axis-angle rotation (type 2) and two hinges about +Z
# (type 6), 25 shorts a frame.
HAND_TYPES = (2, 6, 6) * 5
HAND_SLOTS = 15
FINGER_FIRST = 30                # engine bones 30..44 right hand, 45..59 left (matrix slots 0x20..0x3d)
HAND_PACK = 2                    # a5/0002: the hand clips (DAT_00523d30, chunk 1 of the container)


def hand_clips(pack_file):
    """The hand clips of a5/0002 (FUN_001e7d18 / FUN_001c8b20): [dict(frames, flags, shorts: int16 [stored frames, 25])]."""
    ch = split(pack_file, strict=False)
    pk = parse_motion_pack(ch[1])
    out = []
    for o, e in zip(pk['offsets'], pk['ends']):
        cl = Clip(ch[1][o:e])
        if cl.S != sum(3 if t == 2 else 1 for t in HAND_TYPES) or not cl.complete:
            raise ValueError('not a hand clip (S %d)' % cl.S)
        out.append(dict(frames=cl.frames, flags=cl.flags, shorts=cl.decoded))
    return out


def rest_matrix(b):
    """Rest rotation (3x3) of a bone record: Euler angles in turns at +0x20 ('ext'), +0x00 for kinds 2/3 (model.md 5.1)."""
    return euler_turns(b['q'][:3] if b.get('kind') in REST_AT_PARAM else b.get('ext', (0.0, 0.0, 0.0)))


def bind_world(bones):
    """World 4x4 matrix per bone of the rest pose stored in the bone table: parent * (rest_matrix | t)."""
    W = [None] * len(bones)

    def get(i):
        if W[i] is not None:
            return W[i]
        b = bones[i]
        M = np.eye(4)
        M[:3, :3] = rest_matrix(b)
        M[:3, 3] = b['t']
        p = b['parent']
        if b['valid'] and p != 0xff and p < len(bones) and bones[p]['valid']:
            M = get(p) @ M
        W[i] = M
        return M
    for i in range(len(bones)):
        if bones[i]['valid']:
            get(i)
    return W


# ------------------------------------------------------------------------------------------------ node table
def scan_nodes(c, h):
    """Return (palettes, draw_lists). palette = (pos, [bone ids]) from inline `u16 (count<<8)|7` + count bytes;
    draw list = (pos, ptr) from `(0x0b, ptr)` tuples."""
    o, e = h['node_start'], h['node_end']
    n = (e - o) // 4
    w = struct.unpack_from('<%dI' % n, c, o)
    slots = h['words'][2] >> 16              # number of bone slots (model.md 1.1)
    pals, draws = [], []
    for i, x in enumerate(w):
        pos = o + i * 4
        if (x & 0xff) == 7 and 0x107 < x < 0xff07:
            cnt = x >> 8
            lst = list(c[pos + 4:pos + 4 + cnt])
            if all(b < slots or b == 0xff for b in lst):
                pals.append((pos, lst))
        if x == 0x0b and i + 1 < n:
            p = w[i + 1]
            if o <= p < e and p % 4 == 0:
                draws.append((pos, p))
    return pals, draws


XF_STREAM, DRAW_STREAM = 11, 12         # header words: transform stream (+0x2c), draw stream (+0x30)
XF_TUPLE = {4: 4, 0xb: 12, 0xf: 12}     # transform tuple sizes (FUN_00149320), others 8
XF_PROGRAM = 0x13              # transform stream (prog, 8 bytes): the node's modifier program (FUN_00106af8)


def node_record(c, h, tuple_pos) -> tuple[int | None, int | None]:
    """(bone, modifier program address) of the node whose `(0xb, draw list)` tuple sits at `tuple_pos`: the node's `(4, sub)`
    tuple points into a transform-stream record `(1, next) (u32 bone << 8 | 4) [(0x13, prog)] (0xa, 0) <- sub  (6, m) (7, m)
    (9, m)`.  Rigid packets are in the local frame of this bone (model.md 3.2), under the matrix the program leaves (the
    billboard op 0xc0: `modifier_program`, model.md 3.2 "Modifier programs").  Each is None where the record has none."""
    p = tuple_pos - 8
    while p >= max(h['node_start'], tuple_pos - 0x40):
        t, v = struct.unpack_from('<II', c, p)
        if t == 4 and h['node_start'] + 8 <= v <= h['node_end']:
            q = v - 4
            while q >= max(v - 0x20, 8):
                x = struct.unpack_from('<I', c, q)[0]
                if x & 0xff == 4 and struct.unpack_from('<I', c, q - 8)[0] == 1:
                    prog = None
                    if q + 12 <= v and struct.unpack_from('<I', c, q + 4)[0] == XF_PROGRAM:
                        prog = struct.unpack_from('<I', c, q + 8)[0]
                    return (x >> 8) & 0xff, prog
                q -= 4
            return None, None
        p -= 8
    return None, None


# Modifier programs (FUN_00106af8): the transform stream's `(0x13, prog)` of every model, the stages' and the a5 models'
# (stage-geometry.md 3.2 "Modifier program", model.md 3.2 "Modifier programs").
PROG_ANGLE, PROG_DISTANCE = 0xc1, 0xc2         # modifier ops with inline floats (12 / 28 bytes)
PROG_MATRIX_OPS = (0x41, 0x42)                 # pointer operands of these ops are 4x4 matrices, of the others floats / vec4s
PROG_BILLBOARD = 0xc0                          # rows 0..2 := the basis facing the camera, the translation kept


def modifier_program(m, a, refs=None):
    """Modifier program (FUN_00106af8) as lists [op, form, k, flags, floats...]: channel operands keep `k` (form 0); pointer
    operands (form 1) carry the address they read, [op, 1, 0, flags, addr], and `refs[addr]` = the number of floats there
    (16 for the matrix ops, 4 for the translation ops, 1 for the weight ops).  They are live memory: on 13 stages they point
    at the matrix pair the instance-motion record rewrites every frame (`a4_parse.stage_anim`)."""
    out = []
    refs = {} if refs is None else refs
    while m[a]:
        op, form, k, flags = m[a:a + 4]
        if op == PROG_ANGLE:
            out.append([op, form, k, flags] + list(struct.unpack_from('<2f', m, a + 4)))
            a += 0xc
        elif op == PROG_DISTANCE:
            out.append([op, form, k, flags] + list(struct.unpack_from('<6f', m, a + 4)))
            a += 0x1c
        elif form == 0:
            out.append([op, 0, k, flags])
            a += 4
        else:
            addr = struct.unpack_from('<I', m, a + 4)[0]
            refs[addr] = 16 if op in PROG_MATRIX_OPS else 4 if op >= 0x80 else 1
            out.append([op, 1, 0, flags, addr])
            a += 8
    return out


def is_billboard(draw: dict[str, Any]) -> bool:
    """Whether a `Model.draws` entry's node turns to the camera: its modifier program has the billboard op (0xc0), which
    replaces rows 0..2 of the node's matrix by z = normalize(camera - node), x = normalize(camera up x z), y = z x x (unit
    rows: the bone's rotation and scale are dropped, its translation kept) before the rigid packets are drawn under it.
    Abyss's dark aura (a5/0170 .. 0173, 0350 .. 0353), Inferno's flames (0104) and Night Terror's wing flames (0592 .. 0597)
    [C code: FUN_00106af8 B03; model.md 3.2]."""
    return any(op[0] == PROG_BILLBOARD for op in draw.get('modifier') or ())


# the draw stream's tuple sizes (header w12 .. w11, stage-geometry.md 3.2): 8 bytes unless listed
STREAM_SIZES = {2: 12, 0x14: 12, 5: 4, 0xc: 4, 0xd: 4, 0xe: 4, 0x13: 4, 7: 0x24, 0x10: 0x28}
SECTION = 0xd                  # (0xd, a, b): section a; b = 0 and a < 2 select buffer set a (FUN_0010e908, model.md 2.2)


def draw_sections(c, h) -> list[tuple[int, int, int]]:
    """The section tuples (0xd, a, b) of a model's draw stream (header w12 up to the transform stream at w11) as [(position, a,
    b)] in stream order (model.md 2.2 "Draw sections")."""
    w = h['words']
    p, end, out = w[12], w[11], []
    while h['node_start'] <= p < min(end, h['node_end']):
        x = struct.unpack_from('<I', c, p)[0]
        if x & 0xff == SECTION:
            out.append((p, (x >> 8) & 0xff, x >> 16))
        p += STREAM_SIZES.get(x & 0xff, 8)
    return out


def section_at(sections, pos):
    """The section a of the stream's last (0xd, a, b) before `pos` (a draw list's tuple), None before the first."""
    a = None
    for p, s, _b in sections:
        if p > pos:
            break
        a = s
    return a


LIST_SIZES = {1: 4, 2: 0x18, 4: 8, 5: 8, 6: 0x14, 9: 8}     # draw-list command sizes the size byte does not give (FUN_001088e0)
LIST_ENTRY, LIST_TEXTURE, LIST_PROGRAM, LIST_PACKET, LIST_CHAIN, LIST_END = 0x0b, 3, 1, 2, 5, 0
LIST_OWN_ENTRY = 0x0a          # an entry with lighting constants of its own, by a pointer (no arcade fighter or weapon file has one)
# UV animation (stage-geometry.md 4.1, FUN_00108bc8): op 8 hands its offset to the VU1 constants of the draws after it, then
# steps its own floats by dt; the draws of program 5 (the only ones after an op 8) sample (uv + offset) x the bind's UV scale.
# Arg byte 2 = mode, byte 3 = columns; byte 7 != 0 (store into the op instead) never occurs.
LIST_UV_ANIM = 8
UV_ANIM_FLOATS = {0: 4, 1: 3, 2: 5}     # mode 0 scroll {u, v, du, dv}; 1 sprite sheet {t, n, speed}; 2 wave {phase, v, amp, dphase, dv}
LIST_OPS = {LIST_ENTRY, LIST_TEXTURE, LIST_PROGRAM, LIST_PACKET, LIST_CHAIN, LIST_UV_ANIM, LIST_OWN_ENTRY, 4, 6, 7, 9, 0xc}   # FUN_001088e0's cases
PACKET_PTR = 0x14              # op 2 {u8 op, u8 size, u16 arg; f32 x, y, z, r; u32 packet}: the packet's word


def parse_drawlist(c, p, limit):
    """A draw list walked command by command as FUN_001088e0 walks it (`{u8 op, u8 size, u16 arg, payload}`, the sizes the
    size byte does not give in `LIST_SIZES`) up to its op 0; every op 0x0b or 0x0a (the lighting constants) starts an
    **entry** (model.md 2.2):
        op 0x0b  w0 (byte 2 bit 2: an index word follows w1), w1, [idx]: rows of the model's lighting tables
        op 0x0a  w0, w1 = the blob offset of the entry's own constants (`own`), the rest as in op 0x0b
        op 3     w3 (0x06011403; 0x03000c03 without the uv pair), tex ptr, tex ptr (blob offsets of a GS texture descriptor),
                 [f32 u_scale, f32 v_scale]
        op 8     a UV animation (`uv_anim`: mode, cols, its floats; None when they are all 0)
        op 1     w8 (the micro-program)
        op 5     w9 (0x805), the DMA chain of the skinned packets (`chain`)
        op 2     w9 (its first), one packet each (`packets`: (address, its quad words: the arg)): the section-2 draws
                 (`draw_sections`), drawn on the EE
    Returns (entries, the end); an op FUN_001088e0 does not know ends the walk too."""
    ents: list[dict[str, Any]] = []
    while p + 4 <= limit:
        w = struct.unpack_from('<I', c, p)[0]
        op = w & 0xff
        n = LIST_SIZES.get(op, (w >> 8) & 0xff)
        if op == LIST_END or op not in LIST_OPS or not n or p + n > limit:
            break
        if op in (LIST_ENTRY, LIST_OWN_ENTRY):
            idx = struct.unpack_from('<I', c, p + 8)[0] if op == LIST_ENTRY and (w >> 16) & 4 else None
            ents.append(dict(pos=p, w0=w, w1=struct.unpack_from('<I', c, p + 4)[0], idx=idx, own=op == LIST_OWN_ENTRY,
                             w3=None, tex=None, tex2=None, u=None, v=None, uv_anim=None, w8=0, w9=0, chain=0, packets=[]))
        elif ents and op == LIST_TEXTURE:
            e = ents[-1]
            e['w3'], e['tex'], e['tex2'] = struct.unpack_from('<III', c, p)
            if n >= 0x14:
                e['u'], e['v'] = struct.unpack_from('<ff', c, p + 12)
        elif ents and op == LIST_UV_ANIM and (w >> 16) & 0xff in UV_ANIM_FLOATS:
            mode = (w >> 16) & 0xff
            values = list(struct.unpack_from('<%df' % UV_ANIM_FLOATS[mode], c, p + 8))
            if any(values):
                ents[-1]['uv_anim'] = dict(mode=mode, cols=w >> 24, values=values)
                ents[-1]['uv_at'] = p + 8
        elif ents and op == LIST_PROGRAM:
            ents[-1]['w8'] = w
        elif ents and op == LIST_CHAIN:
            ents[-1]['w9'], ents[-1]['chain'] = w, struct.unpack_from('<I', c, p + 4)[0]
        elif ents and op == LIST_PACKET:
            e = ents[-1]
            e['w9'] = e['w9'] or w
            e['packets'].append((struct.unpack_from('<I', c, p + PACKET_PTR)[0], w >> 16))
        p += n
    return ents, p


def walk_chain(c, p, lim=4000):
    """Walk a DMA chain, return [(addr, qwc)] of `ref` tags (id 3)."""
    out = []
    stack = []
    for _ in range(lim):
        if p < 0 or p + 16 > len(c) or p % 16:
            break
        w0, w1 = struct.unpack_from('<II', c, p)
        idn = (w0 >> 28) & 7
        q = w0 & 0xffff
        if idn == 3:
            out.append((w1, q))
        if idn in (0, 7):
            break
        if idn == 1:
            p += 16 + q * 16
        elif idn == 2:
            p = w1
        elif idn in (3, 4):
            p += 16
        elif idn == 5:
            stack.append(p + 16)
            p = w1
        elif idn == 6:
            if not stack:
                break
            p = stack.pop()
    return out


# ------------------------------------------------------------------------------------------------ VIF packets
VU_BIG = 1e15                          # what `vu_numbers` puts for them: its square is still a float32


def vu_numbers(a):
    """Floats as the VU reads them: it knows no NaN and no infinity, a word of exponent 255 is a number of 2^128 and above of its
    sign.  They go out as +-VU_BIG, which keeps a normal's direction.  Normals of 0xffc00000 x 3 occur in 0414's skinned node 162
    (twelve, on fifteen triangles of a few cm²), in 27 CHAR files (Rock's 0050 .. 0055, 0117 / 0119 / 0121, ..) and 6 WEAP files: the
    game's lights saturate on them or leave the ambient light alone, by the side they point to [C picture, `s0428_300`]."""
    return np.where(np.isfinite(a), a, np.where(np.signbit(a), -VU_BIG, VU_BIG))


def parse_pkt_skinned(c, a) -> dict[str, Any]:
    """Type 1 packet (textured, skinned): `00000000 00000000 STCYCL(1,1) UNPACK V4-32 @0x8000 num=N` then
    GIF tag qw (NLOOP = vertex count, PRIM word, REGS 0x412 = ST,RGBAQ,XYZ2) and vertex records:
        1..n x { qw pos.xyz + weight(w) ; qw normal.xyz + (flags: bit15 = last influence, (flags & 0x7fff) >> 2 = palette slot) }
        qw uv(u,v,1.0, adc 0|1)   qw rgba as floats (128.0 = 1.0)
    `flip`: the GIF tag's word 3 (0 or 1), the strip's starting order for the culled micro-programs (`vu_strip_triangles`)."""
    stc, un = struct.unpack_from('<II', c, a + 8)
    if stc != 0x01000101 or (un >> 24) != 0x6c:
        raise ModelError('not a skinned packet')
    num = (un >> 16) & 0xff
    g = a + 16
    nloop = struct.unpack_from('<I', c, g)[0] & 0x7fff
    prim = struct.unpack_from('<I', c, g + 4)[0]
    flip = struct.unpack_from('<I', c, g + 12)[0] & 1
    nqw = num - 1
    arr = np.frombuffer(c, dtype='<u4', count=nqw * 4, offset=g + 16).reshape(nqw, 4)
    f = arr.view('<f4')
    verts = []
    i = 0
    while i < nqw:
        parts = []
        while True:
            if i + 1 >= nqw:
                raise ModelError('truncated vertex')
            fl = int(arr[i + 1, 3])
            parts.append((f[i, :3].copy(), float(f[i, 3]), vu_numbers(f[i + 1, :3]), (fl & 0x7fff) >> 2))
            i += 2
            if fl & 0x8000:
                break
        if i + 2 > nqw:
            raise ModelError('truncated vertex tail')
        verts.append(dict(parts=parts, uv=f[i, :2].copy(), adc=int(arr[i, 3]), col=f[i + 1, :4].copy()))
        i += 2
    if len(verts) != nloop or i != nqw:
        raise ModelError('vertex count mismatch')
    return dict(nloop=nloop, prim=prim, verts=verts, flip=flip)




def parse_pkt_rigid(c, a, qwc):
    """Type 2 packet (rigid / un-skinned vertices): `STCYCL(1,1) UNPACK(1 qw @0x8000)` = GIF tag at stream word 2,
    then `STCYCL(CL=4, WL=1)` and four UNPACKs that interleave their data with stride 4 quadwords:
        V4-32 @3  -> n x (x, y, z, u32 flags: bit15 = ADC, 0x0ff0 constant)   positions
        V3-32 @4  -> n x normal xyz
        S-32  @2  -> n x f32: the vertex colour (an S-32 unpack fills x, y, z, w; 128.0 = 1.0; row 1 of the lit programs), or
        V4-32 @2  -> n x (r, g, b, a) (5,421 packets: a grey RGB with alpha 128; model.md 3.2)
        V2-32 @1  -> n x (u, v)
    `flip`: bit 0 of the GIF tag's word 3 (REGS high: 0xe / 0xf), the strip's starting order for the culled micro-programs
    (`vu_strip_triangles`).  Returns dict(nloop, prim, pos, nrm, uv, adc, col, flip) or raises ModelError."""
    w = struct.unpack_from('<8I', c, a)
    if w[0] != 0x01000101 or (w[1] >> 24) != 0x6c or (w[1] & 0xffff) != 0x8000 or w[6] != 0x01000104:
        raise ModelError('not a rigid packet')
    nloop = w[2] & 0x7fff
    prim = w[3]
    end = a + qwc * 16
    p = a + 24
    arrs = {}
    while p + 4 <= end:
        imm, num, cmd = struct.unpack_from('<HBB', c, p)
        p += 4
        if cmd == 0 or cmd == 1:
            continue
        if (cmd & 0x60) != 0x60:
            raise ModelError('unexpected VIF cmd %#x' % cmd)
        fmt = cmd & 0xf
        vn = (fmt >> 2) + 1
        vl = (32, 16, 8, 5)[fmt & 3]
        if vl != 32:
            raise ModelError('unsupported unpack width')
        nb = vn * 4 * num
        arrs[imm & 0x3ff] = (vn, np.frombuffer(c, dtype='<u4', count=vn * num, offset=p).reshape(num, vn))
        p += nb
    if 3 not in arrs or arrs[3][1].shape[0] != nloop:
        raise ModelError('rigid packet without positions')
    pos = arrs[3][1]
    out: dict[str, Any] = dict(nloop=nloop, prim=prim, pos=pos[:, :3].view('<f4'), adc=(pos[:, 3] >> 15) & 1, flags=pos[:, 3],
                               flip=w[5] & 1)
    if 4 in arrs:
        out['nrm'] = vu_numbers(arrs[4][1].view('<f4'))
    if 1 in arrs:
        out['uv'] = arrs[1][1].view('<f4')
    if 2 in arrs:
        vn, col = arrs[2]
        if vn not in (1, 4):
            raise ModelError('unsupported colour unpack V%d' % vn)
        col = col.view('<f4')
        out['col'] = np.repeat(col, 4, axis=1) if vn == 1 else col.copy()
    return out


# ------------------------------------------------------------------------------------------------ untextured draws
GIF_AD = 0xe                             # a GIF tag's REGS nibble for A+D writes
REG_TEX0 = (0x06, 0x07)                  # TEX0_1 / TEX0_2
REG_ALPHA_1, REG_TEST_1 = 0x42, 0x47


def state_descriptor(pack: bytes, pos: int) -> dict[str, int | None] | None:
    """The GS state a draw sends from its texture pointer `pos` (pack offset) when that holds no texture (model.md 2.2 "Untextured
    draws"): a PACKED GIF tag (FLG 0, NREG 1, REGS A+D) whose writes set ALPHA_1 / TEST_1 and no TEX0, dict(alpha, test) of them
    (None for a register it leaves), else None.  Its packets draw with TME off (PRIM 0x6c), coloured by the vertices alone [C data:
    every such pointer of the DVD's 555 models, 244 draws: NLOOP 2, ALPHA 0x44 or 0x0a, TEST 0x50000]."""
    if pos < 0 or pos + 16 > len(pack):
        return None
    w0, w1, regs = struct.unpack_from('<IIB', pack, pos)
    nloop = w0 & 0x7fff
    if not nloop or (w1 >> 26) & 3 or (w1 >> 28) != 1 or regs & 0xf != GIF_AD or pos + 16 + 16 * nloop > len(pack):
        return None
    r = {}
    for k in range(nloop):
        data, addr = struct.unpack_from('<QQ', pack, pos + 16 + 16 * k)
        r[addr & 0xff] = data
    if any(a in r for a in REG_TEX0) or not (REG_ALPHA_1 in r or REG_TEST_1 in r):
        return None
    return dict(alpha=r.get(REG_ALPHA_1), test=r.get(REG_TEST_1))


# ------------------------------------------------------------------------------------------------ lighting constants
SHADING_VERSION = 9005                  # FUN_001050e8: models above it carry a shading block at header +0x48
SHADING_PTR = 0x48
LIGHT_NO_FOG = 4                        # op 0x0b mode bit: the micro-programs 6 .. 11, without the fog word (root-a4.md 4.2)
LIGHT_AMBIENT, LIGHT_DIFFUSE, LIGHT_SPEC, LIGHT_ENV = 1, 2, 4, 8
LIGHT_BITS = (LIGHT_AMBIENT, LIGHT_DIFFUSE, LIGHT_SPEC, LIGHT_ENV, 0x10)     # draw-list op 0x0b flags, one u16 index each in this order
LIGHT_TABLES = {LIGHT_AMBIENT: 'colours', LIGHT_DIFFUSE: 'colours', LIGHT_SPEC: 'spec'}    # FUN_00109100: the tables of `shading_tables`
# The run-time micro-program tables of op 1 (B03 0x391b80, 4 x 12 words, zero in the image, read from the save states): arg bits
# 0x20 / 0x40 pick the table (bits 5..6), 0x40 the skinned program set B, else set A (model.md 2.2).  Bit 31 of a table word marks the
# micro-programs that drop the triangles facing away from the camera (`fmand` of the screen-space cross product's z sign into the
# ADC bit: set A 493 / 138 / 589 / 237, set B 442 / 182 / 701 / 990 / 1256 / 442): table 1's programs 0, 1, 6, 7 and table 3's 0 .. 5.
CULLED_PROGRAMS = {1: frozenset((0, 1, 6, 7)), 3: frozenset(range(6))}
# op 1's program index (arg bits 0..3) and its sphere environment map, the env pass of the fighters and weapons (`is_extra_pass`)
# and of the stages (stage-geometry.md 4.2, a4_parse.block_states)
PROGRAM_INDEX, PROGRAM_ENV = 0xF, 3
PROGRAM_NO_FOG = 6                      # arg bit 0x80: the fog-less copies 6 .. 11 of the programs 0 .. 5


def culled_program(arg: int) -> bool:
    """True when op 1's arg (`program_arg`) selects a back-face culled micro-program (`CULLED_PROGRAMS`)."""
    return (arg & 0xf) + (6 if arg & 0x80 else 0) in CULLED_PROGRAMS.get((arg >> 5) & 3, ())


def program_arg(entry) -> int:
    """The arg byte of a draw-list entry's op 1 (`w8`, the VU1 micro-program: bits 0..3 program, 0x20 / 0x40 the table,
    0x80 +6), 0 without op 1."""
    w8 = entry['w8']
    return (w8 >> 16) & 0xff if (w8 & 0xff) == 1 else 0


def is_extra_pass(entry: dict[str, Any]) -> bool:
    """A draw-list entry of VU1 program 3, the sphere env pass (model.md 2.2): w0 0x0089080b, or 0x0489080b with the fog off
    (op 0x0b mode bit 2 and op 1's arg bit 0x80: program 9)."""
    return program_arg(entry) & PROGRAM_INDEX == PROGRAM_ENV


def shading_tables(c) -> dict[str, Any] | None:
    """The model's lighting tables (header +0x48, versions above 9005; FUN_001050e8 points 0x70001c14 / 0x70001c18 /
    0x70001c1c at them): `{u16 counts[4] at +0; u32 ptrs[4] at +0x10}` -> dict(colours = [rgba] (ambient / diffuse, 0x10 each),
    spec = [8 floats] (0x20 each: colour rgb, then the highlight words +0xc..+0x1c), env = [4 floats]) or None."""
    if c[0] * 1000 + c[1] <= SHADING_VERSION:
        return None
    p = struct.unpack_from('<I', c, SHADING_PTR)[0]
    if not p or p + 0x20 > len(c):
        return None
    n = struct.unpack_from('<4H', c, p)
    q = struct.unpack_from('<4I', c, p + 0x10)
    def rows(i, width):
        return [list(struct.unpack_from('<%df' % width, c, q[i] + 4 * width * k)) for k in range(n[i])] if q[i] else []
    return dict(colours=rows(0, 4), spec=rows(1, 8), env=rows(2, 4))


def fogged(w0: int) -> bool:
    """Whether a stage's draws after an op 0x0b (its first word) take the GS fog (root-a4.md 4.2): mode bit 2 clear, which on the
    DVD is always a micro-program 0 .. 5 and a packet whose PRIM has FGE.  The fighter and weapon files read the same, but the
    game's loader takes the fog off their models."""
    return not (w0 >> 24) & LIGHT_NO_FOG


def light_op(c, entry, tables) -> dict[str, Any]:
    """The lighting constants of a draw-list entry (model.md 2.2): op 0x0b `u8 0x0b, size, flags, mode; u16 idx[...]`
    (FUN_00109918 / FUN_00109958 -> FUN_00109100) and the micro-program of its op 1 (`w8`: arg byte 2 = index | 0x20 / 0x40
    table | 0x80 +6; `culled`: its back faces are not drawn, `culled_program`).  Flags 1 ambient, 2 diffuse, 4 specular (colours /
    spec tables), 8 env, 0x10 another table; mode bit 0 doubles the colours (x 1.9921875), bit 1 leaves out the evaluator's ambient,
    bit 2 the fog (`fogged`).  An op 0x0a (`own`) has the same flags and mode and a pointer to the constants themselves, one
    after another in the flags' order (FUN_001098a8 / FUN_001098f0 -> FUN_00108dd0: 0x10 bytes each, the specular 0x20)."""
    w0 = entry['w0']
    flags, mode = (w0 >> 16) & 0xff, w0 >> 24
    arg = program_arg(entry)
    rows: dict[int, list[float] | None] = {}
    if entry.get('own'):
        k = entry['w1']
        for b in LIGHT_BITS:
            if flags & b:
                n = 8 if b == LIGHT_SPEC else 4
                rows[b] = list(struct.unpack_from('<%df' % n, c, k))
                k += 4 * n
    else:
        t, k = tables or {}, entry['pos'] + 4
        for b in LIGHT_BITS:
            if flags & b:
                table, i = t.get(LIGHT_TABLES.get(b), []), struct.unpack_from('<H', c, k)[0]
                rows[b] = table[i] if i < len(table) else None
                k += 2
    return dict(flags=flags, mode=mode, program=(arg & PROGRAM_INDEX) + (PROGRAM_NO_FOG if arg & 0x80 else 0), table=(arg >> 5) & 3,
                culled=culled_program(arg), ambient=rows.get(LIGHT_AMBIENT), diffuse=rows.get(LIGHT_DIFFUSE), spec=rows.get(LIGHT_SPEC))


def strip_triangles(adc, base=0):
    """GS triangle strip with ADC bits (adc[i] == 1 -> vertex does not kick a triangle)."""
    tris = []
    k = 0
    for i, a in enumerate(adc):
        if a:
            k = 0
        elif i >= 2:
            t = (base + i - 2, base + i - 1, base + i)
            if k & 1:
                t = (t[1], t[0], t[2])
            tris.append(t)
            k += 1
    return tris


def vu_strip_triangles(adc, flip, base=0):
    """The GS strip as the back-face culled micro-programs see it (model.md 2.2 "Back-face culling"): they test the screen-space
    cross product of every triangle in an order that alternates with the vertex index across the ADC restarts, starting from the
    packet's `flip` (set A 138: `ilw vi14, 0(vi02)w; iand vi14, vi14, 1`; set B 182: `mtir vi08, vf14w`), and drop the triangle
    whose order turns clockwise on the screen.  The triangle that vertex i kicks comes out with its drawn side counter-clockwise
    (glTF's front): (i - 2, i - 1, i) when i + flip is odd, else (i - 1, i - 2, i)."""
    return [(base + i - 2, base + i - 1, base + i) if (i + flip) & 1 else (base + i - 1, base + i - 2, base + i)
            for i, a in enumerate(adc) if i >= 2 and not a]


# ------------------------------------------------------------------------------------------------ model object
XF_ANIM = 0x12                 # transform stream (anim, 8 bytes), the head of every a5 model's: its animation records (FUN_00105ae0)
XF_NODE, XF_WEIGHT = 1, 0xa    # (1, next): a node's record starts; (0xa, weight): its weight word (float, the tuple's word 1)
# Animation records (FUN_00105ae0; sizes by the relocation FUN_00149fc0): type -> bytes, after a header of ANIM_HEADER bytes
ANIM_RECORD = {1: 0x10, 2: 0x20, 3: 0x20, 4: 0x10, 5: 0x10, 6: 0x20, 7: 0x50, 9: 0x50, 10: 0x40, 0xb: 0x30, 0xc: 0x20, 0xd: 0x10,
               0xe: 0x10, 0xf: 0x10, 0x10: 0x10, 0x11: 0x20, 0x12: 0x30}
ANIM_HEADER = 0x10
ANIM_ROTATION, ANIM_FLICKER, ANIM_FADE = 4, 6, 0xd             # the record types the a5 models use (stage-geometry.md 3.2)
PROG_MIN = 3                   # modifier op: weight min= the operand, a program that starts with a weight op from 2.0
WEIGHT_TABLE = 0x44            # model header: the address of the table of weight words (`weight_words`), 0 none
PROG_LOCAL_MATRIX = 0x41       # modifier op: current := operand x current, the node's own frame first


def _transform_stream(c, h):
    """The transform stream's tuples (header w11, FUN_00104300) as (position, type, word 1), none for a header without one."""
    p = h['words'][XF_STREAM]
    while h['node_start'] <= p < h['node_end'] and c[p]:
        yield p, c[p], struct.unpack_from('<I', c, p + 4)[0]
        p += XF_TUPLE.get(c[p], 8)


def node_programs(c, h) -> dict[int, int]:
    """{(0xb, draw list) tuple position: modifier program address} of the draw nodes that have a program, the skinned ones too
    (whose transform record names no bone: `node_record` finds none).  The transform stream's `(0x13, prog)` stands before the
    node's `(0xa, weight)`, and the draw stream's `(4, p)` points at that weight word."""
    by_weight, prog = {}, None
    for p, t, v in _transform_stream(c, h):
        if t == XF_NODE:
            prog = None
        elif t == XF_PROGRAM:
            prog = v
        elif t == XF_WEIGHT and prog is not None:
            by_weight[p + 4] = prog
    out, weight = {}, None
    p, end = h['words'][DRAW_STREAM], h['words'][XF_STREAM]
    while h['node_start'] <= p < min(end, h['node_end']):
        t = c[p]
        if t == 4:
            weight = struct.unpack_from('<I', c, p + 4)[0]
        elif t == 0xb and weight in by_weight:
            out[p] = by_weight[weight]
        p += STREAM_SIZES.get(t, 8)
    return out


def anim_records(c, h) -> Iterator[tuple[int, int, int]]:
    """(type, channel, offset of its floats) of every animation record of the model's `(0x12, anim)` tuples."""
    for _, t, v in _transform_stream(c, h):
        if t != XF_ANIM:
            continue
        q = v + ANIM_HEADER
        while c[q]:
            yield c[q], c[q + 1], q + 4
            q += ANIM_RECORD[c[q]]


def model_anim(c, h) -> dict[str, dict[int, dict[str, float]]]:
    """The animation records of a model's own `(0x12, anim)` tuple, which the modifier programs' channel operands read
    (FUN_00104300 runs FUN_00105ae0 on it into the frame's channel arrays before the nodes): dict(matrices = {channel: dict(speed,
    angle)} (type 4: a rotation about y, angle += speed x dt, turns), floats = {channel: dict(a, b, t)} (type 6: max(0, a sin(10 t)
    + 1 + b sin(t)), sin of turns, t += dt)).  Type 0xd, the fade by the instance flags (Ivy's weapons 0440 .. 0447), holds 1
    while the instance's flags & 0x16 are clear and is left out; another type or a jittering rotation raises."""
    out: dict[str, dict[int, dict[str, float]]] = dict(matrices={}, floats={})
    for op, ch, at in anim_records(c, h):
        f = struct.unpack_from('<3f', c, at)
        if op == ANIM_ROTATION and c[at - 1] == 0:
            out['matrices'][ch] = dict(speed=f[0], angle=f[1])
        elif op == ANIM_FLICKER:
            out['floats'][ch] = dict(a=f[0], b=f[1], t=f[2])
        elif op != ANIM_FADE:
            raise ModelError('animation record %#x at %#x: not one of the a5 models\'' % (op, at - 4))
    return out


def draw_spin(model, draw: dict[str, Any]) -> tuple[int, dict[str, float]] | None:
    """(matrix channel, its rotation record) of a draw whose node turns by it (op 0x41 on a channel: Yoshimitsu's gears, a5/0086,
    0088, 0090 and their other-language copies), else None."""
    for op, form, k, _flags, *_ in draw.get('modifier') or ():
        if op == PROG_LOCAL_MATRIX and form == 0:
            return k, model.anim['matrices'][k]
    return None


def weight_words(c: bytes) -> list[tuple[int, float | None]]:
    """The weight words a model's scripts can switch (command 4050, formats/motion-commands.md): (address, value) per entry of the
    table +0x44 {count, word pointers}, (0, None) for a null entry; [] without a table."""
    at = struct.unpack_from('<I', c, WEIGHT_TABLE)[0]
    if not 0 < at < len(c) - 4:
        return []
    ptrs = struct.unpack_from('<%dI' % struct.unpack_from('<I', c, at)[0], c, at + 4)
    return [(p, struct.unpack_from('<f', c, p)[0] if p else None) for p in ptrs]


def draw_word(draw: dict[str, Any], words: list[tuple[int, float | None]]) -> int | None:
    """The entry of `weight_words` a draw's node takes its weight from (op 3 on a pointer), else None: a node of weight 0 is not
    drawn.  The table's order is not the draws' (the console's weapon 1267: entry 1 the second node, entry 2 the first)."""
    for op, form, _k, _flags, *at in draw.get('modifier') or ():
        if op == PROG_MIN and form == 1:
            return next((i for i, (p, _) in enumerate(words) if p and p == at[0]), None)
    return None


def draw_flicker(model, draw: dict[str, Any]) -> dict[str, float] | None:
    """The flicker record of a draw whose node's weight reads one (op 3 on a channel: a5/0098, 0100, 0102 and their copies, the
    weapons 0573 and 0584 .. 0589), else None; the weight scales the draw's vertex alphas."""
    for op, form, k, _flags, *_ in draw.get('modifier') or ():
        if op == PROG_MIN and form == 0:
            return model.anim['floats'].get(k)
    return None


class Model:
    """Parsed model blob. Attributes: header h, bones, palettes, draws (list of dict(entry, palette, bone, modifier: its node's
    `modifier_program` or None, skinned, rigid, section: the draw stream section of its list, `draw_sections`)), textures,
    anim (`model_anim`)."""

    def __init__(self, blob):
        self.blob = blob
        self.h = parse_header(blob)
        self.bones = parse_bones(blob, self.h)
        self.palettes, self.draw_lists = scan_nodes(blob, self.h)
        self.anim = model_anim(blob, self.h)
        self.draws = []
        self.stats = collections.Counter()
        self._parse_draws()

    def _parse_draws(self):
        c, h = self.blob, self.h
        sections = draw_sections(c, h)
        programs = node_programs(c, h)
        for pos, ptr in self.draw_lists:
            pal = [p for p in self.palettes if p[0] < pos]
            pal = pal[-1][1] if pal else None
            ents, _ = parse_drawlist(c, ptr, h['node_end'])
            bone, prog = node_record(c, h, pos)
            prog = programs.get(pos, prog)
            modifier = modifier_program(c, prog) if prog is not None else None
            for e in ents:
                d: dict[str, Any] = dict(entry=e, palette=pal, bone=bone, modifier=modifier, skinned=[], rigid=[],
                                         section=section_at(sections, pos))
                for a, q in (walk_chain(c, e['chain']) if e['chain'] else []) + e['packets']:
                    self.stats['packets'] += 1
                    if not (0 < a < len(c) - 64 and a + q * 16 <= len(c)):
                        self.stats['unparsed'] += 1
                        continue
                    try:
                        d['skinned'].append(parse_pkt_skinned(c, a))
                        self.stats['skinned'] += 1
                        continue
                    except ModelError:
                        pass
                    try:
                        d['rigid'].append(parse_pkt_rigid(c, a, q))
                        self.stats['rigid'] += 1
                    except ModelError:
                        self.stats['unparsed'] += 1
                self.draws.append(d)
        self.stats['draws'] = len(self.draws)

    # ---- textures
    def texture_index(self, entry):
        """Material tex pointer (blob offset of a GS texture descriptor) -> descriptor index in the pack."""
        return (entry['tex'] - self.h['pack'])

    def textures(self):
        """Decode the embedded GS texture pack: list of dict(pos, idx, w, h, psm, rgba, raw_alpha, alpha, test, tex1 (, levels,
        raw_levels)); alpha / test = the descriptor's ALPHA_1 / TEST_1 register values (None without), which
        `a4_parse.blend_state` turns into the draw's blend; `levels`: the rgba of levels 1 .. MXL of a mip-mapped one
        (`a2_gstx.mip_images`; a5/0086 and 0266 +0x2b10); raw_alpha / raw_levels: the GS's alpha before the 0x80 -> 255 scaling
        (the glow masks, sc3_gltf.model_glow_masks)."""
        d = self.blob[self.h['pack']:self.h['footer']]
        info = a2_gstx.parse(d)
        vram = a2_gstx.slot_vram(d, info)
        res = []
        for dsc in info['descs']:
            tx = a2_gstx.tex0_fields(dsc['tex0'])
            try:
                im, raw = a2_gstx.decode_both(vram(dsc['slot'], dsc['seg']), tx, dsc['w'], dsc['h'])
            except Exception:  # noqa: BLE001
                im, raw = None, None
            t = dict(pos=dsc['pos'], idx=dsc['idx'], w=dsc['w'], h=dsc['h'], psm=tx['psm'], rgba=im, raw_alpha=raw,
                     alpha=dsc['alpha'], test=dsc['test'], tex1=dsc['tex1'])
            if im is not None and a2_gstx.samples_mips(dsc['tex1']) and dsc['miptbp1'] is not None:
                t['levels'], t['raw_levels'] = a2_gstx.mip_both(vram(dsc['slot'], dsc['seg']), tx, dsc['tex1'], dsc['miptbp1'],
                                                                dsc['w'], dsc['h'])
            res.append(t)
        return res

    def states(self):
        """The untextured draws' GS states (model.md 2.2 "Untextured draws"): list of dict(pos, alpha, test) of the draws' texture
        pointers that hold A+D writes of ALPHA_1 / TEST_1 and no TEX0 (`state_descriptor`), in pack order."""
        pk = self.blob[self.h['pack']:self.h['footer']]
        found = {}
        for d in self.draws:
            pos = self.texture_index(d['entry'])
            if pos not in found:
                found[pos] = state_descriptor(pk, pos)
        return [dict(pos=pos, **st) for pos, st in sorted(found.items()) if st is not None]

    def footer(self):
        f = self.blob[self.h['footer']:self.h['footer'] + 0x20]
        stamp = decode_stamp(f[:8])
        tag = f[8:].split(b'\0')[0].decode('ascii', 'replace')
        return stamp, tag

    # ---- geometry
    def rigid_mesh(self, world=None) -> dict[str, Any]:
        """Mesh of the type-2 (rigid) packets.  Each packet is in the local frame of its node's bone (`node_record`); with
        `world` (4x4 per bone) the vertices are placed, otherwise they stay bone-local (weapons: blade along +X).  The UVs are
        in image units (`packet_uv`: times the draw's `draw_uv_scale`)."""
        P, UV, NR, T, TX = [], [], [], [], []
        n = 0
        for d in self.draws:
            M = None
            if world is not None and d['bone'] is not None and d['bone'] < len(world):
                M = world[d['bone']]
            sc = draw_uv_scale(self, d['entry'])
            for pk in d['rigid']:
                m = len(pk['pos'])
                pos = np.asarray(pk['pos'], float)
                nrm = np.asarray(pk['nrm'], float) if 'nrm' in pk else np.zeros((m, 3))
                if M is not None:
                    pos = pos @ M[:3, :3].T + M[:3, 3]
                    nrm = nrm @ M[:3, :3].T
                P.append(pos)
                UV.append(packet_uv(pk, sc))
                NR.append(nrm)
                tr = strip_triangles(pk['adc'], n)
                T += tr
                TX += [self.texture_index(d['entry'])] * len(tr)
                n += m
        cat = lambda L, k: np.concatenate(L).reshape(-1, k) if L else np.zeros((0, k))
        return dict(pos=cat(P, 3), uv=cat(UV, 2), nrm=cat(NR, 3), tris=np.array(T, dtype=int).reshape(-1, 3), tex=np.array(TX))

    def posed_mesh(self, world=None) -> dict[str, Any]:
        """World-space triangle soup of the skinned packets. world: list of 4x4 per bone (default: bind translations only).
        Returns dict(pos Nx3, uv Nx2, nrm Nx3, tris Mx3, tex M) ; tex = descriptor position (pack-relative) per triangle, uv in
        image units (times the draw's `draw_uv_scale`).  The influence position and normal are stored pre-multiplied by the
        weight, so a vertex is sum(R_i p_i + w_i t_i)."""
        if world is None:
            world = bind_world(self.bones)
        P, UV, NR, T, TX = [], [], [], [], []
        n = 0
        for d in self.draws:
            pal = d['palette']
            sc = draw_uv_scale(self, d['entry'])
            for pk in d['skinned']:
                base = n
                for v in pk['verts']:
                    acc = np.zeros(3)
                    nacc = np.zeros(3)
                    for (pp, w, nn, slot) in v['parts']:
                        if pal is None or slot >= len(pal) or pal[slot] >= len(world) or world[pal[slot]] is None:
                            continue
                        M = world[pal[slot]]
                        acc += M[:3, :3] @ pp + w * M[:3, 3]
                        nacc += M[:3, :3] @ nn
                    ln = np.linalg.norm(nacc)
                    if ln > 0:
                        nacc /= ln
                    P.append(acc)
                    NR.append(nacc)
                    UV.append(np.asarray(v['uv'], float) * sc)
                n += len(pk['verts'])
                tr = strip_triangles([v['adc'] for v in pk['verts']], base)
                T += tr
                TX += [self.texture_index(d['entry'])] * len(tr)
        return dict(pos=np.array(P).reshape(-1, 3), uv=np.array(UV).reshape(-1, 2), nrm=np.array(NR).reshape(-1, 3),
                    tris=np.array(T, dtype=int).reshape(-1, 3), tex=np.array(TX))


def desc_scale(model: Model, pos: int, uv: tuple[float, float]) -> list[float]:
    """UV scale of a bind in units of the TEX0 size (a4_parse.texcoord_scale) for the descriptor at pack offset `pos`."""
    pk = model.blob[model.h['pack']:model.h['footer']]
    nloop = struct.unpack_from('<I', pk, pos)[0] & 0x7FFF
    regs = {struct.unpack_from('<Q', pk, pos + 24 + 16 * k)[0] & 0xFF: struct.unpack_from('<Q', pk, pos + 16 + 16 * k)[0]
            for k in range(nloop)}
    t0 = a2_gstx.tex0_fields(regs.get(0x06) or regs.get(0x07) or 0)
    w, h = struct.unpack_from('<HH', pk, pos + 12)
    return [float(uv[0] * (1 << t0['tw']) / max(w, 1)), float(uv[1] * (1 << t0['th']) / max(h, 1))]


def draw_uv_scale(model: Model, entry: dict[str, Any]) -> np.ndarray:
    """Image-unit factor of a draw's packet UVs: op 3's floats (`desc_scale`; model.md 2.2 "UV scale"), which every VU1 program
    multiplies the ST by (set B `mul.xy vf03, vf03, vf15`, vf15 = the constant block's quadword 18 = 0x700002a0, FUN_0010ac90).
    1 for an env pass (its UVs come from the normals, sc3_gltf.env_keys carries its scale) and for an op 3 without floats (only
    untextured draws have one: the scale they inherit samples nothing) or without an op 3 (`tex` None)."""
    if entry.get('u') is None or entry.get('tex') is None or is_extra_pass(entry):
        return np.ones(2)
    return np.asarray(desc_scale(model, model.texture_index(entry), (entry['u'], entry['v'])))


def packet_uv(pk: dict[str, Any], scale: np.ndarray) -> np.ndarray:
    """A rigid packet's UVs (zeros without them) in image units: times its draw's `draw_uv_scale`."""
    return (pk['uv'][:, :2] if 'uv' in pk else np.zeros((len(pk['pos']), 2))) * scale


def _kabsch(P, Q):
    """Least-squares rigid transform (Kabsch): 4x4 T with P ~ T * Q, or None if ill-posed (the points spread less than
    2 mm RMS across their main axis, so the rotation about it is undetermined)."""
    cp, cq = P.mean(0), Q.mean(0)
    if len(P) < 3 or np.linalg.svd(Q - cq, compute_uv=False)[1] / np.sqrt(len(P)) < 2e-3:
        return None
    U, _, Vt = np.linalg.svd((Q - cq).T @ (P - cp))
    d = np.sign(np.linalg.det(Vt.T @ U.T))
    R = Vt.T @ np.diag([1.0, 1.0, d]) @ U.T
    T = np.eye(4)
    T[:3, :3] = R
    T[:3, 3] = cp - R @ cq
    return T


def _rigid_fit(P, Q):
    """`_kabsch` that also rejects a fit whose error exceeds 0.1 mm (the points are not one rigid set)."""
    T = _kabsch(P, Q)
    if T is None or np.abs(P - (Q @ T[:3, :3].T + T[:3, 3])).max() > 1e-4:
        return None
    return T


def _rotation_between(u, v):
    """Smallest rotation matrix taking unit vector u to unit vector v."""
    c = float(np.dot(u, v))
    k = np.cross(u, v)
    s = np.linalg.norm(k)
    if s < 1e-12:
        if c > 0:
            return np.eye(3)
        k = np.cross(u, [1.0, 0.0, 0.0] if abs(u[0]) < 0.9 else [0.0, 1.0, 0.0])   # 180 degrees about any perpendicular axis
        k /= np.linalg.norm(k)
        return 2.0 * np.outer(k, k) - np.eye(3)
    K = np.array([[0, -k[2], k[1]], [k[2], 0, -k[0]], [-k[1], k[0], 0]]) / s
    return np.eye(3) + s * K + (1 - c) * K @ K


def _constrained_fit(P, W, A0):
    """Transform A (4x4) with W ~ A * P that stays as close to the initial guess A0 as the points allow:
    full rigid fit when the points span a plane, otherwise A0's rotation turned minimally so that the points' main
    axis matches, then the translation."""
    T = _kabsch(W, P)
    if T is not None:
        return T
    A = A0.copy()
    if len(P) >= 2:
        _, s, Vt = np.linalg.svd(P - P.mean(0))
        if s[0] / np.sqrt(len(P)) >= 1e-4:
            ax = Vt[0]
            proj = (P - P.mean(0)) @ ax
            dw = (W - W.mean(0)).T @ proj            # the same axis in world space (sign-consistent)
            if np.linalg.norm(dw) > 1e-9:
                U, _, Vt2 = np.linalg.svd(_rotation_between(A0[:3, :3] @ ax, dw / np.linalg.norm(dw)) @ A0[:3, :3])
                A[:3, :3] = U @ Vt2                  # re-orthonormalise (repeated refinement accumulates rounding)
    A[:3, 3] = np.mean(W - P @ A[:3, :3].T, axis=0)
    return A


SWING_KIND = 11                         # cloth / hair / armour spring bones (model.md 5.2, 5.6)
COLLIDER_KINDS = (12, 13, 18)           # spring colliders: ellipsoid, plane, capsule (model.md 5.6)
SWING_CK_60HZ = struct.unpack('<f', struct.pack('<I', 0x3e276bb5))[0]   # stiffness scale [0x39957c] at 60 Hz (FUN_0013cbc0)
SWING_C1_60HZ = 1.0                                                     # force scale [0x399570] at 60 Hz


def _f32(x):
    """Round to the nearest float32 (the EE computes in single precision)."""
    return float(np.float32(x))


def swing_records(model):
    """Spring bones (kind 11) and spring colliders (kinds 12/13/18) of a model, decoded exactly as the engine's object
    initialisers read the 0x40-byte bone record r (FUN_001cf9d0 / FUN_001cc960, model.md 5.6).  Bone references are bone
    indices.  Returns (springs, colliders): lists of dicts in bone order."""
    c, h, bones = model.blob, model.h, model.bones
    springs, colliders = [], []
    for b in bones:
        if not b['valid'] or b['kind'] not in (SWING_KIND,) + COLLIDER_KINDS:
            continue
        r = c[h['vtx_end'] + b['i'] * 0x40:][:0x40]
        par = b['parent'] if b['parent'] < len(bones) and bones[b['parent']]['valid'] else None
        base = dict(bone=b['i'], name=b['name'], kind=b['kind'], parent=par, t=list(b['t']))
        u16 = lambda o, d=r: struct.unpack_from('<H', d, o)[0]                       # noqa: E731
        s8 = lambda o: struct.unpack_from('<b', r, o)[0]                              # noqa: E731
        if b['kind'] != SWING_KIND:
            q = struct.unpack_from('<3f', r, 0)
            v = struct.unpack_from('<3f', r, 0x30)
            if b['kind'] == 13:                                  # plane: unit normal from +0x00, no rotation
                n = np.asarray(q, float)
                base.update(normal=list(n / np.linalg.norm(n)))
            else:                                                # orientation Euler(+0x20) applied after Euler(+0x00)
                base.update(rot=euler_turns(b['ext']) @ euler_turns(q))
                if b['kind'] == 12:
                    base.update(inv_radii=[abs(_f32(1.0 / x)) if x else float('inf') for x in v])
                else:
                    base.update(capsule=[v[0], v[1]])
            colliders.append(base)
            continue
        flags = r[0x3c]
        el = sorted([_f32(s8(0x35) / 127.0 * 0.25), _f32(s8(0x34) / 127.0 * 0.25)])
        az = sorted([_f32(s8(0x37) / 127.0 * 0.5), _f32(s8(0x36) / 127.0 * 0.5)])
        length = struct.unpack_from('<f', r, 0)[0]
        base.update(rest=euler_turns(b['ext']), length=length, flags=flags,
                    k=_f32(_f32(u16(0x30) / 100000.0) * SWING_CK_60HZ),
                    mode_a=r[0x38], wind=r[0x3b] == 0, el_limits=el, az_limits=az,
                    colliders=[r[4 + i] for i in range(min(r[0x39], 4))],
                    links=[r[8 + i] for i in range(min(r[0x3a], 4))])
        if flags & 4:                                            # extended 0x20-byte record at blob offset u32(+0x0c)
            e = c[struct.unpack_from('<I', r, 0xc)[0]:][:0x20]
            v = u16(2, e) / 10000.0
            base.update(ext_mode=(e[1] != 0) + 1, mode_b=e[0], radius=struct.unpack_from('<f', e, 0x10)[0],
                        wind_weight=_f32(u16(6, e) * 0.00024414062), weight_a=_f32(u16(0x32) / 10000.0),
                        weight_b=_f32(u16(4, e) / 10000.0),
                        damp=_f32(np.exp(np.float32(np.log(np.float32(v))) * np.float32(0.29999998))) if v else 0.0)
        else:
            base.update(ext_mode=0, mode_b=3, radius=length, wind_weight=1.0, weight_a=1.0, weight_b=0.0,
                        damp=_f32(u16(0x32) / 10000.0))
        springs.append(base)
    return springs, colliders


WEAPON_SCALE_SLOT, WEAPON_SCALE_REF = 13, 0.15999998    # momo_r: its x offset / 0.16 (FUN_001c4a48 / FUN_001c4be0)
WEAPON_BIND_FIT = 1e-4                                  # metres (`weapon_bind`)


HITBONE_SIZES = {0: 0x20, 1: 0x28, 2: 0x30}     # record size per shape kind (FUN_001b8600)


def hitbones(chunk):
    """CHAR chunk 1 ('HITBONE', model.md 7.1): the fighter's collision shapes as FUN_001b8600 reads them, records until a
    negative kind: kind 0 sphere (0x20 bytes, FUN_001b98e8: u16 kind, u16 id (bit `id` of the shape mask; its low byte the
    layer), u32 +4, f32 center x, y, z in the frame of matrix-array slot `slot`, f32 radius, f32 weight, u32 slot), kind 1 two
    points on two slots (0x28, FUN_001b9ab8: u16 kind, u16 id, u32 +4, f32 point A, u32 slot A, f32 point B, u32 slot B), kind 2
    a triangle on one slot (0x30, FUN_001b9dc0: three points, u32 slot).  Matrix-array slot = engine bone + 2 (slot 1 the root)."""
    out, o = [], 0
    while o + 4 <= len(chunk):
        kind, sid = struct.unpack_from('<hH', chunk, o)
        if kind < 0 or kind not in HITBONE_SIZES or o + HITBONE_SIZES[kind] > len(chunk):
            break
        r: dict[str, Any] = dict(kind=kind, id=sid, layer=sid & 0xFF, word=struct.unpack_from('<I', chunk, o + 4)[0])
        if kind == 0:
            cx, cy, cz, rad, w = struct.unpack_from('<5f', chunk, o + 8)
            r.update(center=[cx, cy, cz], radius=rad, weight=w, slot=struct.unpack_from('<I', chunk, o + 0x1c)[0])
        elif kind == 1:
            a = struct.unpack_from('<3f', chunk, o + 8)
            b = struct.unpack_from('<3f', chunk, o + 0x18)
            r.update(a=list(a), slot_a=struct.unpack_from('<I', chunk, o + 0x14)[0], b=list(b),
                     slot_b=struct.unpack_from('<I', chunk, o + 0x24)[0])
        else:
            pts = struct.unpack_from('<9f', chunk, o + 8)
            r.update(points=[list(pts[0:3]), list(pts[3:6]), list(pts[6:9])],
                     slot=struct.unpack_from('<I', chunk, o + 0x2c)[0])
        out.append(r)
        o += HITBONE_SIZES[kind]
    return out


def weapon_scale(model):
    """Uniform scale the engine gives the weapon slots 21..29 (model.md 5.5): the fighter's bone table is loaded into a pose
    object whose +0x3c4 = x of the slot-13 translation (`momo_r`, the hip half width) / 0.16; the pose evaluator FUN_001c73a8
    scales the matrices of bones 21..29 by it (times a per-slot vector, 1 in every capture).  1.0 without that bone."""
    for b in model.bones:
        if b['valid'] and b['index'] == WEAPON_SCALE_SLOT and b['kind'] in (0, 2):
            return float(np.float32(np.float32(b['t'][0]) / np.float32(WEAPON_SCALE_REF)))
    return 1.0


TOE_SLOTS = (16, 20)                           # tsumasaki_r / tsumasaki_l (channel records 18 / 22)
TOE_DEFAULT = (0.096, -0.132, 0.0)             # 0x4c3220 / 0x4c3260: their translation in the pose evaluator, x +0x3c4


def bone_translation(b, hip_scale=1.0):
    """Local translation the pose evaluator gives a body bone (FUN_001c5f00): the bone-table translation, except for the toes,
    whose records are filled with `TOE_DEFAULT x +0x3c4` (the hip scale, `weapon_scale`) before the clip channels (which only
    rotate them, type 6): 4 mm off the bone table on 0008 (animation.md 9)."""
    if b.get('kind', 0) in (0, 2) and b.get('index') in TOE_SLOTS:
        return [float(np.float32(v * np.float32(hip_scale))) for v in TOE_DEFAULT]
    return b['t']


BODY_SCALE_SLOT, BODY_SCALE_REF = 1, 0.12999998    # mune2: its x offset / 0.13 = the fighter size +0x3c0 (FUN_001c4a48)


def body_scale(model):
    """Fighter size +0x3c0 (FUN_001c4a48 / FUN_001c4be0): x of the slot-1 translation (`mune2`) / 0.13; it scales the hand IK
    targets of clip slots 23 / 24 (animation.md 4).  1.0 without that bone."""
    for b in model.bones:
        if b['valid'] and b['index'] == BODY_SCALE_SLOT and b['kind'] in (0, 2):
            return float(np.float32(np.float32(b['t'][0]) / np.float32(BODY_SCALE_REF)))
    return 1.0


def ik_mode(weapon):
    """Fighter +0xbe0 (FUN_001ca468): the number of kind-1 bones of the weapon model; 1 (one weapon held with both hands) turns
    the hand IK on (FUN_001c5f00)."""
    return 0 if weapon is None else sum(1 for b in weapon.bones if b['kind'] == 1)


def _influences(model):
    """Per skinned vertex its influences [(bone, p / w)], those of weight 0 and of bones the model does not have left out."""
    bones = model.bones
    n = len(bones)
    return [[(pal[s], pp / w) for (pp, w, nn, s) in v['parts']
             if pal and s < len(pal) and pal[s] < n and bones[pal[s]]['valid'] and w > 1e-6]
            for d in model.draws for pal in (d['palette'],) for pk in d['skinned'] for v in pk['verts']]


def skin_residual(model, B):
    """The largest distance (metres) between two influences of one skinned vertex under the pose B (world 4x4 per bone); a
    pose the skin was authored in gives 0."""
    residual = 0.0
    for ps in _influences(model):
        pts = [B[b][:3, :3] @ p + B[b][:3, 3] for b, p in ps]
        for k in range(1, len(pts)):
            residual = max(residual, float(np.linalg.norm(pts[k] - pts[0])))
    return residual


def weapon_bind(model):
    """The pose a weapon's skinned part was authored in: the bone table's rest (`bind_world`) where the skin agrees with it, else
    the recovered one (`bind_pose`: Night Terror's wings 0592 .. 0597, bent at buki_3 / 4 / 6 / 7, and the prisms that link the parts
    of 0544 .. 0549 and 0551; model.md 5.5)."""
    B = bind_world(model.bones)
    return B if skin_residual(model, B) <= WEAPON_BIND_FIT else bind_pose(model)[0]


def bind_pose(model):
    """Recover the authoring bind pose: world matrices B (one per bone) under which every influence of a skinned vertex
    lands on the same point, B[a] * (p_a / w_a) == B[b] * (p_b / w_b).
    1. Rigid merging: bones start as one component each; the two components with the most shared points that admit a
       rigid fit (Kabsch, >= 3 independent points) are merged, repeatedly.  Merging whole components lets edges that are
       degenerate on their own (2 shared points) contribute to a well-posed fit.
    2. Placement: the component of a hierarchy root keeps that bone at parent * (I | t_bind) (`bind_world`); the others take
       the hierarchy rotation of one of their bones and a translation fitted to the points shared with placed components.
    Returns (B, residual): residual = the largest distance between two influences of one vertex (metres)."""
    bones = model.bones
    n = len(bones)
    acc = collections.defaultdict(lambda: ([], []))
    for ps in _influences(model):
        for i in range(len(ps)):
            for j in range(i + 1, len(ps)):
                (ba, pa), (bb, pb) = ps[i], ps[j]
                if ba > bb:
                    (ba, pa), (bb, pb) = (bb, pb), (ba, pa)
                if ba != bb:
                    acc[(ba, bb)][0].append(pa)
                    acc[(ba, bb)][1].append(pb)
    pairs = {k: (np.array(P), np.array(Q)) for k, (P, Q) in acc.items()}
    comp = {i: i for i in range(n) if bones[i]['valid']}
    members = {i: [i] for i in comp}
    L = {i: np.eye(4) for i in comp}           # bone frame -> component frame

    def to(M, P):
        return P @ M[:3, :3].T + M[:3, 3]

    def correspondences():
        cc = collections.defaultdict(lambda: ([], []))
        for (a, b), (P, Q) in pairs.items():
            ca, cb = comp[a], comp[b]
            if ca == cb:
                continue
            Pa, Qb = to(L[a], P), to(L[b], Q)
            if ca > cb:
                ca, cb, Pa, Qb = cb, ca, Qb, Pa
            cc[(ca, cb)][0].append(Pa)
            cc[(ca, cb)][1].append(Qb)
        return {k: (np.concatenate(P), np.concatenate(Q)) for k, (P, Q) in cc.items()}

    while True:
        best = None
        for (ca, cb), (P, Q) in sorted(correspondences().items(), key=lambda kv: -len(kv[1][0])):
            T = _rigid_fit(P, Q)
            if T is not None:
                best = (ca, cb, T)
                break
        if best is None:
            break
        ca, cb, T = best
        for x in members.pop(cb):
            L[x] = T @ L[x]
            comp[x] = ca
            members[ca].append(x)

    default = bind_world(bones)
    B = [None] * n
    placed = {}                                # component -> component frame to world

    def place(c, A):
        for x in members[c]:
            B[x] = A @ L[x]
        placed[c] = A

    while len(placed) < len(members):
        open_ = [c for c in members if c not in placed]
        cc = correspondences()
        shared = []
        for c in open_:
            pts = []                           # (points in c's frame, the same points in world space)
            for (ca, cb), (P, Q) in cc.items():
                if ca == c and cb in placed:
                    pts.append((P, to(placed[cb], Q)))
                elif cb == c and ca in placed:
                    pts.append((Q, to(placed[ca], P)))
            if pts:
                shared.append((sum(len(p[0]) for p in pts), c, pts))
        hier = [(x, c) for c in open_ for x in sorted(members[c]) if bones[x]['parent'] != 0xff and bones[x]['parent'] < n and B[bones[x]['parent']] is not None]
        if shared:
            _, c, pts = max(shared, key=lambda s: s[0])
        elif hier:
            c, pts = hier[0][1], []
        else:
            c, pts = min(open_, key=lambda c: (min(bones[x]['parent'] != 0xff for x in members[c]), min(members[c]))), []
        anchor = next((x for x in sorted(members[c]) if bones[x]['parent'] != 0xff and bones[x]['parent'] < n
                       and B[bones[x]['parent']] is not None), None)
        if anchor is None:
            anchor = min(members[c], key=lambda x: (bones[x]['parent'] != 0xff, x))
            target = default[anchor]
            assert target is not None                 # members are valid bones, which bind_world places
        else:
            p = bones[anchor]['parent']
            bp = B[p]
            assert bp is not None                     # the anchor was picked with a placed parent
            target = bp @ np.linalg.inv(default[p]) @ default[anchor]
        A = target @ np.linalg.inv(L[anchor])
        if pts:
            P = np.concatenate([q for q, _ in pts])
            W = np.concatenate([w for _, w in pts])
            A = _constrained_fit(P, W, A)
        place(c, A)
    # 3. refinement: block coordinate descent - every component (but the first placed one) is refitted against the current
    #    world position of everything it shares points with, until nothing moves
    cc = correspondences()
    fixed = next(iter(placed))
    for _ in range(200):
        moved = 0.0
        for c in placed:
            if c == fixed:
                continue
            P, W = [], []
            for (ca, cb), (Pc, Qc) in cc.items():
                if ca == c:
                    P.append(Pc)
                    W.append(to(placed[cb], Qc))
                elif cb == c:
                    P.append(Qc)
                    W.append(to(placed[ca], Pc))
            if not P:
                continue
            A = _constrained_fit(np.concatenate(P), np.concatenate(W), placed[c])
            moved = max(moved, float(np.abs(A - placed[c]).max()))
            place(c, A)
        if moved < 1e-9:
            break
    return B, skin_residual(model, B)


def decode_stamp(b8):
    day, mon, year = b8[0], b8[1], struct.unpack_from('<H', b8, 2)[0]
    sec, mn, hr = b8[4], b8[5], b8[6]
    return '%04d-%02d-%02d %02d:%02d:%02d' % (year, mon, day, hr, mn, sec)


def write_obj(path, mesh, mtl_prefix=None, tex_names=None):
    """OBJ with UVs (v flipped) and per-texture groups (usemtl tex_<descriptor pos>)."""
    with open(path, 'w') as f:
        if mtl_prefix:
            f.write('mtllib %s.mtl\n' % mtl_prefix)
        for p in mesh['pos']:
            f.write('v %.5f %.5f %.5f\n' % tuple(p))
        for u in mesh['uv']:
            f.write('vt %.5f %.5f\n' % (u[0], 1.0 - u[1]))
        cur = None
        order = np.argsort(mesh['tex'], kind='stable')
        for ti in order:
            t = mesh['tris'][ti]
            tx = int(mesh['tex'][ti])
            if tx != cur:
                f.write('usemtl tex_%x\n' % tx)
                cur = tx
            f.write('f %d/%d %d/%d %d/%d\n' % (t[0] + 1, t[0] + 1, t[1] + 1, t[1] + 1, t[2] + 1, t[2] + 1))


# ================================================================================================ motion packs
# Channel-type table of the engine (EE address 0x4c30b8, indexed by channel SLOT 0..47). Meaning of the types is
# derived from the decompiled pose evaluator FUN_001c39c8 (see docs/formats/animation.md).
SLOT_TYPES = [0x12, 0x13] + [2, 2, 2, 2, 2, 2, 6, 2, 2, 2, 6, 2, 2, 2, 6, 2, 2, 2, 6, 2, 2] + [0x14, 0x15] + [3, 0x16] * 10
TYPE_SHORTS = {0x12: 0, 0x13: 4, 2: 3, 6: 1, 3: 3, 0x14: 3, 0x15: 3, 0x16: 3, 0xd: 3, 0x11: 3, 0x17: 3}


def parse_motion_pack(c) -> dict[str, Any]:
    """u32 count, u32 stamp, u32 off[count] (table padded to 8 bytes), clips back to back. Returns dict or raises ValueError."""
    if len(c) < 16:
        raise ValueError('short')
    n, stamp = struct.unpack_from('<II', c, 0)
    if n == 0 or n > 4096 or 8 + 4 * n > len(c):
        raise ValueError('bad count')
    offs = list(struct.unpack_from('<%dI' % n, c, 8))
    first = (8 + 4 * n + 7) // 8 * 8
    if offs[0] != first and offs[0] != len(c):
        # leading empty clips repeat the end of the table
        pass
    ends = offs[1:] + [len(c)]
    for i in range(n):
        if offs[i] > ends[i] or ends[i] > len(c) or offs[i] % 8:
            raise ValueError('offsets not monotonic')
    return dict(count=n, stamp=stamp, offsets=offs, ends=ends)


EXTRA_BONES = 9                 # bones 21..29 (WEAP kind-1 bones buki_1..buki_9): extra bone k <- slots 25+2k / 26+2k
EXTRA_FIRST = 21


def clip_header(clip) -> dict[str, Any]:
    """Fixed clip header (28 bytes): u16 frames, u16 hlen (= 2 x shorts per frame), u32 flags, u64 channel mask (slots),
    u8 misc[12]: u16 +0x10 flag word, s8 +0x12..+0x1a = `parents` of the extra bones 21..29 (animation.md 2.2), +0x1b unknown."""
    N, hl, fl, m0, m1 = struct.unpack_from('<HHIII', clip, 0)
    parents = list(struct.unpack_from('<%db' % EXTRA_BONES, clip, 0x12))
    return dict(frames=N, hlen=hl, S=hl // 2, flags=fl, mask=m0 | (m1 << 32), misc=bytes(clip[0x10:0x1c]), parents=parents)


def clip_base_yaw(clip):
    """The body's base turn of a clip in turns: the high nibble of the header word +0x10 in sixteenths (FUN_001c39c8, root channel
    type 0x13: the root slot's rotation = yaw(layer +0x94 + this), which the pose evaluator hands to slots 2 / 14; 0x8000 = half
    a turn on the throws' victim clips, animation.md 2)."""
    return (struct.unpack_from('<H', clip, 0x10)[0] & 0xF000) / 65536.0


WEAPON_LAYER_CHUNK = 9         # a5/0000 (the common KH11 set) chunk 9: per fighter id a one-clip motion pack, the pose layer 5
WEAPON_LAYER_PARENTS = (-3, -2)  # parent bytes that take parent and transform from it (FUN_001c5f00)


def weapon_layer_clip(common, fid):
    """The weapon placement layer of fighter id `fid` (fighter +0x2324): clip 0 of entry `fid` of chunk 9 of a5/0000 (the
    engine's FUN_001e0448 puts it in pose layer 5, fighter +0x1cb0; animation.md 2.4) as raw clip bytes, or None."""
    ch = split(common)
    if len(ch) <= WEAPON_LAYER_CHUNK or not ch[WEAPON_LAYER_CHUNK] or fid is None:
        return None
    c = ch[WEAPON_LAYER_CHUNK]
    n = struct.unpack_from('<I', c, 0)[0]
    if not 0 <= fid < n:
        return None
    o = struct.unpack_from('<I', c, 4 + 4 * fid)[0]
    e = struct.unpack_from('<I', c, 8 + 4 * fid)[0] if fid + 1 < n else len(c)
    if e <= o:
        return None
    sub = c[o:e]
    pk = parse_motion_pack(sub)
    clip = sub[pk['offsets'][0]:pk['ends'][0]]
    return clip or None


def extra_parent_bone(v):
    """Clip parent byte (an index into the engine's matrix list: 0 = fighter placement, 1 = root slot, 2.. = bone + 2) ->
    ('bone', i) / ('root', None) / ('placement', None) / None (negative: -1 none, -2/-3 = taken from the weapon motion layer)."""
    if v < 0:
        return None
    return ('placement', None) if v == 0 else ('root', None) if v == 1 else ('bone', v - 2)


def extra_local(ch, k, unit):
    """Local transform (t, q) of extra bone k (bone 21 + k) from slots 25+2k (type 3 translation) and 26+2k (type 0x16
    rotation) of one frame's channels, or None when the clip does not store them."""
    st, sr = 25 + 2 * k, 26 + 2 * k
    if st not in ch or sr not in ch:
        return None
    return np.asarray(ch[st][1], float) * unit, quat_axis_angle(*ch[sr][1])


def stored_frames(N, flags):
    """Number of stored (key/delta coded) frames, from the time-scaling logic of FUN_001c37b8:
    flags & 4: every 2nd frame, flags & 8: every 4th, flags & 0x10: one extra frame."""
    f = float(N + (1 if flags & 0x10 else 0))
    if flags & 4:
        f = (f + 1.0) * 0.5
    elif flags & 8:
        f = (f + 3.0) * 0.25
    return int(f)           # max index floor(f-1) => count floor(f)  (f non-integer) / f (integer)


class _Bits:
    """MSB-first bit reader over a bytes object (the engine reads big-endian 16-bit words = plain byte order)."""
    __slots__ = ('big', 'nbits', 'pos')

    def __init__(self, b):
        self.big = int.from_bytes(b, 'big')
        self.nbits = len(b) * 8
        self.pos = 0

    def peek(self, n):
        sh = self.nbits - self.pos - n
        if sh < 0:
            return (self.big << -sh) & ((1 << n) - 1)
        return (self.big >> sh) & ((1 << n) - 1)

    def read(self, n):
        v = self.peek(n)
        self.pos += n
        return v


def huffman_table(lens):
    """Canonical code of FUN_001c2fa0: longest codes get the numerically smallest L-bit left-aligned values.
    Returns (L, lut) with lut[v] = (symbol, length) for every L-bit prefix v."""
    L = max(lens)
    if L == 0:
        raise ValueError('empty huffman table')
    lut = [None] * (1 << L)
    base = 0
    for ln in range(L, 0, -1):
        span = 1 << (L - ln)
        for s, l in enumerate(lens):
            if l == ln:
                for v in range(base, min(base + span, 1 << L)):
                    lut[v] = (s, ln)
                base += span
    return L, lut


def decode_group(clip, S, start, nframes, end=None):
    """Decode one group (<= 8 stored frames): S raw little-endian s16 (key frame), then an 18 x 4-bit huffman length table,
    then (nframes-1) frames of S symbols. Symbol s: s<4 -> delta s-2; else read n=s-2 bits b, delta = sext(b,n) ^ (-1<<n).
    Second-order DPCM: acc[c] += delta; value[c] += acc[c] (16-bit wrap). Returns (frames int16 [nframes,S], end_bit_pos)."""
    key = np.frombuffer(clip, dtype='<i2', count=S, offset=start).astype(np.int64)
    frames = np.zeros((nframes, S), dtype=np.int16)
    frames[0] = key
    bitpos = (start + 2 * S) * 8
    if nframes <= 1:
        return frames, bitpos
    data = clip[start + 2 * S: end if end is not None else len(clip)]
    br = _Bits(bytes(data) + b'\0\0\0\0')
    lens = [br.read(4) for _ in range(18)]
    L, lut = huffman_table(lens)
    val = key.copy()
    acc = np.zeros(S, dtype=np.int64)
    for f in range(1, nframes):
        for ch in range(S):
            sym, ln = lut[br.peek(L)]
            br.pos += ln
            n = sym - 2
            if n < 2:
                d = n
            else:
                b = br.read(n)
                s = b - (1 << n) if (b >> (n - 1)) & 1 else b
                d = s ^ (-1 << n)
            a = acc[ch] + d
            acc[ch] = ((a + 32768) & 0xffff) - 32768
        val = ((val + acc + 32768) & 0xffff) - 32768
        frames[f] = val
    return frames, (start + 2 * S) * 8 + br.pos


class Clip:
    """A decoded motion clip. frames: int16 [stored_frames, S] (S shorts per stored frame, channel order = slot order of the
    present slots in `mask`). Use .channels(f) for per-slot values and .sample(t) for playback-rate interpolation helpers."""

    def __init__(self, data, validate=False):
        self.data = data
        hd = clip_header(data)
        self.frames: int = hd['frames']
        self.hlen: int = hd['hlen']
        self.S: int = hd['S']
        self.flags: int = hd['flags']
        self.mask: int = hd['mask']
        self.misc: bytes = hd['misc']
        self.parents: list[int] = hd['parents']
        T = struct.unpack_from('<H', data, 0x1c)[0]
        ent = list(struct.unpack_from('<%dH' % (T // 2), data, 0x1c))
        self.ngroups = len(ent)
        starts = []
        acc = 0
        for g in range(self.ngroups):
            acc += ent[g]
            starts.append(0x1c + acc)
        self.starts = starts
        self.nstored = stored_frames(self.frames, self.flags)
        self.unit = 6.25e-5 if self.flags & 0x4000 else 1e-3      # metres per step of the translation channels
        self.group_bits = []
        fr = []
        left = self.nstored
        for g in range(self.ngroups):
            nf = min(8, left)
            if nf <= 0:
                break
            endb = starts[g + 1] if g + 1 < self.ngroups else len(data)
            f, endbit = decode_group(data, self.S, starts[g], nf, endb)
            fr.append(f)
            left -= nf
            self.group_bits.append((endbit, endb * 8))
        self.decoded = np.concatenate(fr) if fr else np.zeros((0, self.S), np.int16)
        self.complete = (left == 0)
        # sanity: stream of group g must end within the 2-byte word aligned region before the next group
        self.stream_ok = all(0 <= eb - e < 16 + 8 * 8 for e, eb in ((a, b) for a, b in self.group_bits[:-1]))
        # slots present
        self.slots = [s for s in range(64) if (self.mask >> s) & 1]
        self.nshorts = sum(TYPE_SHORTS.get(SLOT_TYPES[s], 0) if s < len(SLOT_TYPES) else 0 for s in self.slots)
        self.layout_ok = (self.nshorts == self.S)

    def channels(self, f):
        """dict slot -> (type, np.array shorts) for stored frame f (valid if layout_ok)."""
        out = {}
        p = 0
        row = self.decoded[f]
        for s in self.slots:
            t = SLOT_TYPES[s]
            n = TYPE_SHORTS[t]
            out[s] = (t, row[p:p + n].astype(float))
            p += n
        return out


def sincos_turns(t):
    return np.sin(2 * np.pi * t), np.cos(2 * np.pi * t)


def quat_axis_angle(a, az, el):
    """Type-2 channel: s16 triple (angle, azimuth, elevation), all in 1/65536 turn. Quaternion (x,y,z,w) = (axis*sin(pi*t), cos(pi*t)),
    axis = (cos(el)cos(az), sin(el), -sin(az)cos(el)) (FUN_00103240 / FUN_00100438)."""
    t = a / 65536.0
    sa, ca = sincos_turns(az / 65536.0)
    se, ce = sincos_turns(el / 65536.0)
    s, c = np.sin(np.pi * t), np.cos(np.pi * t)
    return np.array([ce * ca * s, se * s, -sa * ce * s, c])


def slot_quaternions(ch):
    """Local rotation quaternion per slot for the rotation types (2 = axis-angle, 6 = 1 short about +Z, 0x16 = axis-angle)."""
    q = {}
    for slot, (t, v) in ch.items():
        if t in (2, 0x16):
            q[slot] = quat_axis_angle(*v)
        elif t == 6:
            q[slot] = np.array([0.0, 0.0, np.sin(np.pi * v[0] / 65536.0), np.cos(np.pi * v[0] / 65536.0)])
    return q


def rest_rotations(bones, B):
    """Local rest rotation (3x3) of every bone, taken from the authoring pose B (`bind_pose`): bones a clip does not
    animate (fingers, face, cloth, helper bones and absent body slots) keep the orientation they were modelled in
    (model.md 5.4).  Root bones get their absolute authoring rotation."""
    R = {}
    for b in bones:
        i = b['i']
        if not b['valid'] or i >= len(B) or B[i] is None:
            continue
        p = b['parent']
        M = np.linalg.inv(B[p]) @ B[i] if p != 0xff and p < len(bones) and B[p] is not None else B[i]
        U, _, Vt = np.linalg.svd(M[:3, :3])
        R[i] = U @ Vt
    return R


# ------------------------------------------------------------------------------------------------ helper bones
# Run-time rules of the helper bones (model.md 5.3), from the EE code: FUN_001ca468 builds one constraint object per helper
# (kind 4 FUN_001d10a0, 5 FUN_001d1430, 7 FUN_001d0d90, 8 FUN_001d1720, 9 FUN_001d1918) and FUN_001d0980 runs their update
# methods (FUN_001d11a0, FUN_001d14e0, FUN_001d0e88, FUN_001d17e8, FUN_001d1a28) after the body pose.  Angles are in turns; the
# engine's row-vector matrices are written here as column-vector ones (M_col = M_row^T), so every product keeps its meaning.
HELPER_KINDS = (4, 5, 7, 8, 9)    # __ROT_, __PROT_, __CONST_ .. __ROT_, __SLERP_ .. __I<nn>, __SLERP_ .. __I<nn>_X<mm>


def euler_turns(v):
    """Euler angles in turns (x, y, z) -> rotation Rz(z) Ry(y) Rx(x) (FUN_00101638; the bone rest rotation of +0x20).
    v: (..., 3) -> (..., 3, 3)."""
    v = 2 * np.pi * np.asarray(v, float)
    cx, cy, cz = np.cos(v[..., 0]), np.cos(v[..., 1]), np.cos(v[..., 2])
    sx, sy, sz = np.sin(v[..., 0]), np.sin(v[..., 1]), np.sin(v[..., 2])
    R = np.empty(v.shape[:-1] + (3, 3))
    R[..., 0, 0], R[..., 0, 1], R[..., 0, 2] = cz * cy, cz * sy * sx - sz * cx, cz * sy * cx + sz * sx
    R[..., 1, 0], R[..., 1, 1], R[..., 1, 2] = sz * cy, sz * sy * sx + cz * cx, sz * sy * cx - cz * sx
    R[..., 2, 0], R[..., 2, 1], R[..., 2, 2] = -sy, cy * sx, cy * cx
    return R


def _atan2_turns(y, x):
    return np.arctan2(y, x) / (2 * np.pi)


def euler_decompose(R):
    """Inverse of `euler_turns` with the engine's branches (FUN_00101e48): (..., 3, 3) -> (..., 3) turns."""
    R = np.asarray(R, float)
    z = _atan2_turns(R[..., 1, 0], R[..., 0, 0])
    c, s = np.cos(2 * np.pi * z), np.sin(2 * np.pi * z)
    use_c = np.abs(R[..., 1, 0]) < np.abs(R[..., 0, 0])
    with np.errstate(divide='ignore', invalid='ignore'):
        h = np.where(use_c, R[..., 0, 0] / np.where(use_c, c, 1.0), R[..., 1, 0] / np.where(use_c, 1.0, s))
    out = np.stack([_atan2_turns(R[..., 2, 1], R[..., 2, 2]), _atan2_turns(-R[..., 2, 0], h), z], -1)
    gimbal = (np.abs(R[..., 0, 0]) < 1e-6) & (np.abs(R[..., 1, 0]) < 1e-6)
    if np.any(gimbal):
        g = np.stack([_atan2_turns(-R[..., 1, 2], R[..., 1, 1]), np.where(R[..., 2, 0] < 0, 0.25, -0.25), np.zeros(z.shape)], -1)
        out = np.where(gimbal[..., None], g, out)
    return out


def _x_angle(X):
    """FUN_001d0aa8: the x Euler angle of a relative rotation X (..., 3, 3)."""
    gen = (np.abs(X[..., 0, 0]) >= 1e-6) | (np.abs(X[..., 1, 0]) >= 1e-6)
    return np.where(gen, _atan2_turns(X[..., 2, 1], X[..., 2, 2]), _atan2_turns(-X[..., 1, 2], X[..., 1, 1]))


def _quat_mats(q, normalize=True):
    """(..., 4) quaternions (x, y, z, w) -> (..., 3, 3); normalize=False keeps the engine's raw formula (FUN_00101dd0)."""
    q = np.asarray(q, float)
    if normalize:
        q = q / np.linalg.norm(q, axis=-1, keepdims=True)
    x, y, z, w = q[..., 0], q[..., 1], q[..., 2], q[..., 3]
    R = np.empty(q.shape[:-1] + (3, 3))
    R[..., 0, 0], R[..., 0, 1], R[..., 0, 2] = 1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)
    R[..., 1, 0], R[..., 1, 1], R[..., 1, 2] = 2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)
    R[..., 2, 0], R[..., 2, 1], R[..., 2, 2] = 2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)
    return R


def mats_to_quats(R):
    """(..., 3, 3) rotations -> (..., 4) quaternions (x, y, z, w) with w >= 0 (vectorised `mat_to_quat`)."""
    R = np.asarray(R, float)
    m00, m11, m22 = R[..., 0, 0], R[..., 1, 1], R[..., 2, 2]
    cand = np.stack([1 + m00 + m11 + m22, 1 + m00 - m11 - m22, 1 - m00 + m11 - m22, 1 - m00 - m11 + m22], -1)
    k = np.argmax(cand, -1)
    s = 2.0 * np.sqrt(np.maximum(np.take_along_axis(cand, k[..., None], -1)[..., 0], 1e-300))
    d21, d02, d10 = R[..., 2, 1] - R[..., 1, 2], R[..., 0, 2] - R[..., 2, 0], R[..., 1, 0] - R[..., 0, 1]
    s01, s02, s12 = R[..., 0, 1] + R[..., 1, 0], R[..., 0, 2] + R[..., 2, 0], R[..., 1, 2] + R[..., 2, 1]
    opts = np.stack([np.stack([d21 / s, d02 / s, d10 / s, 0.25 * s], -1),
                     np.stack([0.25 * s, s01 / s, s02 / s, d21 / s], -1),
                     np.stack([s01 / s, 0.25 * s, s12 / s, d02 / s], -1),
                     np.stack([s02 / s, s12 / s, 0.25 * s, d10 / s], -1)], -2)
    q = np.take_along_axis(opts, k[..., None, None], -2)[..., 0, :]
    q /= np.linalg.norm(q, axis=-1, keepdims=True)
    return np.where(q[..., 3:4] < 0, -q, q)


def _slerp_from_identity(q, t):
    """FUN_001006f0 with the identity as the start: shortest arc, (..., 4) -> (..., 4)."""
    q = np.where(q[..., 3:4] < 0, -q, q)
    th = np.arccos(np.clip(q[..., 3], -1.0, 1.0))
    s = np.sin(th)
    small = s < 1e-6
    s = np.where(small, 1.0, s)
    a, b = np.sin((1 - t) * th) / s, np.sin(t * th) / s
    out = b[..., None] * q
    out[..., 3] += a
    lerp = np.concatenate([t * q[..., :3], (1 - t + t * q[..., 3])[..., None]], -1)
    out = np.where(small[..., None], lerp, out)
    return out / np.linalg.norm(out, axis=-1, keepdims=True)


def _parent(bones, i):
    p = bones[i]['parent']
    return p if p != 0xff and p < len(bones) and bones[p]['valid'] else None


def pose_frames(bones, rot, rest=None, helpers=True, need=None):
    """Bone world matrices for n frames at once.  rot: {bone: (n, 4) quaternion} local rotations of the animated bones
    (slots 2..22 = bones 0..20); other bones use `rest` (bone -> 3x3, `rest_rotations`, identity when absent) and the
    bone-table translation.  helpers=True evaluates the helper-bone rules (HELPER_KINDS) like the engine, with their rest
    rotation from the bone record (+0x20).  need: bones to evaluate (default all named bones; dependencies follow lazily).
    Returns {bone: (n, 4, 4)}; the frame of a root bone is the body frame."""
    n = len(next(iter(rot.values()))) if rot else 1
    W = {}
    E = {}

    def ext(i):
        if i not in E:
            E[i] = rest_matrix(bones[i])
        return E[i]

    def rot_of(i):
        return get(i)[:, :3, :3]

    def rel(d, dp):
        """Local rotation of bone d relative to its rest (+0x20), measured against frame dp: E_d^T W[dp]^T W[d]."""
        Pd = rot_of(dp) if dp is not None else np.eye(3)
        return ext(d).T @ (np.swapaxes(Pd, -1, -2) @ rot_of(d))

    def get(i):
        if i in W:
            return W[i]
        b = bones[i]
        p = _parent(bones, i)
        P = get(p) if p is not None else np.broadcast_to(np.eye(4), (n, 4, 4))
        L = np.zeros((n, 4, 4))
        L[:, 3, 3] = 1.0
        L[:, :3, 3] = b['t']
        k = b.get('kind', 0) if helpers else 0
        w0 = b.get('wt', (0.0, 0.0, 0.0))
        if i in rot:
            L[:, :3, :3] = _quat_mats(rot[i])
            M = P @ L
        elif k == 4:                       # __ROT_<driver>__<axis><nn>: a share of one Euler angle of the driver
            d = b['driver']
            ang = euler_decompose(rel(d, _parent(bones, d)))
            share = np.zeros(3)
            share[b['ref_b']] = w0[0]
            L[:, :3, :3] = ext(i) @ euler_turns(ang * share)
            M = P @ L
        elif k == 5:                       # __PROT_X<nn>: keep nn % of the parent's twist about its +X axis
            C = rel(p, _parent(bones, p))
            v = C[..., :, 0]
            f = np.clip(v[..., 0] * 0.5, -0.5, 0.5)
            s = np.sqrt(0.5 - f)
            q = np.stack([np.zeros(n), v[..., 2] * s, -v[..., 1] * s, np.sqrt(f + 0.5)], -1)
            axial = (np.abs(v[..., 1]) < 1e-6) & (np.abs(v[..., 2]) < 1e-6)
            q = np.where(axial[..., None], np.where((v[..., 0] <= 0)[..., None], [0.0, 0.0, -1.0, 0.0], [0.0, 0.0, 0.0, 1.0]), q)
            T = _quat_mats(q, normalize=False) @ C          # the engine's (unnormalised) swing removal
            tw = -(1.0 - w0[0]) * _atan2_turns(T[..., 2, 1], T[..., 2, 2])
            L[:, :3, :3] = euler_turns(np.stack([tw, np.zeros(n), np.zeros(n)], -1))
            A = np.eye(4)
            A[:3, :3] = ext(i)
            M = P @ A @ L
        elif k in (8, 9):                  # __SLERP_<driver>__I<nn>: nn % of the driver rotation (measured against ref_b);
            d = b['driver']                # kind 9 (..._X<mm>) replaces the twist by mm % of the twist of ref_a
            R = _quat_mats(_slerp_from_identity(mats_to_quats(rel(d, b['ref_b'])), w0[0]))
            if k == 9:
                a = b['ref_a']
                ang = euler_decompose(R)
                ang[..., 0] = -w0[1] * _x_angle(np.swapaxes(rel(a, _parent(bones, a)), -1, -2))
                R = euler_turns(ang)
            L[:, :3, :3] = ext(i) @ R
            M = P @ L
        elif k == 7:                       # __CONST_<target>__ROT_<ref>__X<nn>: aim +X at a point of the driver
            d, a = b['driver'], b['ref_b']
            P0 = P[:, :3, :3] @ np.asarray(b['t'], float) + P[:, :3, 3]
            Md = get(d)
            dv = Md[:, :3, :3] @ np.asarray(b['q'][:3], float) + Md[:, :3, 3] - P0
            dv /= np.maximum(np.linalg.norm(dv, axis=-1, keepdims=True), 1e-12)
            A = P[:, :3, :3] @ ext(i)
            dl = np.einsum('nji,nj->ni', A, dv)
            z = _atan2_turns(dl[:, 1], dl[:, 0])
            use_c = np.abs(dl[:, 1]) < np.abs(dl[:, 0])
            with np.errstate(divide='ignore', invalid='ignore'):
                h = np.where(use_c, dl[:, 0] / np.cos(2 * np.pi * z), dl[:, 1] / np.sin(2 * np.pi * z))
            x = w0[0] * _x_angle(np.swapaxes(rel(a, _parent(bones, a)), -1, -2))
            M = np.zeros((n, 4, 4))
            M[:, 3, 3] = 1.0
            M[:, :3, :3] = A @ euler_turns(np.stack([x, _atan2_turns(-dl[:, 2], h), z], -1))
            M[:, :3, 3] = P0
        else:
            if rest is not None and i in rest:
                L[:, :3, :3] = rest[i]
            else:
                L[:, :3, :3] = np.eye(3)
            M = P @ L
        W[i] = M
        return M
    for i in (need if need is not None else [b['i'] for b in bones if b['valid']]):
        get(i)
    return W


def pose_world(bones, ch, rest=None, helpers=True):
    """Bind translations + animated rotations: slots 2..22 drive bones 0..20 (slot = bone + 2).  Bones without an
    animated rotation use `rest` (bone -> 3x3, `rest_rotations`), or identity when it is not given; helper bones follow
    their run-time rules (`pose_frames`).  Returns a list of 4x4 (None for unnamed slots)."""
    rot = {s - 2: q[None] for s, q in slot_quaternions(ch).items() if 2 <= s <= 22}
    W = pose_frames(bones, rot, rest, helpers)
    return [W[i][0] if i in W else None for i in range(len(bones))]


# ================================================================================================ archive level
def is_model_blob(c):
    return len(c) > 0x100 and c[0] == 0x09 and c[2:4] == b'\x1c\x0b'


def is_kh11(c):
    return c[:4] == b'KH11'


KH11_RECORDS, KH11_RECORD_SIZE, KH11_ATTACK_SIZE = 0x28, 0x40, 0x58
NO_ATTACK, DEFENCE_BIT, NEVER = 0xffffffff, 0x1000, 999


def kh11_clip_attacks(c0):
    """Attacks of the motion records of a KH11 chunk 0, by clip (07-fighter-state 5.1 / 5.2, 09-hit-resolution 2): a record's
    clip A id (+0x00) indexes the clips of chunk 1 (206 of 207 attack windows of a5/0608 fit their clip's length) and +0x3c the
    0x58-byte attack array (`+0x10` of the header; bit 0x1000 = the defence array, skipped).  Per clip the distinct attack records
    in motion-record order: {clip: [dict(motion, attack, start, end, mask, speeds (knock-back speeds of groups 0, 1, 5),
    kind (+0x34), flags (+0x32), level (+0x4e), yaw0 (+0x0a), pitch0 (+0x0c))]}."""
    attack_off = struct.unpack_from('<I', c0, 0x10)[0]
    count = sum(struct.unpack_from('<HH', c0, 0x18 + 4 * b)[1] for b in range(4))
    out = {}
    for i in range(count):
        r = KH11_RECORDS + KH11_RECORD_SIZE * i
        if r + KH11_RECORD_SIZE > len(c0):
            break
        clip = struct.unpack_from('<h', c0, r)[0]
        atk = struct.unpack_from('<I', c0, r + 0x3c)[0]
        if clip < 0 or atk == NO_ATTACK or atk & DEFENCE_BIT:
            continue
        a = attack_off + KH11_ATTACK_SIZE * atk
        if a + KH11_ATTACK_SIZE > len(c0):
            continue
        start, end = struct.unpack_from('<2h', c0, a + 0x36)
        if start == NEVER or any(d['attack'] == atk for d in out.get(clip, ())):
            continue
        out.setdefault(clip, []).append(dict(
            motion=i, attack=atk, start=start, end=end, mask=struct.unpack_from('<Q', c0, a)[0],
            speeds=[struct.unpack_from('<h', c0, a + o)[0] for o in (0x08, 0x0e, 0x26)],
            kind=struct.unpack_from('<H', c0, a + 0x34)[0], flags=struct.unpack_from('<H', c0, a + 0x32)[0],
            level=struct.unpack_from('<h', c0, a + 0x4e)[0], yaw0=struct.unpack_from('<h', c0, a + 0x0a)[0],
            pitch0=struct.unpack_from('<h', c0, a + 0x0c)[0]))
    return out


def is_mmp(c):
    return c[:4] == b'mmp\0'


def looks_like_motion_pack(c):
    try:
        pk = parse_motion_pack(c)
    except (ValueError, struct.error):
        return None
    # first non-empty clip must have a plausible header
    for i in range(pk['count']):
        if pk['offsets'][i] != pk['ends'][i]:
            cl = c[pk['offsets'][i]:pk['ends'][i]]
            if len(cl) < 0x20:
                return None
            hd = clip_header(cl)
            if hd['hlen'] % 2 or hd['hlen'] == 0 or hd['frames'] == 0 or hd['frames'] > 4000:
                return None
            T = struct.unpack_from('<H', cl, 0x1c)[0]
            if T < 2 or T % 2:
                return None
            return pk
    return None


def classify_file(chunks):
    """Family of an a5 file from its chunk list."""
    n = len(chunks)
    c0 = chunks[0]
    if n == 10 and is_kh11(c0):
        return 'KH11'
    if n == 10 and is_model_blob(c0):
        return 'CHAR'
    if n == 6 and is_model_blob(c0):
        return 'WEAP'
    return 'OTHER'


def md5(b):
    return hashlib.md5(b).hexdigest()[:8]


def iter_files(d):
    for f in sorted(os.listdir(d)):
        if f.endswith('.bin'):
            yield f[:-4], os.path.join(d, f)


def catalog(d):
    """One row per file: slot, size, family, chunk md5s, model facts."""
    rows = []
    for slot, path in iter_files(d):
        b = pathlib.Path(path).read_bytes()
        ch = split(b)
        fam = classify_file(ch)
        row: dict[str, Any] = dict(slot=int(slot), size=len(b), n=len(ch), family=fam,
                                   hashes=' '.join(md5(c) if c else '-' for c in ch),
                                   sizes=' '.join(str(len(c)) for c in ch))
        if is_model_blob(ch[0]):
            try:
                m = Model(ch[0])
                row.update(model_size=len(ch[0]), bones=sum(1 for x in m.bones if x['valid']),
                           draws=m.stats['draws'], skinned=m.stats['skinned'], rigid=m.stats['rigid'],
                           unparsed=m.stats['unparsed'], build=m.footer()[0], tag=m.footer()[1])
            except Exception as e:  # noqa: BLE001
                row['error'] = str(e)
        rows.append(row)
    return rows


# ================================================================================================ nested motion packs / statistics
def find_motion_packs(chunks, prefix=''):
    """Yield (path, chunk bytes, pack) for every motion pack found in the chunks (depth 1 and nested containers)."""
    for i, c in enumerate(chunks):
        if not c:
            continue
        pk = looks_like_motion_pack(c)
        if pk:
            yield '%s%d' % (prefix, i), c, pk
            continue
        r = parse_container(c, strict=True)
        if r and not is_model_blob(c) and not is_mmp(c):
            for j, s in enumerate(split(c)):
                if not s:
                    continue
                pk = looks_like_motion_pack(s)
                if pk:
                    yield '%s%d.%d' % (prefix, i, j), s, pk


def validate_pack(c, pk, full=True):
    """Decode every clip of a pack; return counters."""
    st = collections.Counter()
    for i in range(pk['count']):
        a, b = pk['offsets'][i], pk['ends'][i]
        if a == b:
            st['empty'] += 1
            continue
        try:
            cl = Clip(c[a:b])
        except Exception:  # noqa: BLE001
            st['error'] += 1
            continue
        st['clips'] += 1
        st['frames'] += cl.frames
        st['layout_ok'] += cl.layout_ok
        st['stream_ok'] += cl.stream_ok and cl.complete
        for e, nb in cl.group_bits[:-1]:
            st['groups_checked'] += 1
            st['groups_exact'] += (0 <= nb - e < 16)
    return st


def cmd_summary(d, full=False):
    fam = collections.Counter()
    tot = collections.Counter()
    packs = collections.Counter()
    clipstat = collections.Counter()
    texstat = collections.Counter()
    for slot, path in iter_files(d):
        b = pathlib.Path(path).read_bytes()
        ch = split(b)
        f = classify_file(ch)
        fam[f] += 1
        if is_model_blob(ch[0]):
            m = Model(ch[0])
            for k, v in m.stats.items():
                tot[k] += v
            tot['models'] += 1
            tot['bones'] += sum(1 for x in m.bones if x['valid'])
            try:
                tx = m.textures()
                texstat['models_with_pack'] += 1
                texstat['textures'] += len(tx)
                texstat['decoded'] += sum(1 for t in tx if t['rgba'] is not None)
            except Exception:  # noqa: BLE001
                texstat['pack_error'] += 1
        for path_, c, pk in find_motion_packs(ch):
            packs[f + ':' + path_.split('.')[0] if '.' not in path_ else f + ':' + path_] += 1
            if full or f == 'KH11':
                for k, v in validate_pack(c, pk).items():
                    clipstat[k] += v
    print('families', dict(fam))
    print('models', dict(tot))
    print('textures', dict(texstat))
    print('motion packs by location', dict(packs))
    print('clips', dict(clipstat))


# ================================================================================================ catalog / CLI
# a1 character ids in file order (docs/data/a1_characters.csv); CHAR block k = (slot - 8) // 6 (mod 30) follows this order [likely]
FIGHTER_IDS = [1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15, 17, 18, 19, 20, 21, 22, 23, 26, 30, 34, 35, 36, 37]
def char_block(slot):
    """(block k, voice half 'A'|'B', costume 0|1, colour 0..2) of a CHAR slot (8..367)."""
    half = 'A' if slot < 188 else 'B'
    r = slot - (8 if slot < 188 else 188)
    return r // 6, half, (r % 6) & 1, (r % 6) >> 1


def kh11_info(c0) -> dict[str, Any]:
    w = struct.unpack_from('<6I', c0, 0)
    n1, n2 = w[3] & 0xffff, w[3] >> 16
    return dict(version=c0[4:8].hex(), build=decode_stamp(c0[4:8] + struct.pack('<I', w[2])),
                records=n1, flags=n2, main=(w[4] != 0xffffffff), t2_off=w[4], data_off=w[5])


KH11_IDS = [1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15, 17, 18, 19, 20, 21, 22, 23, 26, 30, 34, 35, 36, 48]
# the playable roster in CHAR block order (docs/data/characters.csv `roster_idx`): FIGHTER_IDS plus Abyss, Night Terror, Amy
ROSTER_IDS = FIGHTER_IDS + [38, 39, 48]
# sc3_motion_slot's remap of the playable bosses' resource ids (docs/04-content-tables.md 2.2.1): Abyss plays Zasalamel's KH11
# pack, Night Terror Nightmare's, on their own models; their weapon layer stays their own (fighter +0x2324 is not remapped,
# formats/animation.md 2.4), so `boss_motions_name` is the donor's pack exported on the boss's model and layer
MOTION_REMAP = {0x26: 0x24, 0x27: 0x11}


def boss_motions_name(pack: int, fid: int) -> str:
    """File name of the KH11 pack `pack` exported for the remapped boss `fid` (MOTION_REMAP): motions_0635_39.glb."""
    return 'motions_%04d_%02d.glb' % (pack, fid)


def catalog_rows(d):
    rows = []
    last_main_id = ''
    main_idx = 0
    own_weapon = {}                       # WEAP slot -> list of CHAR slots whose chunk 9 is this file
    files = list(iter_files(d))
    whole = {}
    for slot, path in files:
        b = pathlib.Path(path).read_bytes()
        if classify_file(split(b)) == 'WEAP':
            whole[md5(b)] = int(slot)
    for slot, path in files:
        ch = split(pathlib.Path(path).read_bytes())
        if classify_file(ch) == 'CHAR' and ch[9] and md5(ch[9]) in whole:
            own_weapon.setdefault(whole[md5(ch[9])], []).append(int(slot))
    for slot, path in files:
        b = pathlib.Path(path).read_bytes()
        ch = split(b)
        fam = classify_file(ch)
        row: dict[str, Any] = dict(
            slot=int(slot), size=len(b), n_chunks=len(ch), family=fam, role='', fighter_id='', variant='',
            model_bytes='', bones='', draws='', skinned_pkts='', rigid_pkts='', textures='', build='',
            motion_packs='', clips='', chunk_sizes=' '.join(str(len(c)) for c in ch),
            chunk_md5=' '.join(md5(c) if c else '-' for c in ch))
        if fam == 'CHAR':
            k, half, cos, col = char_block(int(slot))
            fid = FIGHTER_IDS[k] if k < len(FIGHTER_IDS) else ''
            row.update(role='fighter model package (model, hitbone, sfx, voice pkg, weapon pkg)', fighter_id=fid,
                       variant='block%d voice%s costume%d colour%d' % (k, half, cos, col))
        elif fam == 'WEAP':
            g, j = (int(slot) - 368) // 8, (int(slot) - 368) % 8
            fid = FIGHTER_IDS[g] if g < len(FIGHTER_IDS) else ''
            use = own_weapon.get(int(slot))
            row.update(role='weapon package' + (' (chunk 9 of %d CHAR files)' % len(use) if use else ' (not embedded in a CHAR file)'),
                       fighter_id=fid, variant='block%d weapon%d' % (g, j))
        elif fam == 'KH11':
            ki = kh11_info(ch[0])
            if ki['main']:
                last_main_id = KH11_IDS[main_idx] if main_idx < len(KH11_IDS) else ''
                main_idx += 1
            row['role'] = ('KH11 main: move scripts + hit tables + motion pack + camera sets' if ki['main'] else
                           'KH11 small: env camera / extra table') + ' records=%d' % ki['records']
            row['fighter_id'] = last_main_id
        else:
            if len(ch) == 10 and not ch[0]:
                row['role'] = 'motion pack only (chunk 1; no chunk 0)'
            elif len(ch) == 10 and ch[0][:3] == b'KH1':
                row['role'] = 'KH10 (older KH header) main data'
            elif len(ch) == 6:
                row['role'] = 'weapon package with old model magic 09 00 1c 08 (model not decoded)'
            else:
                row['role'] = 'other'
        if is_model_blob(ch[0]):
            try:
                m = Model(ch[0])
                tx = m.textures()
                st, _ = m.footer()
                row.update(model_bytes=len(ch[0]), bones=sum(1 for x in m.bones if x['valid']), draws=m.stats['draws'],
                           skinned_pkts=m.stats['skinned'], rigid_pkts=m.stats['rigid'], textures=len(tx), build=st)
            except Exception as e:  # noqa: BLE001
                row['role'] += ' [model parse error: %s]' % e
        packs = list(find_motion_packs(ch))
        if packs:
            row['motion_packs'] = ' '.join(p[0] for p in packs)
            row['clips'] = ' '.join(str(sum(1 for i in range(p[2]['count']) if p[2]['offsets'][i] != p[2]['ends'][i])) for p in packs)
        rows.append(row)
    return rows


def write_csv(rows, path):
    import csv
    cols = ['slot', 'size', 'n_chunks', 'family', 'role', 'fighter_id', 'variant', 'model_bytes', 'bones', 'draws',
            'skinned_pkts', 'rigid_pkts', 'textures', 'build', 'motion_packs', 'clips', 'chunk_sizes', 'chunk_md5']
    with open(path, 'w', newline='') as f:
        w = csv.DictWriter(f, cols)
        w.writeheader()
        for r in rows:
            w.writerow({k: r.get(k, '') for k in cols})


def cmd_model(path, outdir, clip=None):
    """Export a model blob (file with chunk 0 = model, or a raw chunk): bones.csv, textures/*.png, model.obj + .mtl,
    optional pose from clip spec 'packfile:index:frame' (packfile = raw motion-pack chunk file)."""
    from PIL import Image
    b = pathlib.Path(path).read_bytes()
    if not is_model_blob(b):
        b = split(b)[0]
    m = Model(b)
    os.makedirs(outdir, exist_ok=True)
    with open(os.path.join(outdir, 'bones.csv'), 'w') as f:
        f.write('index,name,parent,kind,driver,tx,ty,tz,p0,p1,p2,p3\n')
        for bn in m.bones:
            if bn['valid']:
                f.write('%d,%s,%d,%d,%d,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f\n' % (bn['i'], bn['name'], bn['parent'] if bn['parent'] != 255 else -1,
                        bn['kind'], bn['driver'], *bn['t'], *bn['q']))
    tx = m.textures()
    os.makedirs(os.path.join(outdir, 'textures'), exist_ok=True)
    for t in tx:
        if t['rgba'] is not None:
            Image.fromarray(t['rgba'], 'RGBA').save(os.path.join(outdir, 'textures', 'tex_%x.png' % t['pos']))
    world = None
    if clip:
        pf, ci, fi = clip.split(':')
        cc = pathlib.Path(pf).read_bytes()
        pk = parse_motion_pack(cc)
        cl = Clip(cc[pk['offsets'][int(ci)]:pk['ends'][int(ci)]])
        world = pose_world(m.bones, cl.channels(int(fi)))
    mesh = m.posed_mesh(world)
    rig = m.rigid_mesh(world if world is not None else bind_world(m.bones))
    if len(rig['pos']):
        off = len(mesh['pos'])
        mesh = dict(pos=np.vstack([mesh['pos'], rig['pos']]), uv=np.vstack([mesh['uv'], rig['uv']]), nrm=np.vstack([mesh['nrm'], rig['nrm']]),
                    tris=np.vstack([mesh['tris'], rig['tris'] + off]) if len(mesh['tris']) else rig['tris'],
                    tex=np.concatenate([mesh['tex'], rig['tex']]))
    write_obj(os.path.join(outdir, 'model.obj'), mesh, 'model')
    with open(os.path.join(outdir, 'model.mtl'), 'w') as f:
        for t in tx:
            if t['rgba'] is not None:
                f.write('newmtl tex_%x\nKd 1 1 1\nmap_Kd textures/tex_%x.png\n\n' % (t['pos'], t['pos']))
    print('bones %d, textures %d, vertices %d, triangles %d' % (sum(1 for x in m.bones if x['valid']), len(tx), len(mesh['pos']), len(mesh['tris'])))


def cmd_clip(packfile, index, out):
    """Export one clip as CSV: stored frame, slot, type, raw shorts and decoded quaternion / translation."""
    cc = pathlib.Path(packfile).read_bytes()
    pk = parse_motion_pack(cc)
    cl = Clip(cc[pk['offsets'][index]:pk['ends'][index]])
    with open(out, 'w') as f:
        f.write('# frames=%d stored=%d flags=%#x mask=%#x S=%d layout_ok=%s\n' % (cl.frames, cl.nstored, cl.flags, cl.mask, cl.S, cl.layout_ok))
        f.write('stored_frame,slot,type,qx,qy,qz,qw,v0,v1,v2,v3\n')
        for fi in range(cl.nstored):
            ch = cl.channels(fi)
            q = slot_quaternions(ch)
            for s, (t, v) in ch.items():
                qq = q.get(s, [''] * 4)
                vv = list(v) + [''] * (4 - len(v))
                f.write('%d,%d,%#x,%s,%s\n' % (fi, s, t, ','.join('%.6f' % x if x != '' else '' for x in qq), ','.join(str(int(x)) if x != '' else '' for x in vv)))


def main(argv):
    if len(argv) < 3:
        print(__doc__)
        return 1
    cmd = argv[1]
    if cmd == 'classify':
        fam = collections.Counter()
        for slot, path in iter_files(argv[2]):
            fam[classify_file(split(pathlib.Path(path).read_bytes()))] += 1
        print(dict(fam))
    elif cmd == 'catalog':
        rows = catalog_rows(argv[2])
        write_csv(rows, argv[3] if len(argv) > 3 else 'a5_catalog.csv')
        print(len(rows), 'rows')
    elif cmd == 'model':
        cmd_model(argv[2], argv[3] if len(argv) > 3 else 'out_model', argv[4] if len(argv) > 4 else None)
    elif cmd == 'clip':
        cmd_clip(argv[2], int(argv[3]), argv[4])
    elif cmd == 'summary':
        cmd_summary(argv[2], full=len(argv) > 3)
    else:
        print(__doc__)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
