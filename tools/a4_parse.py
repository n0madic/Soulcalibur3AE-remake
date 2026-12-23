#!/usr/bin/env python3
"""Decoder / exporter / validator for root.olk sub-archive 4 (STAGES / arenas).

See docs/formats/root-a4.md and docs/formats/stage-geometry.md.

a4 holds two kinds of files:
  * 65 stage containers (chunk container, N = 11): chunk 0 = stage model blob (VIF/GIF geometry + GS textures),
    chunk 1 = collision / ring-boundary table, chunk 2 = 5760-byte lighting table, chunk 10 = 'mmp' SPU2 sound bank
  * 116 camera track files (eye/target per frame), at slots K+1 and K+3 after each container at slot K

Usage:
    python3 -I tools/a4_parse.py summary <a4dir>               # validates ALL files, prints coverage statistics
    python3 -I tools/a4_parse.py catalog <a4dir> [out.csv]     # one row per file (docs/data/a4_catalog.csv)
    python3 -I tools/a4_parse.py export  <file> <outdir>       # OBJ+MTL+PNG textures, collision OBJ, wireframe PNG
    python3 -I tools/a4_parse.py track   <file> [csv]          # camera track -> csv
    python3 -I tools/a4_parse.py sheet   <a4dir> <out.png>     # contact sheet of all stage wireframes

<a4dir> holds NNNN.bin files (slot index), e.g. produced by `python3 -I tools/olk.py extract root.olk <dir>`
(then use <dir>/a4).  Library: parse_stage(bytes_of_container) -> dict, parse_track(bytes) -> dict.
"""
import collections
import hashlib
import os
import pathlib
import struct
import sys
import types
from typing import Any

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from chunks import parse_container, split  # noqa: E402
import a2_gstx  # noqa: E402
import mmp_vag  # noqa: E402
import a3_parse  # noqa: E402
import a5_parse  # noqa: E402
from a5_parse import ANIM_HEADER, ANIM_RECORD, DRAW_STREAM, VU_BIG, XF_STREAM, XF_TUPLE, vu_numbers  # noqa: E402,F401

CHUNK_MODEL, CHUNK_COLL, CHUNK_LIGHT, CHUNK_MMP = 0, 1, 2, 10
BPE = {0: 4, 4: 8, 8: 12, 12: 16}          # VIF UNPACK element sizes: S-32, V2-32, V3-32, V4-32


# =============================================================================== model blob header
DRAW_START_WORD = 18                    # header word: end of the command area; from version 9006 the lighting-table header (4.2)


def parse_header(m) -> dict[str, Any]:
    w = struct.unpack_from('<20I', m, 0)
    if m[:1] != b'\x09' or m[2:4] != b'\x1c\x0b':
        raise ValueError('bad model magic')
    return dict(words=list(w), version=w[1] >> 16, node_count=w[2] & 0xFFFF, table_size=w[3], pack_start=w[9],
                table_start=w[10], footer=w[13], draw_start=w[DRAW_START_WORD], size=len(m))


def parse_footer(m, h) -> dict[str, Any]:
    f = m[h['footer']:h['footer'] + 0x40]
    return dict(stamp=mmp_vag.decode_time(f[0:8]), tag=f[8:].split(b'\0')[0].decode('ascii', 'replace'),
                tail=len(m) - h['footer'])


# =============================================================================== VIF vertex packets
def scan_packets(m, lo, hi):
    """Vertex packets:  STCYCL(1,1) UNPACK V4-32 n=1 addr=0  GIFtag  STCYCL(4,1)  UNPACK arrays (addr 1..4)."""
    out = []
    o = lo
    while o + 32 <= hi:
        a, b = struct.unpack_from('<II', m, o)
        if a == 0x01000101 and (b >> 24) == 0x6C and ((b >> 16) & 0xFF) == 1 and (b & 0x3FF) == 0:
            p = _parse_packet(m, o, hi)
            if p:
                out.append(p)
                o = p['end']
                continue
        o += 4
    return out


def _parse_packet(m, s, hi) -> dict[str, Any]:
    tag_lo, tag_hi = struct.unpack_from('<QQ', m, s + 8)
    nloop = tag_lo & 0x7FFF
    pos = s + 24
    arr = {}
    while pos + 4 <= hi:
        v = struct.unpack_from('<I', m, pos)[0]
        cmd, num, imm = v >> 24, (v >> 16) & 0xFF, v & 0xFFFF
        if cmd == 1:                                    # STCYCL
            if (imm >> 8) != 1 or ((imm & 255) == 1 and arr):
                break
            pos += 4
            continue
        if cmd & 0x60 == 0x60 and (imm & 0x3FF) in (1, 2, 3, 4) and num == nloop and (cmd & 0xF) in BPE:
            fmt = cmd & 0xF
            sz = num * BPE[fmt]
            if pos + 4 + sz > hi:
                break
            arr[imm & 0x3FF] = (fmt, np.frombuffer(m, '<u4', count=sz // 4, offset=pos + 4))
            pos += 4 + sz
            continue
        break
    while pos + 4 <= hi and struct.unpack_from('<I', m, pos)[0] == 0:
        pos += 4
    return dict(start=s, end=pos, nloop=nloop, prim=(tag_lo >> 47) & 0x7FF, pre=(tag_lo >> 46) & 1, regs=tag_hi,
                arr=arr)


def packet_mesh(p) -> dict[str, Any] | None:
    """-> dict(pos[n,3], flag[n] (bit15 = ADC), st[n,2]|None, col[n,4]|None, nrm[n,3]|None, tris[(a,b,c)], flip) or None;
    `flip`: bit 0 of the GIF tag's word 3, the strip's starting order for the culled micro-programs
    (`a5_parse.vu_strip_triangles`, model.md 2.2 "Back-face culling")."""
    a = p['arr']
    if 3 not in a or a[3][0] != 12:
        return None
    q = a[3][1].reshape(-1, 4)
    flag = q[:, 3].copy()
    mesh: dict[str, Any] = dict(pos=q[:, :3].view('<f4'), flag=flag, st=None, col=None, nrm=None, flip=(p['regs'] >> 32) & 1)
    if 1 in a and a[1][0] == 4:
        mesh['st'] = a[1][1].view('<f4').reshape(-1, 2)
    if 2 in a:
        f, d = a[2]
        if f == 12:
            mesh['col'] = d.view('<f4').reshape(-1, 4)
        elif f == 0:
            mesh['col'] = np.repeat(d.view('<f4')[:, None], 4, 1)
    if 4 in a and a[4][0] == 8:
        mesh['nrm'] = a[4][1].view('<f4').reshape(-1, 3)
    mesh['tris'] = strip_to_tris(flag)
    return mesh


def strip_to_tris(flag):
    """GS triangle strip with ADC (bit 15 of the 4th word of XYZF2 = 'do not kick'): a vertex kicks a triangle with the previous two
    unless ADC is set; the winding restarts after an ADC vertex."""
    t = []
    last = None
    for i in range(2, len(flag)):
        if int(flag[i]) & 0x8000:
            continue
        w = 0 if (int(flag[i - 1]) & 0x8000 or last is None) else 1 - last
        last = w
        t.append((i - 2, i - 1, i) if w == 0 else (i - 1, i - 2, i))
    return t


# =============================================================================== draw commands
def scan_commands(m, h, packets):
    """Draw list commands live in [0x200, draw_start): u8 op, u8 size, u16 arg, payload.
    op 0x03 (size 0x14) = bind texture {u32 desc_ptr, u32 desc_ptr, f32, f32};  op 0x02 (size 0x18) = draw
    {f32 x,y,z,r (bounding sphere), u32 packet_ptr}.  Returns list of draws with the texture state in force."""
    pstart = {p['start']: p for p in packets}
    tex = []
    draws = []
    for o in range(h['table_start'], h['draw_start'], 4):
        op, sz = m[o], m[o + 1]
        if op == 3 and sz == 0x14:
            a, b, f0, f1 = struct.unpack_from('<IIff', m, o + 4)
            if a == b and h['pack_start'] <= a < h['footer']:
                tex.append((o, a, f0, f1))
        elif op == 2 and sz == 0x18:
            ptr = struct.unpack_from('<I', m, o + 0x14)[0]
            if ptr in pstart:
                draws.append((o, struct.unpack_from('<H', m, o + 2)[0], struct.unpack_from('<4f', m, o + 4), ptr))
    import bisect
    keys = [t[0] for t in tex]
    res = []
    for o, arg, sph, ptr in draws:
        i = bisect.bisect(keys, o) - 1
        t = tex[i] if i >= 0 else None
        res.append(dict(off=o, arg=arg, sphere=sph, packet=ptr, desc=t[1] if t else None,
                        uvscale=(t[2], t[3]) if t else None))
    return res


# =============================================================================== node streams
DRAW_TUPLE = {2: 12, 0x14: 12, 5: 4, 0xc: 4, 0xd: 4, 0xe: 4, 0x13: 4, 7: 0x24, 0x10: 0x28}    # draw tuples (FUN_00149858), others 8
OP_BLOCK, OP_BLOCK_SIZE = 4, 8          # draw-list block start {4, 8, u16, u32 next block}
DRAW_SECTION = 0xd                      # draw tuple (0xd, section, b): negative weights draw only in section 0
DRAW_SKIN = 0x10                        # draw tuple (0x10, n, palette[0x20], pp): skinned packets over a matrix array
DRAW_MODE = 5                           # draw tuple (5, mode): the functions of the lists' ops 1 and 2 after it (FUN_00108800)
# mode bits 1 / 2 choose op 1's: neither = a VU1 program by its arg, 2 = the skinning programs, both = the EE's own programs
# (section 2: every triangle into the effects' ordering table), bit 1 alone = the null program 0xc290019, whatever the arg
MODE_PROGRAM, MODE_NULL = 6, 2


def _matrix(m, a):
    return np.frombuffer(m, '<f4', 16, a).reshape(4, 4).astype(float)


def _xf_tuples(m, h):
    """Transform stream tuples (FUN_00104300): yields (offset, type, value) with the matrix address resolved for the loads
    3 / 0xc / 0x10 and the store 0x11 (0xc: element k, s16, -1 = the identity before the array, of the array *v); the 4-byte
    type 4 has no value word (value 0)."""
    u32 = lambda a: struct.unpack_from('<I', m, a)[0]  # noqa: E731
    p = h['words'][XF_STREAM]
    while m[p]:
        t = m[p]
        v = 0 if t == 4 else u32(p + 4)
        if t == 0xc:
            v = u32(v) + 0x40 * struct.unpack_from('<h', m, p + 2)[0]
        elif t == 0x10:
            v += 0x40 * m[p + 1]
        elif t == 0x11:
            v = u32(v) + 0x40 * m[p + 1]
        yield p, t, v
        p += XF_TUPLE.get(t, 8)


XF_LOADS = (3, 0xc, 0x10)


def node_streams(m, h):
    """Rest-pose world matrix of every draw command (stage-geometry.md 3.2): packets are local to their node and the game
    draws them as `p x world`.  Walks the transform stream (FUN_00104300) for the `(6, p)` world matrices, then the draw
    stream (FUN_00104960): `(1)` starts a draw node, `(4, w)` names its weight word, `(6, p)` loads its matrix, `(0xb, list)`
    draws the op-4 block chain of section 4 with it.  The stage animation `(0x12)` and the modifier programs `(0x13)` are not
    evaluated: every node keeps its rest pose.  Returns {block offset: 4x4 row-vector matrix (translation in row 3)},
    {draw command offset: block offset}, [draw node dict(world, weight, blocks, section)]: `section` = byte 1 of the last
    `(0xd)` tuple before the node's `(4, w)` (0 opaque, 1 the blended layers, 2 the tail); a node with a `(0x10)` tuple also has
    `skin` = dict(palette, array, lists): the draw lists of its `(0xb)` tuples hold skinned packets (`skin_parts`).  A list under
    a `(5, mode)` of the null program (MODE_NULL: 0442's nodes 371 / 372, 0564's 76) draws nothing and is left out; its node
    keeps its number."""
    u32 = lambda a: struct.unpack_from('<I', m, a)[0]  # noqa: E731
    eye = np.eye(4)
    cur, world, stored = eye, {}, {}
    for _, t, v in _xf_tuples(m, h):
        if t == 4:                      # instance matrix slot: a stage instance has none
            cur = eye
        elif t in XF_LOADS:
            cur = stored[v] if v in stored else _matrix(m, v)
        elif t == 0x11:
            stored[v] = cur
        elif t == 6:
            world[v] = cur
    blocks, nodes = {}, []
    node = eye
    section = mode = 0
    p = h['words'][DRAW_STREAM]
    while m[p]:
        t = m[p]
        if t == 1 or (t in (4, 6, 0xb) and not nodes):    # the tuples before the first (1) only set GS state
            node = eye
            nodes.append(dict(world=None, weight=None, blocks=[], section=section))
        if t == DRAW_SECTION:
            section = m[p + 1]
        elif t == DRAW_MODE:
            mode = m[p + 1]
        elif t == DRAW_SKIN:            # FUN_00104960: palette of n slots over the matrix array *pp for the next lists
            nodes[-1]['skin'] = dict(palette=list(m[p + 4:p + 4 + m[p + 1]]), array=u32(p + 0x24), lists=[])
        elif t == 4:                    # FUN_00104960 skips a negative weight outside section 0
            nodes[-1]['weight'] = u32(p + 4)
            nodes[-1]['section'] = section
        elif t == 6:
            v = u32(p + 4)
            node = world[v] if v in world else _matrix(m, v)
            nodes[-1]['world'] = v
        elif t == 0xb and mode & MODE_PROGRAM != MODE_NULL:
            x = u32(p + 4)
            if 'skin' in nodes[-1]:
                nodes[-1]['skin']['lists'].append(x)
            while m[x] == OP_BLOCK and m[x + 1] == OP_BLOCK_SIZE and x not in blocks:
                blocks[x] = node
                nodes[-1]['blocks'].append(x)
                x = u32(x + 4)
        p += DRAW_TUPLE.get(t, 8)
    draw_block = {}
    for b in blocks:                    # the commands of a block run up to the next block start (FUN_001088e0)
        o = b + OP_BLOCK_SIZE
        while o < h['draw_start'] and m[o + 1] and not (m[o] == OP_BLOCK and m[o + 1] == OP_BLOCK_SIZE):
            draw_block[o] = b
            o += m[o + 1]
    return blocks, draw_block, nodes


# Skinned packets (stage-geometry.md 2.1): the draw lists after a (0x10) tuple bind a texture (op 3), select the skinning VU1
# program (op 1) and call a DMA chain (op 5, FUN_0010a378) of `ref` packets, or in section 2, whose packets the EE skins and
# draws itself (FUN_00109820), one op 2 per packet {2, 0x18, u16 qwc; f32 x, y, z, r (all 0); u32 packet}: NOP NOP STCYCL(1,1) UNPACK V4-32 (TOPS), a GIFtag
# (NLOOP vertices, ST RGBAQ XYZ2) and per vertex its influences, 2 qw each {f32 x, y, z (bone space, x weight), weight; f32 nx, ny, nz
# (bone space, x weight), u32 4 x palette entry | 0x8000 on the last}, then {f32 s, t, q, u32 1 = no kick (strip start)} and
# {f32 r, g, b, a (128 = 1)}.  The palette's matrices (array `current` + 0x40 x slot) sit at VU addresses 4 k: a vertex is
# `sum (p_i, w_i) x A[palette[k_i]]` in world space, the weight in p_i already (as the fighters', model.md 3.1).
SKIN_LAST, SKIN_INDEX, SKIN_NO_KICK = 0x8000, 0x7FFF, 1
DMA_REF, DMA_CNT, DMA_RET = 3, 1, 6
VIF_UNPACK_V4_32 = 0x6C


def _skin_packet(m, a, qwc) -> dict[str, Any]:
    """One skinned packet -> dict(counts, slots, weights, pos, nrm, st, adc, col, flip) (influence arrays flattened; `flip` as
    `packet_mesh`'s: the word vf14.w of the culled programs)."""
    p, end = a, a + 16 * qwc
    while p < end and m[p + 3] != VIF_UNPACK_V4_32:
        p += 4
    if p >= end:
        raise ValueError('skinned packet at 0x%x: no UNPACK' % a)
    q = p + 4
    nloop, flip = struct.unpack_from('<I', m, q)[0] & 0x7FFF, struct.unpack_from('<I', m, q + 12)[0] & 1
    k = q + 16
    counts, slots, w, pos, nrm, st, adc, col = [], [], [], [], [], [], [], []
    for _ in range(nloop):
        n = 0
        while True:
            x, y, z, wt = struct.unpack_from('<4f', m, k)
            nx, ny, nz = struct.unpack_from('<3f', m, k + 16)
            tag = struct.unpack_from('<I', m, k + 28)[0]
            slots.append((tag & SKIN_INDEX) // 4)
            w.append(wt)
            pos.append((x, y, z))
            nrm.append((nx, ny, nz))
            n += 1
            k += 32
            if tag & SKIN_LAST:
                break
        s_, t_, _, fl = struct.unpack_from('<3fI', m, k)
        st.append((s_, t_))
        adc.append(bool(fl & SKIN_NO_KICK))
        col.append(struct.unpack_from('<4f', m, k + 16))
        counts.append(n)
        k += 32
    if k > end:
        raise ValueError('skinned packet at 0x%x overruns its %d quad words' % (a, qwc))
    return dict(counts=np.array(counts), slots=np.array(slots), weights=np.array(w), pos=np.array(pos).reshape(-1, 3),
                nrm=vu_numbers(np.array(nrm).reshape(-1, 3)), st=np.array(st).reshape(-1, 2), adc=np.array(adc), col=np.array(col).reshape(-1, 4), flip=flip)


def skin_parts(m, skin):
    """The skinned packets of a draw node's `skin` (node_streams): [dict(desc, uvscale, packet, off (its op 5 or op 2), uv_anim, +
    its `draw_state` + _skin_packet)] in draw order, with the texture bound by the list's last op 3 before the chain and the op 8 of
    the list, which steps every time it is walked (the lists hold no op 6) [C data: the 65 stages' op 8 / 9]."""
    u32 = lambda a: struct.unpack_from('<I', m, a)[0]  # noqa: E731
    tables = a5_parse.shading_tables(m)
    parts, desc, uvscale = [], None, None
    for p in skin['lists']:
        w8, lop, uv = None, None, None
        while m[p]:
            op = m[p]
            if op == 3:
                desc = u32(p + 4)
                uvscale = struct.unpack_from('<2f', m, p + 12)
            elif op == OP_PROGRAM:
                w8 = u32(p)
            elif op == OP_LIGHTS:
                lop = p
            elif op == a5_parse.LIST_UV_ANIM:
                uv = _uv_anim(m, p)
            elif op in (2, 5):
                state = dict(draw_state(m, w8, lop, tables), off=p, uv_anim=dict(uv, sphere=None, table=False) if uv else None)
                def packet(addr, qwc, state=state):
                    parts.append(dict(_skin_packet(m, addr, qwc), **state, desc=desc, uvscale=uvscale, packet=addr))
                if op == 2:
                    packet(u32(p + 0x14), struct.unpack_from('<H', m, p + 2)[0])
                c = u32(p + 4)
                while op == 5:
                    tag, addr = struct.unpack_from('<II', m, c)
                    kind = tag >> 28 & 7
                    if kind == DMA_REF:
                        packet(addr, tag & 0xFFFF)
                        c += 16
                    elif kind == DMA_CNT:
                        c += 16 + 16 * (tag & 0xFFFF)
                    elif kind == DMA_RET:
                        break
                    else:
                        raise ValueError('skinned chain at 0x%x: DMA tag %d' % (c, kind))
            p += a5_parse.LIST_SIZES.get(op, m[p + 1])
    return parts


BONE_TABLE = 8                                 # header word: the model's own bone table (0x40-byte records, model.md 5.1)


def spring_sets(m, h) -> list[dict[str, Any]]:
    """The stage's springs (stage-geometry.md 3.2 "Springs"): per transform tuple (0xb; pp, state), which runs the fighters' spring
    solver (FUN_001d0958) over the matrix array *pp, a dict(array=pp, buffers = the array's buffers, the table of the (0xf; pp,
    table) tuple that steps through them, model = the model's bone table as `a5_parse.swing_records` reads it: bone i = element i,
    its kind-11 bones the springs, the others filled by the (0x11) stores).  A set no draw reads (0592's four bones, whose array
    holds zeros and is stored nowhere) is left out."""
    tuples = list(_xf_tuples(m, h))
    read = {n['skin']['array'] for n in node_streams(m, h)[2] if 'skin' in n}
    tables = {struct.unpack_from('<I', m, p + 4)[0]: (m[p + 1], struct.unpack_from('<I', m, p + 8)[0])
              for p, t, _ in tuples if t == 0xf}
    count, start = h['words'][2] >> 16, h['words'][BONE_TABLE]
    sets = []
    for p, t, _ in tuples:
        pp = struct.unpack_from('<I', m, p + 4)[0] if t == 0xb else None
        if pp not in read:
            continue
        n, table = tables[pp]
        bones = a5_parse.parse_bones(m, dict(vtx_end=start, pack=start + 0x40 * count))
        sets.append(dict(array=pp, buffers=list(struct.unpack_from('<%dI' % n, m, table)),
                         model=types.SimpleNamespace(blob=m, h=dict(vtx_end=start), bones=bones)))
    return sets


def array_range(m, springs, pp) -> tuple[int, int]:
    """The file range of the matrix array *pp from the element before its first one to the end of its last buffer: two buffers for a
    gimmick object's (3.1: `current` alternates between base and end), those of its set for the springs' (`springs`: `spring_sets`)."""
    for s in springs:
        if s['array'] == pp:
            size = 0x40 * len(s['model'].bones)
            return min(s['buffers']) - 0x40, max(s['buffers']) + size
    first, base, end = struct.unpack_from('<3I', m, pp)
    return min(first, base) - 0x40, end + (end - base)


def spring_rest(m, spring_set) -> list[np.ndarray]:
    """The array of a `spring_sets` entry after the pass of the stage's load (FUN_00149320): the stored elements as the file holds
    them, every spring at its rest under its parent.  4x4 row-vector matrices, element i = bone i."""
    out = [_matrix(m, spring_set['buffers'][0] + 0x40 * i) for i in range(len(spring_set['model'].bones))]
    for s in a5_parse.swing_records(spring_set['model'])[0]:
        rest = np.eye(4)
        rest[:3, :3] = np.asarray(s['rest']).T
        rest[3, :3] = s['t']
        out[s['bone']] = rest if s['parent'] is None else rest @ out[s['parent']]
    return out


def skin_pose(m, skin, part, pose=None):
    """World positions and normals of a skinned part: sum (p_i, w_i) x A_k, A = the array's file pose (`current` of the file) or
    `pose`, its elements (`spring_rest`)."""
    first = struct.unpack_from('<I', m, skin['array'])[0]
    mats = np.array([_matrix(m, first + 0x40 * s) if pose is None else pose[s] for s in skin['palette']]).reshape(-1, 4, 4)
    M = mats[part['slots']]
    p = np.einsum('ni,nij->nj', part['pos'], M[:, :3, :3]) + M[:, 3, :3] * part['weights'][:, None]
    n = np.einsum('ni,nij->nj', part['nrm'], M[:, :3, :3])
    vert = np.repeat(np.arange(len(part['counts'])), part['counts'])
    pos, nrm = np.zeros((len(part['counts']), 3)), np.zeros((len(part['counts']), 3))
    np.add.at(pos, vert, p)
    np.add.at(nrm, vert, n)
    return pos, nrm


ANIM_ZONE, ANIM_ZONE_BASE = 8, 0x10            # record 8 is 0x10 + 0x40 n bytes (n = byte 4), the others ANIM_RECORD's
OCC_QUAD, OCC_VERSION = 0x50, 9000             # occluder quad size for model versions > 9000 (FUN_00107120: b0 * 1000 + b1)


def anim_records(m, a):
    """Record bytes of the stage animation at `a` (header {u32, floats, vec4s, matrices}), up to and with the op-0 terminator."""
    q = a + ANIM_HEADER
    while m[q]:
        n = ANIM_ZONE_BASE + 0x40 * m[q + 4] if m[q] == ANIM_ZONE else ANIM_RECORD.get(m[q])
        if n is None:
            raise ValueError('unknown stage animation record %#x at %#x' % (m[q], q))
        q += n
    return bytes(m[a + ANIM_HEADER:q + 1])


NODE_MOTION = 5                                # node record kind of the instance motion (FUN_00162cc8)


def instance_motions(m, h):
    """Instance-motion records (node record kind 5, one on 13 stages): {u8 5, u8, u8, u8, u8, u8 floats, u8 vec4s, u8 matrices;
    u32 animation records; u32 modifier program; u32 matrix pair}.  Every frame FUN_00162cc8 runs the records (FUN_00105ae0,
    own channels) and the program (FUN_00106af8, weight 1, forced) on an identity matrix M and writes M and its rigid inverse
    to the pair (+0, +0x40); node programs read the pair through pointer operands, and the (0xd) tuple of the transform stream
    points at it.  The game also hands M / M^-1 to the rest of the scene (DAT_00398a08 + 0x414 / 0x418) [L]."""
    out = []
    for o in struct.unpack_from('<%dI' % h.get('node_count', 0), m, NODE_TABLE):
        if o + 0x14 <= len(m) and m[o] == NODE_MOTION:
            rec, prog, pair = struct.unpack_from('<3I', m, o + 8)
            out.append(dict(channels=[m[o + 5], m[o + 6], m[o + 7]], records=anim_records(m, rec - ANIM_HEADER), program=prog,
                            pair=pair))
    return out


NODE_MOVER = 3                                 # node record kind of the kind-3 movers (FUN_00162608, stage-geometry.md 3.1)
MOVER_BRANCHES = (0, 1, -1)                    # next-path entries FUN_00162718 takes: loop count, random, fixed (others skipped)


def movers(m, h):
    """Kind-3 movers (node record kind 3, stage-geometry.md 3.1; FUN_00162608 registers them at 0x55bad0 at stage load, the task
    FUN_00162ae0 runs FUN_00162718 on each every frame): {u8 3, u8 id, u16 flags; f32 speed; u32 paths {u8 n, u32 path[n]};
    u32 target (a 4x4 matrix and the position after it); u32 start path}.  A path is {u8 first segment, u8 segments, u8 entries,
    u8; f32 speed; u8 +8, u8 +9 (script id); u32 points, chords, curves (vec4 arrays, w of a point = its speed factor);
    u32 words {u8 n, u32 float[n]}; u32 next[entries] {s8 kind, u8 n, u32 path[n]}}.  Returns [dict(index, id, flags, speed,
    target, start, paths [dict(first, segments, speed, points, chords, curves (segments + 1 vec4s each, flat), words,
    branches [dict(kind, paths)])])], path references as indices into the record's list."""
    u32 = lambda a: struct.unpack_from('<I', m, a)[0]  # noqa: E731
    out = []
    for i, o in enumerate(struct.unpack_from('<%dI' % h.get('node_count', 0), m, NODE_TABLE)):
        if o + 0x14 > len(m) or m[o] != NODE_MOVER:
            continue
        flags, speed = struct.unpack_from('<Hf', m, o + 2)
        plist, target, start = struct.unpack_from('<3I', m, o + 8)
        addrs = [u32(plist + 4 + 4 * k) for k in range(m[plist])]
        paths = []
        for p in addrs:
            n = 4 * (m[p + 1] + 1)
            vecs = [[float(x) for x in struct.unpack_from('<%df' % n, m, a)] for a in struct.unpack_from('<3I', m, p + 0x10)]
            words = u32(p + 0x1c)
            branches = []
            for j in range(m[p + 2]):
                e = u32(p + 0x20 + 4 * j)
                kind = struct.unpack_from('<b', m, e)[0]
                if kind not in MOVER_BRANCHES:
                    raise ValueError('mover path at 0x%x: next-path entry kind %d' % (p, kind))
                branches.append(dict(kind=kind, paths=[addrs.index(u32(e + 4 + 4 * k)) for k in range(m[e + 1])]))
            paths.append(dict(first=m[p], segments=m[p + 1], speed=struct.unpack_from('<f', m, p + 4)[0], points=vecs[0],
                              chords=vecs[1], curves=vecs[2], words=[u32(words + 4 + 4 * k) for k in range(m[words])],
                              branches=branches))
        out.append(dict(index=i, id=m[o + 1], flags=flags, speed=speed, target=target, start=addrs.index(start), paths=paths))
    return out


NODE_GIMMICK = 4                               # node record kind of the gimmick objects (stage-geometry.md 3.1)
GIMMICK_TYPES = 0x20                           # constructor table 0x3dd388: types below 0x20
GIMMICK_GROUPS, GIMMICK_GROUP_CAP = 16, 4      # manager DAT_003dd40c (types 1..4): group tables (FUN_0016ec08 / 0016ef48)
BREAK_GROUPS, BREAK_LEVELS, BREAK_LEVEL_CAP, BREAK_LIST_CAP = 4, 3, 3, 0x28   # manager DAT_003dd410 (type 8), FUN_00170628


def gimmicks(m, h):
    """Gimmick objects (node record kind 4, stage-geometry.md 3.1) in load order (FUN_0016bbd8):
    {u8 4, u8 type, u8 bones, u8 clips; u8 flag, u8 group, u16 level; f32 weight A, f32 weight B; 4x4 matrix; f32 +0x50, +0x54;
    u32 matrix-array header {current, base, end, weight word, 1.0}, ...}.  Returns [dict(index, type, group, level, weight_a,
    weight_b, array, weight_word)]."""
    out = []
    for i, o in enumerate(struct.unpack_from('<%dI' % h.get('node_count', 0), m, NODE_TABLE)):
        if o + 0x5c <= len(m) and m[o] == NODE_GIMMICK and m[o + 1] < GIMMICK_TYPES:
            level, wa, wb = struct.unpack_from('<Hff', m, o + 6)
            arr = struct.unpack_from('<I', m, o + 0x58)[0]
            out.append(dict(index=i, type=m[o + 1], group=m[o + 5], level=level, weight_a=wa, weight_b=wb, array=arr,
                            weight_word=struct.unpack_from('<I', m, arr + 0xc)[0]))
    return out


GIMMICK_PLAYER = 0                             # gimmick type 0: clip player (FUN_0016cce8 -> FUN_0016c160)
GIMMICK_LIGHTED = 7                            # gimmick type 7: a clip player with two point lights at its element 9 (FUN_00165ab0)
GIMMICK_FIGHTER_MARKS = 9                      # gimmick type 9: element pairs at the two fighters (FUN_00171120, update FUN_00170fd0)
MODEL_TABLE = 0x44                             # model header +0x44: [count, word pointers...] (FUN_00170ed0 reads entries 2, 3)
GIMMICK_SWITCHED = 16                          # gimmick type 16: a clip player that plays only while switched on (FUN_0028aec8)
GIMMICK_LAUNCHER = 6                           # gimmick type 6: projectile launcher / slots (FUN_0015fc38, `factrl` / `traj`)
LAUNCH_POINT = 0x20                            # +0x5c points {vec4 position, vec4 second vector}
LAUNCH_BONE = 0x40                             # +0x60 bone table entries: Euler a (turns) +0x00, translation +0x10, Euler b +0x20


GIMMICK_BAT = 12                               # gimmick type 12: bats (FUN_001610e0, `BatCtrl` / `Bat`)
GIMMICK_FLOCK = 10                             # gimmick type 10: wandering animals (FUN_0016a838 -> FUN_00168ce0, update FUN_00169918)
GIMMICK_WAVE = 5                               # gimmick type 5: splash pieces of the effect-15 controller (FUN_00168ba0)
EFFECT_SPLASH = 15                             # effect object type 15 `ｻﾞﾌﾞﾝﾎﾞｽ` (FUN_00168c50): the cannon shots' paths
WAVE_SLOTS = 4                                 # FUN_00168ba0 registers byte 5 < 4


def _rig(m, o):
    """Bone (slot, parent) list and clips of a gimmick record with a clip list (+0x60 bone table, +0x68 clip list)."""
    nb = m[o + 2]
    bt, lst = struct.unpack_from('<I', m, o + 0x60)[0], struct.unpack_from('<I', m, o + 0x68)[0]
    bones = sorted((m[bt + BONE_ENTRY * k + 0x3e], m[bt + BONE_ENTRY * k + 0x3d] if m[bt + BONE_ENTRY * k + 0x3d] != 0xff else -1)
                   for k in range(nb) if m[bt + BONE_ENTRY * k + 0x3f] < BONE_USED)
    n = struct.unpack_from('<I', m, lst)[0]
    return bones, [gimmick_clip(m, lst + c) for c in struct.unpack_from('<%dI' % n, m, lst + 8)]


def gimmick_bats(m, h):
    """Gimmick type 12 records (bats of 0176 / 0183 / 0190; FUN_00161328 / FUN_00161480 / FUN_00161688): dict(array, base, end,
    weight_word, nbones, a, b (record +8 / +0xc: speed base / random), rate (+0x50), points [8 floats], bones, clips)."""
    out = []
    offs = struct.unpack_from('<%dI' % h.get('node_count', 0), m, NODE_TABLE)
    for g in gimmicks(m, h):
        o = offs[g['index']]
        if g['type'] != GIMMICK_BAT or not m[o + 3]:
            continue
        bones, clips = _rig(m, o)
        pts = struct.unpack_from('<I', m, o + 0x5c)[0]
        _, base, end = struct.unpack_from('<3I', m, g['array'])
        out.append(dict(array=g['array'], base=base, end=end, weight_word=g['weight_word'], nbones=m[o + 2],
                        a=g['weight_a'], b=g['weight_b'], rate=struct.unpack_from('<f', m, o + 0x50)[0],
                        points=[[float(x) for x in struct.unpack_from('<8f', m, pts + LAUNCH_POINT * i)]
                                for i in range(m[o + 4] if pts else 0)], bones=bones, clips=clips))
    return out


def gimmick_flock(m, h):
    """Gimmick type 10 records (the animals of 0040 / 0236; FUN_00168d60 / FUN_00169918 / FUN_001695d0) in load order: dict(array,
    base, end, nbones, a, b (record +8 / +0xc: speed and turn speed, 0 = the tables by load index), points [8 floats] (centre,
    radius in point 1 x), bones [(slot, parent)], clips (the first is sampled at the pose indices of the pose scripts))."""
    out = []
    offs = struct.unpack_from('<%dI' % h.get('node_count', 0), m, NODE_TABLE)
    for g in gimmicks(m, h):
        o = offs[g['index']]
        if g['type'] != GIMMICK_FLOCK or not m[o + 3]:
            continue
        bones, clips = _rig(m, o)
        pts = struct.unpack_from('<I', m, o + 0x5c)[0]
        _, base, end = struct.unpack_from('<3I', m, g['array'])
        out.append(dict(array=g['array'], base=base, end=end, nbones=m[o + 2], a=g['weight_a'], b=g['weight_b'],
                        points=[[float(x) for x in struct.unpack_from('<8f', m, pts + LAUNCH_POINT * i)]
                                for i in range(m[o + 4] if pts else 0)], bones=bones, clips=clips[:1]))
    return out


NODE_FILTER = 6                                # node record kind 6: screen filters (FUN_00174608, constructors 0x3dd418[byte 1])
FILTER_GLOW, FILTER_HAZE = 1, 2                # FUN_00174938 (soft glow, FUN_00171aa8) / FUN_00174ba0 (distortion grid, FUN_00173418)


def screen_filters(m, h):
    """Node records of kind 6 (stage-geometry.md 3.1): [dict(type = byte 1, cfg = the 4 words at +0xc (glow: FIX alpha, alpha-test
    reference, blend mode 0x44 / 0x48 / 0x42, blur passes), params = the 8 floats at +0x10 (glow: hue in sixths, saturation, value,
    alpha))]."""
    out = []
    for o in struct.unpack_from('<%dI' % h.get('node_count', 0), m, NODE_TABLE):
        if o + 0x20 <= len(m) and m[o] == NODE_FILTER:
            cfg, prm = struct.unpack_from('<II', m, o + 0xc)
            out.append(dict(type=m[o + 1], cfg=list(struct.unpack_from('<4I', m, cfg)) if cfg else [],
                            params=[float(x) for x in struct.unpack_from('<8f', m, prm)] if prm else []))
    return out


GIMMICK_BREAKABLE = 8                          # gimmick type 8: breakable pieces and their debris (FUN_00170e18)


def gimmick_breakables(m, h):
    """Gimmick type 8 records in load order (stage-geometry.md 3.1, FUN_00170570 / FUN_00170760 and the debris tasks FUN_0016f648 /
    FUN_0016fd48 / FUN_001700e8): dict(group = byte 5, level = u16 +6, array, base, end, weight_word, nbones, a, b (+8 / +0xc: level
    >= 3 weights at load / after a hit; level 1 floor; levels 0 / 1 gravity), pos (+0x40), time (+0x50), speed (+0x54: also the
    hit radius of level >= 3), points [8 floats], bones [[Euler a, translation, Euler b]])."""
    u32 = lambda a: struct.unpack_from('<I', m, a)[0]  # noqa: E731
    out = []
    offs = struct.unpack_from('<%dI' % h.get('node_count', 0), m, NODE_TABLE)
    for g in gimmicks(m, h):
        o = offs[g['index']]
        if g['type'] != GIMMICK_BREAKABLE:
            continue
        pts, bones = u32(o + 0x5c), u32(o + 0x60)
        _, base, end = struct.unpack_from('<3I', m, g['array'])
        out.append(dict(group=g['group'], level=g['level'], array=g['array'], base=base, end=end, weight_word=g['weight_word'],
                        nbones=m[o + 2], a=g['weight_a'], b=g['weight_b'],
                        pos=[float(x) for x in struct.unpack_from('<3f', m, o + 0x40)],
                        time=struct.unpack_from('<f', m, o + 0x50)[0], speed=struct.unpack_from('<f', m, o + 0x54)[0],
                        points=[[float(x) for x in struct.unpack_from('<8f', m, pts + LAUNCH_POINT * i)]
                                for i in range(m[o + 4] if pts else 0)],
                        bones=[[float(x) for x in struct.unpack_from('<12f', m, bones + LAUNCH_BONE * i)]
                               for i in range(m[o + 2] if bones else 0)]))
    return out


GIMMICK_WALLS = (1, 2, 3, 4)                   # gimmick types of the manager DAT_003dd40c (FUN_0016f240 .. 0016f380)


def gimmick_walls(m, h):
    """Gimmick types 1..4 in load order (stage-geometry.md 3.1: the breakable walls of the manager DAT_003dd40c, FUN_0016eea0 /
    0016ef48 / 0016f058; events FUN_0016f0d8): dict(type, group = byte 5, flags = u16 +6 (0: types 1 / 2 join the list, else
    group table 1; type 3: 1 near trigger, 2 replays, 4 loops), array, base, end, weight_word, nbones, a, b (+8 / +0xc), matrix
    (+0x10, its row 3 = pos +0x40), time (+0x50), speed (+0x54), points [8 floats] (byte 4), bones [12 floats + parent]
    (+0x60 table: Euler a, translation, Euler b, byte +0x3d parent, 0xff = element -1), and for type 3 with clips (byte 3)
    `slots` [(slot, parent)] and clips [gimmick_clip])."""
    u32 = lambda a: struct.unpack_from('<I', m, a)[0]  # noqa: E731
    out = []
    offs = struct.unpack_from('<%dI' % h.get('node_count', 0), m, NODE_TABLE)
    for g in gimmicks(m, h):
        o = offs[g['index']]
        if g['type'] not in GIMMICK_WALLS:
            continue
        nb, pts, bt = m[o + 2], u32(o + 0x5c), u32(o + 0x60)
        _, base, end = struct.unpack_from('<3I', m, g['array'])
        w: dict[str, Any] = dict(
            type=g['type'], group=g['group'], flags=g['level'], array=g['array'], base=base, end=end,
            weight_word=g['weight_word'], nbones=nb, a=g['weight_a'], b=g['weight_b'],
            matrix=[float(x) for x in struct.unpack_from('<16f', m, o + 0x10)],
            time=struct.unpack_from('<f', m, o + 0x50)[0], speed=struct.unpack_from('<f', m, o + 0x54)[0],
            points=[[float(x) for x in struct.unpack_from('<8f', m, pts + LAUNCH_POINT * i)] for i in range(m[o + 4] if pts else 0)],
            bones=[[float(x) for x in struct.unpack_from('<12f', m, bt + BONE_ENTRY * i)] + [m[bt + BONE_ENTRY * i + 0x3d]]
                   for i in range(nb if bt else 0)])
        if g['type'] == 3 and m[o + 3]:
            w['slots'], w['clips'] = _rig(m, o)
        out.append(w)
    return out


MODEL_MATS = 0x40                              # model header +0x40: [count, {u32 stream entry, u32 world matrix}...]
MODEL_WORDS_VERSION, MODEL_MATS_VERSION = 9004, 9003   # the tables are read only above these versions (1000 b0 + b1)


def model_tables(m) -> dict[str, Any]:
    """The model's weight-word and matrix tables (header +0x44 / +0x40) as the effect objects index them (the lightning
    FUN_00158328: `table + 4 + 4 k` / `table + 8 + 8 k`, k >= 1, below the count): dict(words = [address per k], mats =
    [world-matrix address per k]); empty below the model versions 9005 / 9004 or without a table."""
    u32 = lambda a: struct.unpack_from('<I', m, a)[0]  # noqa: E731
    ver = m[0] * 1000 + m[1]
    out = dict(words=[], mats=[])
    t = u32(MODEL_TABLE)
    if ver > MODEL_WORDS_VERSION and t:
        out['words'] = [u32(t + 4 + 4 * k) for k in range(u32(t))]
    t = u32(MODEL_MATS)
    if ver > MODEL_MATS_VERSION and t:
        out['mats'] = [u32(t + 8 + 8 * k) for k in range(u32(t))]
    return out


def gimmick_marks(m, h):
    """Gimmick type 9 records (0291; FUN_00170ed0 / FUN_00170fd0): dict(array, pairs = byte 2 // 2, height (the record matrix's
    translation y), words = the model table's entries 2 and 3 when the model version (bytes 0, 1: 1000 b0 + b1) is above 9004 and
    the table has more than 2 entries)."""
    out = []
    offs = struct.unpack_from('<%dI' % h.get('node_count', 0), m, NODE_TABLE)
    words = []
    if m[0] * 1000 + m[1] > 9004:
        t = struct.unpack_from('<I', m, MODEL_TABLE)[0]
        if t and struct.unpack_from('<I', m, t)[0] > 2:
            words = list(struct.unpack_from('<2I', m, t + 8))
    for g in gimmicks(m, h):
        o = offs[g['index']]
        if g['type'] == GIMMICK_FIGHTER_MARKS:
            out.append(dict(array=g['array'], pairs=m[o + 2] // 2, height=struct.unpack_from('<f', m, o + 0x44)[0], words=words))
    return out


def gimmick_waves(m, h) -> dict[str, Any] | None:
    """0102's cannon splashes (stage-geometry.md 3.1, FUN_00168350): the controller of effect type 15 with its gimmick type 5 records
    by slot (byte 5).  -> None, or dict(records = [dict(slot, array, base, end, weight_word, nbones, a, b (+8 / +0xc: slot 0 holds
    the shot interval in 1/60 s), points [8 floats], bones [[Euler a, translation, Euler b]])], points = the shot triples of the
    effect object (start, mid, target; [8 floats] each))."""
    u32 = lambda a: struct.unpack_from('<I', m, a)[0]  # noqa: E731
    offs = struct.unpack_from('<%dI' % h.get('node_count', 0), m, NODE_TABLE)
    recs = []
    for g in gimmicks(m, h):
        o = offs[g['index']]
        if g['type'] != GIMMICK_WAVE or g['group'] >= WAVE_SLOTS:
            continue
        pts, bones = u32(o + 0x5c), u32(o + 0x60)
        _, base, end = struct.unpack_from('<3I', m, g['array'])
        recs.append(dict(slot=g['group'], array=g['array'], base=base, end=end, weight_word=g['weight_word'], nbones=m[o + 2],
                         a=g['weight_a'], b=g['weight_b'], level=g['level'],
                         points=[[float(x) for x in struct.unpack_from('<8f', m, pts + LAUNCH_POINT * i)]
                                 for i in range(m[o + 4] if pts else 0)],
                         bones=[[float(x) for x in struct.unpack_from('<12f', m, bones + LAUNCH_BONE * i)]
                                for i in range(m[o + 2] if bones else 0)]))
    if not recs:
        return None
    fx = [ob for ob in stage_objects(m, h) if ob['type'] == EFFECT_SPLASH]
    return dict(records=recs, points=fx[0]['points'] if fx else [])


def gimmick_launchers(m, h):
    """Gimmick type 6 records (stage-geometry.md 3.1, 0102's fire arrows): [dict(group = byte 5, bones = byte 2, flag = s16 +6,
    points = [8 floats] (byte 4 of them, launch triples start / mid / target), bones = [[Euler a, translation, Euler b]],
    array, weight_word)] in load order."""
    u32 = lambda a: struct.unpack_from('<I', m, a)[0]  # noqa: E731
    out = []
    for o in struct.unpack_from('<%dI' % h.get('node_count', 0), m, NODE_TABLE):
        if o + 0x68 <= len(m) and m[o] == NODE_GIMMICK and m[o + 1] == GIMMICK_LAUNCHER:
            pts, bones = u32(o + 0x5c), u32(o + 0x60)
            arr = u32(o + 0x58)
            out.append(dict(group=m[o + 5], nbones=m[o + 2], flag=struct.unpack_from('<h', m, o + 6)[0], array=arr,
                            weight_word=u32(arr + 0xc),
                            points=[[float(x) for x in struct.unpack_from('<8f', m, pts + LAUNCH_POINT * i)]
                                    for i in range(m[o + 4] if pts else 0)],
                            bones=[[float(x) for x in struct.unpack_from('<12f', m, bones + LAUNCH_BONE * i)]
                                   for i in range(m[o + 2] if bones else 0)]))
    return out
BONE_ENTRY, BONE_USED = 0x40, 2                # bone table entries; FUN_001c2b68 takes those with byte +0x3f < 2
CLIP_SLOTS = 64                                # channel slots of the sampler (FUN_001c39c8)


def gimmick_clip(m, a) -> dict[str, Any]:
    """One clip of a gimmick object (animation.md framing and coding; channel table 0x4c2fb0 = (3, 0x16) pairs, so slot 2k is the
    translation (replaced, in translation units) and slot 2k + 1 the rotation (axis-angle quaternion) of channel record k = bone
    slot k).  Returns dict(frames, flags, stored, slots, t [stored, slots, 3], q [stored, slots, 4]); absent channels stay 0 (as
    the sampler's cleared buffer: a zero quaternion is the identity rotation of FUN_00101dd0)."""
    hd = a5_parse.clip_header(m[a:a + 0x1c])
    T = struct.unpack_from('<H', m, a + 0x1c)[0]
    starts = list(0x1c + np.cumsum(struct.unpack_from('<%dH' % (T // 2), m, a + 0x1c)))
    # the last group runs to the clip end: a key frame and at most 7 coded frames of S symbols of at most 17 bits
    data = bytes(m[a:a + int(starts[-1]) + 2 * hd['S'] + 9 + (7 * hd['S'] * 17 + 7) // 8 + 8])
    stored = a5_parse.stored_frames(hd['frames'], hd['flags'])
    present = [s for s in range(CLIP_SLOTS) if hd['mask'] >> s & 1]
    if 3 * len(present) != hd['S']:
        raise ValueError('gimmick clip at 0x%x: %d shorts for %d slots' % (a, hd['S'], len(present)))
    groups, left = [], stored
    for g, s0 in enumerate(starts):
        if left <= 0:
            break
        nf = min(8, left)
        groups.append(a5_parse.decode_group(data, hd['S'], int(s0), nf, int(starts[g + 1]) if g + 1 < len(starts) else None)[0])
        left -= nf
    frames = np.concatenate(groups)
    nslots = (max(present) // 2 + 1) if present else 0
    unit = 6.25e-5 if hd['flags'] & 0x4000 else 1e-3
    t, q = np.zeros((stored, nslots, 3)), np.zeros((stored, nslots, 4))
    for c, s in enumerate(present):
        v = frames[:, 3 * c:3 * c + 3].astype(float)
        if s % 2 == 0:
            t[:, s // 2] = v * unit
        else:
            q[:, s // 2] = [a5_parse.quat_axis_angle(*row) for row in v]
    return dict(frames=hd['frames'], flags=hd['flags'], stored=stored, slots=nslots, t=t, q=q)


def gimmick_players(m, h):
    """Clip players (gimmick type 0, stage-geometry.md 3.1; FUN_0016c160 / FUN_0016c2a0, the sampler FUN_001c37b8 via
    FUN_001c2c58): every frame the player flips the array's `current` between `base` and `end`, samples the clip into that buffer
    (bone slot k := local x parent, parent -1 = the buffer's element -1) and advances its frame by `rate` (record +0x50 x 60) per
    second; at the clip end it wraps and steps to the next clip.  `variant` (byte 5) rebuilds element -1 from the record's matrix
    T first: 1 T x M^-1 (the scene's instance motion), 2 T x the matrix of the kind-3 mover `mover` (u16 +6), 3 T x mover x
    M^-1; 4 plays once.  A weight A > 0 is the radius of the view test
    FUN_0016c3f8.  Type 16 records (`switched`) are the same players that run only between the motion-script commands 0x1395
    (FUN_0028add8: on) and 0x1396 (FUN_0028ae20: off) of context 2 with their byte 5 as the id (the same byte is the variant).
    Type 7 (`lighted`, only on it) carries two point lights at its element 9 (remake/engine/clip_lights.gd).  Returns [dict(index, variant, mover, array, base, end, rate, frame0, radius, weight_word, matrix, bones [(slot,
    parent)], clips [gimmick_clip])]."""
    out = []
    offs = struct.unpack_from('<%dI' % h.get('node_count', 0), m, NODE_TABLE)
    for g in gimmicks(m, h):
        o = offs[g['index']]
        if g['type'] not in (GIMMICK_PLAYER, GIMMICK_SWITCHED, GIMMICK_LIGHTED) or not m[o + 3]:
            continue
        nb = m[o + 2]
        bt, lst = struct.unpack_from('<I', m, o + 0x60)[0], struct.unpack_from('<I', m, o + 0x68)[0]
        bones = sorted((m[bt + BONE_ENTRY * k + 0x3e], m[bt + BONE_ENTRY * k + 0x3d] if m[bt + BONE_ENTRY * k + 0x3d] != 0xff else -1)
                       for k in range(nb) if m[bt + BONE_ENTRY * k + 0x3f] < BONE_USED)
        n = struct.unpack_from('<I', m, lst)[0]
        clips = [gimmick_clip(m, lst + c) for c in struct.unpack_from('<%dI' % n, m, lst + 8)]
        rate, frame0 = struct.unpack_from('<ff', m, o + 0x50)
        _, base, end = struct.unpack_from('<3I', m, g['array'])
        out.append(dict(index=g['index'], variant=g['group'], mover=g['level'], array=g['array'], base=base, end=end,
                        rate=rate * 60.0, frame0=frame0, radius=max(g['weight_a'], 0.0), weight_word=g['weight_word'],
                        matrix=[float(x) for x in struct.unpack_from('<16f', m, o + 0x10)], bones=bones, clips=clips,
                        switched=g['type'] == GIMMICK_SWITCHED))
        if g['type'] == GIMMICK_LIGHTED:
            out[-1]['lighted'] = True
    return out


def round_weights(m, h):
    """Weight words of the gimmick objects at a round start {address: value}: the constructors register the objects with two
    managers and the round start resets them (FUN_001be8f0 -> FUN_0016de88(-1) for types 1..4, FUN_001b2378 -> FUN_00170bd0(-1)
    for type 8).  Types 1 / 2: weight A / 0 (FUN_0016f240 / 0016f2b0); those of level 0 join the list (cap 0x40), the others a
    group of table 1 (FUN_0016ef48: 16 groups by byte 5, at most 4 members), whose members the reset hides; type 4: weight 0
    (group table 0); type 3 keeps its weight.  Type 8 (FUN_00170570): level 0..2 joins group `byte 5` of the breakables (4
    groups, 3 pieces per level, FUN_00170480) with weight 0, level >= 3 joins the list (cap 0x28, FUN_00170528) with weight A.
    An object a full table rejects keeps what its constructor wrote (types 1..4) or the file value (type 8).  Other types and
    the per-frame writers (type 0 view tests, debris after hits) are not covered."""
    out = {}
    tables = ({}, {})                   # manager DAT_003dd40c: group id -> members, group tables 0 (type 4) and 1 (types 1 / 2)
    breaks, broken_list = {}, 0          # manager DAT_003dd410: group id -> members per level
    for g in gimmicks(m, h):
        t, w = g['type'], g['weight_word']
        if not w:
            continue
        if t in (1, 2, 4):
            out[w] = g['weight_a'] if t == 1 else 0.0
            if t != 4 and g['level'] == 0:      # the list: the reset writes the constructor's value again
                continue
            grp = tables[1 if t != 4 else 0]
            if g['group'] not in grp and len(grp) < GIMMICK_GROUPS:
                grp[g['group']] = 0
            if grp.get(g['group'], GIMMICK_GROUP_CAP) < GIMMICK_GROUP_CAP:
                grp[g['group']] += 1
                out[w] = 0.0
        elif t == 8:
            if g['level'] < BREAK_LEVELS:
                if g['group'] not in breaks and len(breaks) < BREAK_GROUPS:
                    breaks[g['group']] = [0] * BREAK_LEVELS
                lv = breaks.get(g['group'])
                if lv is not None and lv[g['level']] < BREAK_LEVEL_CAP:
                    lv[g['level']] += 1
                    out[w] = 0.0
            elif broken_list < BREAK_LIST_CAP:
                broken_list += 1
                out[w] = g['weight_a']
    return out


def stage_anim(m, h) -> dict[str, Any]:
    """Everything the runtime needs to run the node streams of stage-geometry.md 3.2 (`remake/engine/stage_anim.gd`):
      stream   transform tuples [op, ...]: [1] next node (weight 1), [4] identity, [3, addr] load the matrix at addr (tuples
               3 / 0x10), [12, pp, k] load element k (-1 allowed) of the matrix array whose current-element pointer is at pp
               (0xc), [17, pp, k] store into it (0x11), [6, addr] world matrix, [10, addr] weight word, [18, i] run anim i,
               [19, a, i] modifier program i (a = the tuple's byte 1), [2, i] occluders i, [13, addr] the matrix pair {M, M^-1}
               of the animation records 2 / 3 / 8 and the occluders after it (0xd), [15, i] the next buffer of spring set i (0xf),
               [11, i] its solver pass (0xb); lighting / UV tuples dropped
      mats     {addr: 16 floats} file contents of every load address
      programs a5_parse.modifier_program lists;  anims [dict(channels=[floats, vec4s, matrices], records=bytes)]
      consts   {addr: floats} file contents of the float / vec4 pointer operands (matrix operands are in mats)
      arrays   {pp: current-element pointer} of the matrix arrays (those of the stream and of the skinned packets) (header {current, base, end, weight pointer, 1.0}; other
               engine systems advance `current`: the gimmick objects of 3.1, node record kind 4), their elements in mats
      motions  instance_motions with the program as an index; run before the stream
      occluders [dict(n, quads=bytes)] (0x50-byte quads);  nodes [dict(world, weight, section)] draw nodes in draw-stream order
      round_weights {address: value} the gimmick objects' weight words at a round start (file values elsewhere)
      players  gimmick_players: the clip players that animate matrix arrays (gimmick type 0)
      springs  spring_sets, their buffers in mats
      movers   movers: the kind-3 movers whose target matrices node programs and clip players read (target matrices in mats)
    The (0xd, m) tuple of 13 stages points at the instance-motion pair: FUN_00105ae0 then takes record 2's point x M^-1,
    record 3's direction x M^-1 and record 8's camera x M, FUN_00107120 the quads with byte +0x41 as M x Q (Q x M^-1 in the
    screen test)."""
    u32 = lambda a: struct.unpack_from('<I', m, a)[0]  # noqa: E731
    version = m[0] * 1000 + m[1]
    stream, mats, programs, prog_index, anims, occluders, refs, arrays = [], {}, [], {}, [], [], {}, {}

    def add_array(pp):
        if pp not in arrays:
            first, base, end = struct.unpack_from('<3I', m, pp)
            arrays[pp] = first
            for a in range(min(first, base) - 0x40, end, 0x40):            # with the identity before the array
                mats[a] = [float(x) for x in struct.unpack_from('<16f', m, a)]

    def program(v):
        if v not in prog_index:
            prog_index[v] = len(programs)
            programs.append(a5_parse.modifier_program(m, v, refs))
        return prog_index[v]

    springs = spring_sets(m, h)
    set_of = {s['array']: i for i, s in enumerate(springs)}
    for s in springs:                   # every buffer: the stored elements' reference matrices, zeros under the springs
        for b in s['buffers']:
            for a in range(b, b + 0x40 * len(s['model'].bones), 0x40):
                mats[a] = [float(x) for x in struct.unpack_from('<16f', m, a)]
    for p, t, v in _xf_tuples(m, h):
        if t == 1:
            stream.append([1])
        elif t == 4:
            stream.append([4])
        elif t in (0xb, 0xf):
            if v in set_of:
                stream.append([t, set_of[v]])
        elif t in (0xc, 0x11):          # element k of the matrix array *pp: the array's current pointer is live memory
            pp = struct.unpack_from('<I', m, p + 4)[0]
            k = struct.unpack_from('<h', m, p + 2)[0] if t == 0xc else m[p + 1]
            stream.append([12 if t == 0xc else 17, pp, k])
            add_array(pp)
        elif t in XF_LOADS:
            stream.append([3, v])
            mats[v] = [float(x) for x in struct.unpack_from('<16f', m, v)]
        elif t == 6:
            stream.append([t, v])
        elif t == 0xd:                  # FUN_00104300: the pair argument of the following (0x12) / (2) tuples
            stream.append([13, v])
            for a in (v, v + 0x40):
                mats[a] = [float(x) for x in struct.unpack_from('<16f', m, a)]
        elif t == 0xa:                  # FUN_00104300 writes the weight into the tuple itself; the draw stream's (4, w) points there
            stream.append([10, p + 4])
        elif t == 0x12:
            stream.append([18, len(anims)])
            anims.append(dict(channels=list(struct.unpack_from('<3I', m, v + 4)), records=anim_records(m, v)))
        elif t == 0x13:
            stream.append([19, m[p + 1], program(v)])
        elif t == 2:
            if version <= OCC_VERSION:
                raise ValueError('occluder quads of model version %d' % version)
            n, q = struct.unpack_from('<HI', m, v + 2)
            stream.append([2, len(occluders)])
            occluders.append(dict(n=n, quads=bytes(m[q:q + OCC_QUAD * n])))
    motions = [dict(mo, program=program(mo['program'])) for mo in instance_motions(m, h)]
    consts = {}
    for a, n in refs.items():
        if n == 16:
            mats[a] = [float(x) for x in struct.unpack_from('<16f', m, a)]
        else:
            consts[a] = [float(x) for x in struct.unpack_from('<%df' % n, m, a)]
    for mo in motions:                  # the pair the motion rewrites: identity at load
        for a in (mo['pair'], mo['pair'] + 0x40):
            mats[a] = [float(x) for x in struct.unpack_from('<16f', m, a)]
    draw_nodes = node_streams(m, h)[2]
    nodes = [dict(world=n['world'], weight=n['weight'], section=n['section']) for n in draw_nodes]
    for n in draw_nodes:                # the arrays the skinned packets read (stage-geometry.md 2.1)
        if 'skin' in n:
            add_array(n['skin']['array'])
    players = gimmick_players(m, h)
    launchers = gimmick_launchers(m, h)
    bats = gimmick_bats(m, h)
    for bt in bats:                     # both buffers of the bat arrays (flipped every frame, FUN_00161688)
        for a in range(bt['base'] - 0x40, 2 * bt['end'] - bt['base'], 0x40):
            mats[a] = [float(x) for x in struct.unpack_from('<16f', m, a)]
    breakables = gimmick_breakables(m, h)
    for bk in breakables:               # both buffers: the debris tasks flip them (FUN_0016fb48 / FUN_0016fda0)
        for a in range(bk['base'] - 0x40, 2 * bk['end'] - bk['base'], 0x40):
            mats[a] = [float(x) for x in struct.unpack_from('<16f', m, a)]
    walls = gimmick_walls(m, h)
    for wl in walls:                    # both buffers: the wall tasks copy the rest pose into the other one and flip
        if wl['nbones']:
            for a in range(wl['base'] - 0x40, 2 * wl['end'] - wl['base'], 0x40):
                mats[a] = [float(x) for x in struct.unpack_from('<16f', m, a)]
    flock = gimmick_flock(m, h)
    for fl in flock:                   # both buffers (FUN_001695d0 flips, then writes elements 0..n-1 of the new current)
        for a in range(fl['base'] - 0x40, 2 * fl['end'] - fl['base'], 0x40):
            mats[a] = [float(x) for x in struct.unpack_from('<16f', m, a)]
    waves = gimmick_waves(m, h)
    for wv in (waves['records'] if waves else []):   # both buffers of the splash arrays (FUN_00166b18 / FUN_001674c8 flip them)
        for a in range(wv['base'] - 0x40, 2 * wv['end'] - wv['base'], 0x40):
            mats[a] = [float(x) for x in struct.unpack_from('<16f', m, a)]
    for pl in players:                  # the second buffer the player flips to (its element -1 at end - 0x40)
        for a in range(pl['end'] - 0x40, 2 * pl['end'] - pl['base'], 0x40):
            mats[a] = [float(x) for x in struct.unpack_from('<16f', m, a)]
    mvs = movers(m, h)
    for mv in mvs:
        mats[mv['target']] = [float(x) for x in struct.unpack_from('<16f', m, mv['target'])]
    return dict(stream=stream, mats=mats, consts=consts, arrays=arrays, programs=programs, anims=anims, occluders=occluders,
                motions=motions, nodes=nodes, round_weights=round_weights(m, h), players=players, movers=mvs, launchers=launchers, bats=bats,
                waves=waves, flock=flock, marks=gimmick_marks(m, h), breakables=breakables, walls=walls, springs=springs)


# The modifier program's ops that change the rows of a node's matrix: M x current, current x M, the billboard (FUN_00106af8)
PROGRAM_TURNS = {0x41, 0x42, 0xC0}


def turned_worlds(anim) -> set[int]:
    """The world matrices (`(6, p)`) of a stage's transform stream whose rows can leave the file's: loaded from a live matrix array,
    a mover's target or an instance motion's pair, or changed by a modifier program."""
    live = {mv['target'] for mv in anim['movers']} | {a for mo in anim['motions'] for a in (mo['pair'], mo['pair'] + 0x40)}
    turns = [any(int(op[0]) in PROGRAM_TURNS for op in prog) for prog in anim['programs']]
    out, on = set(), False
    for e in anim['stream']:
        if e[0] == 3:
            on = e[1] in live
        elif e[0] == 4:
            on = False
        elif e[0] == 0xC:
            on = True
        elif e[0] == 0x13:
            on = on or turns[e[2]]
        elif e[0] == 6 and on:
            out.add(e[1])
    return out


def normal_rows(M) -> np.ndarray:
    """What the game turns a rigid packet's normals by (FUN_001023a8, for the lighting matrix of the transform tuple 7 and the env
    matrix of 9 / 0xe): the rows of the node's matrix, each normalised (a zero row stays zero).  `n x Rn` is neither the inverse
    transpose nor normalised again: under a matrix that shears or scales by axis it leans and changes its length."""
    R = np.asarray(M, float)[:3, :3]
    ln = np.linalg.norm(R, axis=1, keepdims=True)
    return np.where(ln > 0, R / np.where(ln > 0, ln, 1.0), 0.0)


def draw_mesh(dr, packets):
    """packet_mesh of a draw command placed by its node (`dr['matrix']` from parse_stage): positions `p x M`, normals by the
    inverse transpose, the surface's own, by which the exporter winds the triangles (643 node matrices scale non-uniformly, 521
    mirror).  The game's lights and env passes turn the packet's normal otherwise (`normal_rows`).  packets = {start offset:
    packet}."""
    mesh = packet_mesh(packets[dr['packet']])
    M = dr.get('matrix')
    if mesh is None or M is None or np.array_equal(M, np.eye(4)):
        return mesh
    out = dict(mesh)
    out['pos'] = np.asarray(mesh['pos'], float) @ M[:3, :3] + M[3, :3]
    if mesh['nrm'] is not None:
        out['nrm'] = np.asarray(mesh['nrm'], float) @ np.linalg.inv(M[:3, :3]).T
    return out


def texcoord_scale(uvscale, desc):
    """Factor from packet UVs to coordinates of the w x h texture image.  The bind's floats scale UV in units of the TEX0
    size (2^tw x 2^th, mostly the 1024 x 1024 placeholder), so f * 2^tw / w is 1 for most draws, an integer for tiled
    surfaces (sea, walls) and 1/8 x 1/4 etc. for one cell of a sprite sheet (fire, flags; the cell is chosen per frame by
    op 0x08, not applied: cell 0)."""
    t = desc['tex0']
    return uvscale[0] * (1 << t['tw']) / desc['w'], uvscale[1] * (1 << t['th']) / desc['h']


# =============================================================================== textures
# GS ALPHA_1 (A, B, D) -> blend mode of the draw; Cv = (A - B) * C + D with A/B/D: 0 Cs, 1 Cd, 2 zero and C: 0 As, 1 Ad, 2 FIX.
# Counts over the 6,020 a4+a2 stage descriptors: Cs 3,416; (Cs-Cd)*As+Cd 1,595; Cs*As+Cd 806; Cs*Ad+Cd 119; Cd*As 72;
# Cd-Cs*As 7; (Cs-Cd)*Ad+Cd 4; Cs+Cd*As 1.  The destination-alpha variants (C = Ad) keep the kind of their C = As ones (which
# alpha scales them: sc3_gltf.reads_alpha, the env passes and `stage_under`).
# Cs+Cd*As ('over': a4/0102's shadow under the ship's gate, texels up to 31) was drawn like Cd*As until 2026-12-22.
GS_BLEND = {(2, 2, 0): 'opaque', (0, 1, 1): 'blend', (0, 2, 1): 'add', (2, 0, 1): 'sub', (1, 2, 2): 'mul', (1, 2, 0): 'over'}


def blend_state(alpha, test):
    """ALPHA_1 / TEST_1 register values of a descriptor -> (mode, alpha_ref).  mode: 'opaque' | 'blend' | 'add' | 'sub' | 'mul' | 'over';
    alpha_ref: the lowest As / 128 (1.0 = GS alpha 0x80) TEST_1's alpha test draws, As a whole number: (AREF + 1) / 128 for
    GREATER, AREF / 128 for GEQUAL; None without a test that drops pixels (`alpha_write`)."""
    mode = 'opaque' if alpha is None else GS_BLEND.get((alpha & 3, (alpha >> 2) & 3, (alpha >> 6) & 3), 'blend')
    above = alpha_write(test)
    return mode, (above + 1) / 128.0 if above is not None and above >= 0 else None


GS_ATST_NEVER, GS_ATST_GEQUAL, GS_ATST_GREATER = 0, 5, 6
GS_AFAIL_FB_ONLY = 1                        # a failing pixel still writes the frame (RGBA); KEEP 0, ZB_ONLY 2, RGB_ONLY 3 do not write A


def alpha_write(test):
    """TEST_1 -> the As threshold of the draw's alpha write (stage-geometry.md 3.1 "The masks"): the GS writes each pixel's As
    to the frame's alpha where the alpha test passes, or where it fails under AFAIL FB_ONLY; -1: every pixel (no test, or
    FB_ONLY), n: where As > n (GREATER n, GEQUAL n + 1), None: no pixel (ATST NEVER with AFAIL KEEP / ZB_ONLY / RGB_ONLY:
    0x53001).  Only the tests the stages use are told apart (0x50000, 0x5002d, 0x53001); another test writes every pixel [L]."""
    if test is None or not test & 1 or (test >> 12) & 3 == GS_AFAIL_FB_ONLY:
        return -1
    atst, ref = (test >> 1) & 7, (test >> 4) & 0xFF
    if atst == GS_ATST_NEVER:
        return None
    if atst == GS_ATST_GREATER:
        return ref
    if atst == GS_ATST_GEQUAL:
        return ref - 1
    return -1


def parse_descriptors(pk, B):
    """Texture descriptor = GIFtag(NLOOP 5|6, A+D) + [TEX1_1, TEX0_1, CLAMP_1, ALPHA_1, TEST_1 (, extra)]; real w/h in the tag header.
    `tex1`: TEX1_1 (0x61 on most: bilinear on the base level, MXL 0; `a2_gstx.mip_levels`), `miptbp1`: MIPTBP1_1 (None without)."""
    out = []
    seen = set()
    for bv in B:
        pos = bv & ~0xF
        if pos in seen or pos + 16 > len(pk):
            continue
        seen.add(pos)
        w0, w1, regs, slot, idx, seg, w, h = struct.unpack_from('<IIBBBBHH', pk, pos)
        nloop = w0 & 0x7FFF
        if nloop < 3 or nloop > 8 or regs != 0xE or pos + 16 + 16 * nloop > len(pk):
            continue
        r = {}
        for k in range(nloop):
            dl, ah = struct.unpack_from('<QQ', pk, pos + 16 + 16 * k)
            r[ah & 0xFF] = dl
        t0 = r.get(0x06) or r.get(0x07)
        if t0 is None:
            continue
        out.append(dict(pos=pos, idx=idx, slot=slot, seg=seg >> 4, w=w, h=h, tex0=a2_gstx.tex0_fields(t0), nloop=nloop,
                        tex1=r.get(0x14, 0), miptbp1=r.get(a2_gstx.GS_MIPTBP1), alpha=r.get(0x42), test=r.get(0x47),
                        blend=blend_state(r.get(0x42), r.get(0x47))))
    return out


def decode_textures(m, h):
    """-> (descs, info): descs sorted by pack position, each with 'set' = (group, segment) the descriptor is drawn from
    (header bytes +0x09 and +0x0b >> 4, as the engine selects them; a2_gstx.slot_vram), 'anim' (index of the flip-book
    track whose frame 0 holds the texture, groups / segments / tracks numbered in pack order, or None), 'rgba' and, for an
    animated descriptor, 'frames' (rgba of every frame of its track; frame 0 is 'rgba') and 'raw_frames' (their GS alphas).  info['tracks'] = the frame program
    lists of the tracks in that numbering (the tables the draw tuples (0x14) upload from, `texture_flipbooks`); 'raw_alpha' is
    the texture's GS alpha before the 0x80 -> 255 scaling, 'raw_levels' its mip levels' ('levels')."""
    pk = m[h['pack_start']:h['footer']]
    info = a2_gstx.parse(pk)
    vram = a2_gstx.slot_vram(pk, info)
    first, tracks = {}, []
    for k, segs in enumerate(info['segments']):
        for s, rec in enumerate(segs):
            first[(k, s)] = len(tracks)
            tracks += rec['tracks']
    descs = parse_descriptors(pk, info['B'])
    for d in descs:
        t, key = d['tex0'], (d['slot'], d['seg'])
        d['set'] = key
        d['anim'] = None
        if key in first:
            f0 = info['segments'][key[0]][key[1]]['frame0']
            d['anim'] = next((first[key] + i for i, ups in enumerate(f0) if any(u['dbp'] == t['tbp0'] for u in ups)), None)
        try:
            d['rgba'], d['raw_alpha'] = a2_gstx.decode_both(vram(*key), t, d['w'], d['h'])
        except Exception:           # noqa: BLE001  (coverage statistics report it)
            d['rgba'], d['raw_alpha'] = None, None
        if d['rgba'] is not None and a2_gstx.samples_mips(d['tex1']) and d['miptbp1'] is not None:
            d['levels'], d['raw_levels'] = a2_gstx.mip_both(vram(*key), t, d['tex1'], d['miptbp1'], d['w'], d['h'])
        if d['anim'] is not None and d['rgba'] is not None:
            d['frames'], d['raw_frames'] = flipbook_frames(pk, vram(*key), tracks[d['anim']], d)
    sets = [[len(r['uploads']) + sum(len(f) for f in r['frame0']) for r in segs] for segs in info['segments']]
    return descs, dict(uploads=sum(map(sum, sets)), sets=sets, nA=info['nA'], nB=info['nB'], stamp=a2_gstx.stamp(*info['D']),
                       tracks=tracks)


def flipbook_frames(pk, base, frames, d):
    """(rgba, GS alphas) of descriptor d for every frame program of its flip-book track: each frame uploads texture + CLUT into the same
    hole of the segment's VRAM (stage-geometry.md 5), so the frames are applied in turn over one copy of the segment."""
    g = a2_gstx.GSMem()
    g.w = base.w.copy()
    out = []
    for fr in frames:
        for u in a2_gstx.scan_uploads(pk, a2_gstx.walk_chain(pk, fr)):
            if not u['stripped']:
                a2_gstx.apply_upload(g, pk, u)
        out.append(a2_gstx.decode_both(g, d['tex0'], d['w'], d['h']))
    return [f[0] for f in out], [f[1] for f in out]


# Texture flip-books (stage-geometry.md 5): the draw tuple (0x14, a, frames, pf) uploads frame `(int) *pf` of a track every frame
# (FUN_0010f6d8 sends the call program frames[i]; `a` != 0 takes FUN_0010d868, never in the data); `pf` is the frame word +0xc of
# a counter {u8, u8 count, u16; f32 rate (frames / s), f32, f32 frame} that the transform tuple (0x14, counter) advances first
# (FUN_00104300: frame += rate x dt, minus count once it reaches count).
DRAW_FLIPBOOK = XF_FLIPBOOK = 0x14
FLIPBOOK_FRAME = 0xc


def flipbook_counters(m, h) -> list[tuple[int, int, int]]:
    """[(frame count, offset of the rate, offset of the frame: f32 each)] of the transform stream's flip-book counters."""
    return [(m[v + 1], v + 4, v + FLIPBOOK_FRAME) for _, t, v in _xf_tuples(m, h) if t == XF_FLIPBOOK]


def texture_flipbooks(m, h, tracks):
    """-> {track index: dict(count, rate, frame)} for the tracks a draw tuple (0x14) uploads (tracks = decode_textures
    info['tracks']; a table is matched to its track by its frame programs)."""
    u32 = lambda a: struct.unpack_from('<I', m, a)[0]  # noqa: E731
    counters = {frame for _, _, frame in flipbook_counters(m, h)}
    index = {tuple(t): i for i, t in enumerate(tracks)}
    out = {}
    p = h['words'][DRAW_STREAM]
    while m[p]:
        if m[p] == DRAW_FLIPBOOK:
            table, pf = u32(p + 4), u32(p + 8)
            c = pf - FLIPBOOK_FRAME
            if pf not in counters:
                raise ValueError('flip-book tuple at %#x: no counter at %#x' % (p, c))
            count = m[c + 1]
            i = index.get(tuple(struct.unpack_from('<%dI' % count, m, table)))
            if i is None:
                raise ValueError('flip-book tuple at %#x: table %#x is no track' % (p, table))
            rate, _, frame = struct.unpack_from('<3f', m, c + 4)
            out[i] = dict(count=count, rate=rate, frame=frame)
        p += DRAW_TUPLE.get(m[p], 8)
    return out


# UV animation: a5_parse.LIST_UV_ANIM / UV_ANIM_FLOATS (op 8 writes the VU1 UV offset of the block's draws; only the blocks
# with op 8 / 9 select VU1 programs that apply it, index 5; programs 0..3 clear it)
OP_SPHERE = 6                           # {u8 6, u8, u16, f32 x, y, z, r}: the block's bounding sphere in its node's frame


# VU1 state of a block (stage-geometry.md 4 / 4.2): op 1 selects the micro-program (arg byte 2: bits 0..3 index, 0x80 / 0x20 the
# table variants), op 0xb loads its constants (FUN_00109100: arg byte 2 = flags, byte 3 = mode, then one u16 index per flag
# 1 / 2 / 4 / 8 / 0x10 into the model's lighting tables, header w18 = a5_parse.shading_tables).  Program index 3 (flag word
# 0x1000000, a5_parse.PROGRAM_ENV) is the sphere environment map, whose vector factor k (flag 8) comes from the third table
# (versions > 9005, entries {f32, kx, ky, kz}).  Every drawn block of the 65 stages holds one op 1 and one op 0xb, both before its
# draws.
OP_PROGRAM, OP_LIGHTS = 1, 0xb
OP_UV_LOAD = 9                          # {u8 9, u8 8, u16, u32 pair}: the UV offset an op 8 of the UV table stored (`uv_table`)
UV_STORE = 7                            # an op 8's byte: store the offset behind its floats instead of using it
DRAW_LIST = 0xb                         # draw tuple (0xb, list): run a command list (FUN_001088e0)
LIGHT_ENV = 8
# the colour path of a program index (stage-geometry.md 4.2): 0 = vc x vf19 (indices 0 / 5, set A entries 329 / 683, 387 / 742
# with 0x80), 1 = the four diffuse lights (index 1: 27 / 86), 2 = three lights and a highlight (index 2, the fighters' 792 [L])
LIGHT_PATH = {0: 0, 5: 0, 1: 1, 2: 2}


def env_table(m, h):
    """-> [(kx, ky, kz)] of the model's environment table (empty before version 9006)."""
    t = a5_parse.shading_tables(m)
    return [tuple(e[1:]) for e in t['env']] if t else []


def draw_state(m, w8, lop, tables) -> dict[str, Any]:
    """The state of the draws after an op 1 (`w8` = its word, None without one) and the op 0xb at `lop` (None without one):
    dict(program = op-1 arg byte 2, env = (kx, ky, kz) of the op 0xb or None, light = its constants as a5_parse.light_op gives
    them, `program` = the colour path LIGHT_PATH (None for the env map and without op 0xb), fog = whether the draws take the GS
    fog (`a5_parse.fogged`)); `tables` = a5_parse.shading_tables(m)."""
    st: dict[str, Any] = dict(program=None if w8 is None else w8 >> 16 & 0xFF, env=None, light=None, fog=False)
    if lop is None:
        return st
    w0 = struct.unpack_from('<I', m, lop)[0]
    st['fog'] = a5_parse.fogged(w0)
    if m[lop + 2] & LIGHT_ENV:
        i = struct.unpack_from('<H', m, lop + 4 + 2 * bin(m[lop + 2] & 7).count('1'))[0]
        st['env'] = tuple(tables['env'][i][1:])
    if w8 is not None and st['program'] & a5_parse.PROGRAM_INDEX in LIGHT_PATH:
        st['light'] = dict(a5_parse.light_op(m, dict(w0=w0, w8=w8, pos=lop), tables),
                           program=LIGHT_PATH[st['program'] & a5_parse.PROGRAM_INDEX])
    return st


def block_states(m, h, blocks):
    """-> {block offset: the `draw_state` of its op 1 and op 0xb}."""
    tables = a5_parse.shading_tables(m)
    out = {}
    for b in blocks:
        o = b + OP_BLOCK_SIZE
        w8, lop = None, None
        while o < h['draw_start'] and m[o] and not (m[o] == OP_BLOCK and m[o + 1] == OP_BLOCK_SIZE):
            if m[o] == OP_PROGRAM:
                w8 = struct.unpack_from('<I', m, o)[0]
            elif m[o] == OP_LIGHTS:
                lop = o
            o += a5_parse.LIST_SIZES.get(m[o], m[o + 1]) or 4
        out[b] = draw_state(m, w8, lop, tables)
    return out


def _uv_anim(m, o) -> dict[str, Any] | None:
    """The op 8 at `o`: dict(mode, cols, values, at (their offset)), None for one that never moves (all zero)."""
    if m[o + 2] not in a5_parse.UV_ANIM_FLOATS:
        return None
    values = list(struct.unpack_from('<%df' % a5_parse.UV_ANIM_FLOATS[m[o + 2]], m, o + 8))
    return dict(mode=m[o + 2], cols=m[o + 3], values=values, at=o + 8) if any(values) else None


def uv_table(m, h) -> dict[int, int]:
    """{offset of the pair it stores: op-8 command} of the draw stream's UV table (stage-geometry.md 4 "UV offset"): on 22 stages
    its first tuple `(0xb, list)`, before any draw node, runs a list of op-8 commands whose byte 7 is set: each writes its offset
    behind its floats (FUN_00108bc8) for the op 9 of a block to load (FUN_00108db0)."""
    out = {}
    p = h['words'][DRAW_STREAM]
    while m[p]:
        if m[p] == DRAW_LIST:
            o = struct.unpack_from('<I', m, p + 4)[0]
            while m[o] == a5_parse.LIST_UV_ANIM:
                if m[o + UV_STORE]:
                    out[o + 8 + 4 * a5_parse.UV_ANIM_FLOATS[m[o + 2]]] = o
                o += m[o + 1]
        p += DRAW_TUPLE.get(m[p], 8)
    return out


def uv_anims(m, h, blocks):
    """-> {block offset: dict(mode, cols, values, at (their offset), sphere, table)} of the blocks whose UV offset moves: by their
    own op 8, `sphere` = (x, y, z, r) of the op 6 before it (None without one): the walker (FUN_001088e0 case 6) jumps past a block
    whose sphere is out of view, so its op 8 steps only while the block is drawn; or, `table` set, by the command of the UV table
    (`uv_table`) their op 9 reads, which steps every frame."""
    table = uv_table(m, h)
    out = {}
    for b in blocks:
        o = b + OP_BLOCK_SIZE
        sphere = None
        while o < h['draw_start'] and m[o] and not (m[o] == OP_BLOCK and m[o + 1] == OP_BLOCK_SIZE):
            if m[o] == OP_SPHERE:
                sphere = struct.unpack_from('<4f', m, o + 4)
            elif m[o] == a5_parse.LIST_UV_ANIM:
                a = _uv_anim(m, o)
                if a:
                    out[b] = dict(a, sphere=sphere, table=False)
            elif m[o] == OP_UV_LOAD:
                a = _uv_anim(m, table[struct.unpack_from('<I', m, o + 4)[0]])
                if a:
                    out[b] = dict(a, sphere=None, table=True)
            o += a5_parse.LIST_SIZES.get(m[o], m[o + 1]) or 4
    return out


# =============================================================================== collision table (chunk 1)
def parse_collision(b) -> dict[str, Any]:
    """Collision / ring boundary table.
    +0x00 f32 cell, minx, minz, maxx, maxz, sizex, sizez   (grid cell edge, arena rectangle)
    +0x1c u16 ncol, ntri, ncell, 0x0301     +0x24 u32 payload_size   +0x28 u8[8] build time
    +0x30 ncol x 16B rows {u16 a,b,c,d,e,0; 0xCDCDCDCD}  (c=a+b, e=c+d : two ranges of cell ids)
    then ncell x 64B cells {f32 lo, hi; u16 tri ids..., 0xFFFF; 0xCD pad}   then ntri x 64B polygons
    {3 x (f32 x,y,z; u32 attr), f32 nx,ny,nz,d}"""
    f = struct.unpack_from('<7f', b, 0)
    ncol, ntri, ncell, ver = struct.unpack_from('<4H', b, 0x1C)
    payload = struct.unpack_from('<I', b, 0x24)[0]
    rows = [struct.unpack_from('<5H', b, 0x30 + 16 * i) for i in range(ncol)]
    cell_off = 0x30 + 16 * ncol
    tri_off = cell_off + 64 * ncell
    if tri_off + 64 * ntri != payload or payload > len(b):
        raise ValueError('collision layout mismatch (%d != %d)' % (tri_off + 64 * ntri, payload))
    arr = np.frombuffer(b, np.uint8, count=64 * ntri, offset=tri_off).reshape(ntri, 64)
    v = np.frombuffer(arr[:, :48].tobytes(), '<f4').reshape(ntri, 3, 4)[:, :, :3].copy()
    attr = np.frombuffer(arr[:, :48].tobytes(), '<u4').reshape(ntri, 3, 4)[:, :, 3].copy()
    plane = np.frombuffer(arr[:, 48:].tobytes(), '<f4').reshape(ntri, 4)
    return dict(cell=f[0], bounds=f[1:5], size=f[5:7], ncol=ncol, ntri=ntri, ncell=ncell, version=ver, payload=payload,
                stamp=mmp_vag.decode_time(b[0x28:0x30]), rows=rows, verts=v, attr=attr, plane=plane)


# =============================================================================== stage objects (node records)
NODE_OBJECT, OBJECT_WIND = 2, 5
NODE_TABLE = 0x4C           # w19 = offset of node record 0, followed by the offsets of records 1..N-1 (0x50)


def stage_wind(m, h):
    """Stage wind object (model.md 5.6): node record {u8 2, u8, u8, u8 type 5; u32 matrix offset; f32 strength; f32 period}.
    The stage object loader (FUN_001621f8) calls the type-5 constructor FUN_001f09e0 for every such record; it reads the
    direction from row 2 (+0x20) of the matrix.  Each call overwrites the wind parameters, so the last record wins.
    Returns dict(dir, strength, period) or None."""
    out = None
    for o in struct.unpack_from('<%dI' % h['node_count'], m, NODE_TABLE):
        if o + 16 <= len(m) and m[o] == NODE_OBJECT and m[o + 3] == OBJECT_WIND:
            p, strength, period = struct.unpack_from('<Iff', m, o + 4)
            out = dict(dir=struct.unpack_from('<3f', m, p + 0x20), strength=strength, period=period)
    return out


OBJECT_POINT = 32                           # point: {vec4 position, vec4 second vector}


def stage_objects(m, h):
    """Stage effect objects (stage-geometry.md 3.1): every node record of kind 2 in record order as dict(type, matrix (16
    floats, row vectors), a, b, textures = [(kind, texture descriptor offset)], points = [8 floats]).  The loader FUN_001621f8
    hands each to the constructor `table[type]` of 0x3dce68."""
    u32 = lambda a: struct.unpack_from('<I', m, a)[0]  # noqa: E731
    out = []
    for o in struct.unpack_from('<%dI' % h['node_count'], m, NODE_TABLE):
        if o + 16 > len(m) or m[o] != NODE_OBJECT:
            continue
        nt, npt, typ = m[o + 1], m[o + 2], m[o + 3]
        mp, a, b = struct.unpack_from('<Iff', m, o + 4)
        out.append(dict(type=typ, matrix=[float(x) for x in struct.unpack_from('<16f', m, mp)], a=a, b=b,
                        textures=[struct.unpack_from('<II', m, o + 16 + 8 * i) for i in range(nt)],
                        points=[[float(x) for x in struct.unpack_from('<8f', m, u32(o + 16 + 8 * nt + 4 * i))]
                                for i in range(npt)]))
    return out


# =============================================================================== camera tracks
def parse_track(b) -> dict[str, Any]:
    typ, nb = struct.unpack_from('<II', b, 0)
    if typ != 1 or nb not in (1, 2, 4):
        raise ValueError('bad track header')
    pairs = [struct.unpack_from('<II', b, 8 + 8 * i) for i in range(nb)]
    pos = 0x48
    blocks = []
    for flags, size in pairs:
        ver, k, frames, speed, one, zero, bits, nbytes, z = struct.unpack_from('<HHIfIIIII', b, pos)
        if (ver, k, one, zero, bits, z) != (1, 2, 1, 0, 128, 0) or nbytes != frames * 24 or size != 0x20 + nbytes:
            raise ValueError('bad track block header at %#x' % pos)
        data = np.frombuffer(b, '<f4', count=frames * 6, offset=pos + 0x20).reshape(frames, 6)
        blocks.append(dict(flags=flags, frames=frames, speed=speed, eye=data[:, :3], target=data[:, 3:]))
        pos += size
    if pos != len(b):
        raise ValueError('track size mismatch %d != %d' % (pos, len(b)))
    return dict(blocks=blocks, frames=sum(x['frames'] for x in blocks))


def track_csv(t):
    rows = ['block,frame,eye_x,eye_y,eye_z,target_x,target_y,target_z']
    for bi, blk in enumerate(t['blocks']):
        for i in range(blk['frames']):
            rows.append('%d,%d,' % (bi, i) + ','.join('%.6g' % v for v in list(blk['eye'][i]) + list(blk['target'][i])))
    return '\n'.join(rows) + '\n'


# =============================================================================== whole stage
def parse_stage(b, deep=True) -> dict[str, Any]:
    r = parse_container(b)
    if r is None or r[0] != 11:
        raise ValueError('not an a4 stage container')
    ch = split(b)
    res: dict[str, Any] = dict(size=len(b), chunks=[len(c) for c in ch], errors=[])

    def guard(tag, fn):
        try:
            return fn()
        except Exception as e:          # noqa: BLE001
            res['errors'].append('%s: %s' % (tag, e))
            return None

    m = ch[CHUNK_MODEL]
    h = guard('header', lambda: parse_header(m))
    res['header'] = h
    if h:
        res['footer'] = guard('footer', lambda: parse_footer(m, h))
        pk = scan_packets(m, h['draw_start'], h['pack_start'])
        res['packets'] = pk
        res['packet_bytes'] = sum(p['end'] - p['start'] for p in pk)
        res['draw_bytes'] = h['pack_start'] - h['draw_start']
        res['vertices'] = sum(p['nloop'] for p in pk)
        res['draws'] = guard('draws', lambda: scan_commands(m, h, pk))
        nodes = guard('nodes', lambda: node_streams(m, h))
        if nodes and res['draws']:
            blocks, draw_block, dnodes = nodes
            block_node = {b: i for i, n in enumerate(dnodes) for b in n['blocks']}
            uv = uv_anims(m, h, blocks)
            vu = block_states(m, h, blocks)
            res['draws'] = [dr for dr in res['draws'] if dr['off'] in draw_block]       # the others no node draws (node_streams)
            for dr in res['draws']:
                dr['block'] = draw_block.get(dr['off'])
                dr['matrix'] = blocks.get(dr['block'], np.eye(4))
                dr['node'] = block_node.get(dr['block'])
                dr['uv_anim'] = uv.get(dr['block'])
                dr.update(vu.get(dr['block'], dict(program=None, env=None, light=None, fog=False)))
        res['anim'] = guard('anim', lambda: stage_anim(m, h))
        res['wind'] = guard('wind', lambda: stage_wind(m, h))
        res['objects'] = guard('objects', lambda: stage_objects(m, h))
        res['model_tables'] = guard('model_tables', lambda: model_tables(m))
        res['filters'] = guard('filters', lambda: screen_filters(m, h))
        if deep:
            tx = guard('textures', lambda: decode_textures(m, h))
            if tx:
                res['descs'], res['texinfo'] = tx
                res['flipbooks'] = guard('flipbooks', lambda: texture_flipbooks(m, h, tx[1]['tracks']))
    res['collision'] = guard('collision', lambda: parse_collision(ch[CHUNK_COLL]))
    res['light'] = guard('light', lambda: a3_parse.parse_param_table(ch[CHUNK_LIGHT]))
    if ch[CHUNK_MMP]:
        res['mmp'] = guard('mmp', lambda: mmp_vag.parse_mmp(ch[CHUNK_MMP]))
    res['chunk_md5'] = [hashlib.md5(c).hexdigest()[:8] if c else '' for c in ch]
    res['_chunks'] = ch
    return res


# =============================================================================== export
def export_stage(path, outdir):
    from PIL import Image
    b = pathlib.Path(path).read_bytes()
    st = parse_stage(b)
    h = st['header']
    os.makedirs(outdir, exist_ok=True)
    descs = st['descs']
    by_pos = {h['pack_start'] + d['pos']: (k, d) for k, d in enumerate(descs)}
    for k, d in enumerate(descs):
        if d['rgba'] is not None:
            Image.fromarray(d['rgba'], 'RGBA').save('%s/tex_%02d_idx%02d.png' % (outdir, k, d['idx']))
    pk = {p['start']: p for p in st['packets']}
    obj = ['# a4 stage %s  (world-space geometry: packets placed by their node matrices, Y up, 1 unit = model unit)' % os.path.basename(path), 'mtllib stage.mtl']
    mtl = []
    base = 1
    used = set()
    for dr in sorted(st['draws'], key=lambda x: x['off']):
        mesh = draw_mesh(dr, pk)
        if mesh is None or not mesh['tris']:
            continue
        key = by_pos.get(dr['desc'])
        name = 'tex_%02d' % key[0] if key else 'none'
        used.add((name, key[0] if key else None))
        n = len(mesh['pos'])
        obj.append('o draw_%x' % dr['off'])
        obj.append('usemtl ' + name)
        obj += ['v %.5f %.5f %.5f' % tuple(v) for v in mesh['pos']]
        if mesh['st'] is not None:
            obj += ['vt %.5f %.5f' % (s, 1.0 - t) for s, t in mesh['st']]
        for a, b2, c in mesh['tris']:
            if mesh['st'] is not None:
                obj.append('f %d/%d %d/%d %d/%d' % (base + a, base + a, base + b2, base + b2, base + c, base + c))
            else:
                obj.append('f %d %d %d' % (base + a, base + b2, base + c))
        base += n
    for name, k in sorted(used, key=lambda x: str(x)):
        mtl.append('newmtl %s' % name)
        mtl.append('Kd 1 1 1')
        if k is not None and descs[k]['rgba'] is not None:
            mtl.append('map_Kd tex_%02d_idx%02d.png' % (k, descs[k]['idx']))
    pathlib.Path(outdir + '/stage.obj').write_text('\n'.join(obj) + '\n')
    pathlib.Path(outdir + '/stage.mtl').write_text('\n'.join(mtl) + '\n')
    if st['collision']:
        c = st['collision']
        lines = ['# collision polygons (triangles), attr in comment']
        for i, t in enumerate(c['verts']):
            for v in t:
                lines.append('v %.5f %.5f %.5f' % tuple(v))
            lines.append('f %d %d %d' % (3 * i + 1, 3 * i + 2, 3 * i + 3))
        pathlib.Path(outdir + '/collision.obj').write_text('\n'.join(lines) + '\n')
    wire_png(st, outdir + '/wire_top.png', (0, 2))
    wire_png(st, outdir + '/wire_side.png', (0, 1))
    for slot_off in (1, 3):
        try:
            tb = pathlib.Path(os.path.dirname(path), '%04d.bin' % (int(os.path.basename(path)[:4]) + slot_off)).read_bytes()
            t = parse_track(tb)
            pathlib.Path('%s/camera_track_slot+%d.csv' % (outdir, slot_off)).write_text(track_csv(t))
        except (OSError, ValueError):
            pass
    return st


def stage_tris(st):
    pk = {p['start']: p for p in st['packets']}
    out = []
    for p in pk.values():
        mesh = packet_mesh(p)
        if mesh:
            for a, b, c in mesh['tris']:
                out.append(mesh['pos'][[a, b, c]])
    return out


def wire_png(st, path, axes=(0, 2), size=900):
    from PIL import Image, ImageDraw
    T = np.array(stage_tris(st))
    if len(T) == 0:
        return
    P = T[:, :, list(axes)].reshape(-1, 2)
    lo = np.percentile(P, 0.5, axis=0)
    hi = np.percentile(P, 99.5, axis=0)
    sc = (size - 20) / max(max(hi - lo), 1e-6)
    im = Image.new('RGB', (size, size), (20, 20, 24))
    d = ImageDraw.Draw(im)
    step = max(1, len(T) // 12000)
    for t in T[::step]:
        q = (t[:, list(axes)] - lo) * sc + 10
        q[:, 1] = size - q[:, 1]
        pts = [tuple(x) for x in q]
        d.line(pts + [pts[0]], fill=(120, 200, 120), width=1)
    im.save(path)


# =============================================================================== summary / catalog
def load_dir(d):
    files = {}
    for f in sorted(os.listdir(d)):
        if f.endswith('.bin'):
            with open(os.path.join(d, f), 'rb') as fh:
                files[int(f[:4])] = fh.read()
    return files


def cmd_summary(d):
    files = load_dir(d)
    stats = collections.Counter()
    cov_pk = []
    errs = []
    nv = nd = 0
    for slot, b in files.items():
        if parse_container(b):
            stats['containers'] += 1
            st = parse_stage(b)
            for e in st['errors']:
                errs.append((slot, e))
            h = st['header']
            if h:
                stats['headers_ok'] += 1
                cov_pk.append(st['packet_bytes'] / st['draw_bytes'])
                nv += st['vertices']
                nd += len(st['draws'] or [])
                stats['packets'] += len(st['packets'])
                dd = st['draws'] or []
                stats['draws_with_tex'] += sum(1 for x in dd if x['desc'] is not None)
                stats['draws'] += len(dd)
                stats['packets_drawn'] += len({x['packet'] for x in dd})
            if st.get('collision'):
                stats['collision_ok'] += 1
                stats['collision_tris'] += st['collision']['ntri']
            if st.get('light'):
                stats['light_ok'] += 1
            if st.get('mmp'):
                stats['mmp_ok'] += 1
            if st.get('descs') is not None:
                stats['descs'] += len(st['descs'])
                stats['tex_decoded'] += sum(1 for x in st['descs'] if x['rgba'] is not None)
        else:
            stats['tracks'] += 1
            try:
                t = parse_track(b)
                stats['tracks_ok'] += 1
                stats['track_frames'] += t['frames']
            except ValueError as e:
                errs.append((slot, 'track: %s' % e))
    print('files:', len(files))
    for k, v in sorted(stats.items()):
        print('  %-18s %d' % (k, v))
    print('vertex packet coverage of draw area: min %.1f%%  mean %.1f%%' % (100 * min(cov_pk), 100 * np.mean(cov_pk)))
    print('vertices %d' % nv)
    print('errors: %d' % len(errs))
    for e in errs[:40]:
        print('  ', e)


def variant_groups(stages):
    """Union-find over stage containers that share chunk 1 (collision table) or chunk 10 (sound bank) bit-for-bit.
    stages: {slot: parse_stage result}.  Returns {slot: group id (smallest slot of the group)}."""
    parent = {s: s for s in stages}

    def find(x):
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x
    for key in (1, 10):
        seen = {}
        for slot, st in stages.items():
            h = st['chunk_md5'][key]
            if not h:
                continue
            if h in seen:
                parent[find(slot)] = find(seen[h])
            else:
                seen[h] = slot
    groups = collections.defaultdict(list)
    for s in stages:
        groups[find(s)].append(s)
    return {s: min(v) for v in groups.values() for s in v}


def cmd_catalog(d, out):
    files = load_dir(d)
    stages = {slot: parse_stage(b) for slot, b in files.items() if parse_container(b)}
    grp = variant_groups(stages)
    cont = sorted(stages)
    rows = ['slot,size,type,stage_slot,variant_group,chunk0_md5,chunk1_md5,chunk2_md5,chunk10_md5,model_version,build_time,'
            'draw_packets,vertices,draw_cmds,textures,coll_tris,coll_cell,sound_entries,track_frames,track_blocks,track_md5,role']
    for slot, b in files.items():
        if slot in stages:
            st = stages[slot]
            h = st['header'] or {}
            f = st.get('footer') or {}
            md = st['chunk_md5']
            nvar = sum(1 for v in grp.values() if v == grp[slot])
            rows.append(','.join(str(x) for x in [
                slot, len(b), 'stage_container', slot, grp[slot], md[0], md[1], md[2], md[10], '0x%x' % h.get('version', 0),
                f.get('stamp', ''), len(st.get('packets', [])), st.get('vertices', 0), len(st.get('draws') or []),
                sum(1 for x in st.get('descs', []) if x['rgba'] is not None), (st['collision'] or {}).get('ntri', ''),
                (st['collision'] or {}).get('cell', ''), (st.get('mmp') or {}).get('count', ''), '', '', '',
                'stage geometry+textures+collision+lighting+sfx (%d variant(s) in group %d)' % (nvar, grp[slot])]))
        else:
            owner = max([c for c in cont if c < slot], default='')
            try:
                t = parse_track(b)
                rows.append(','.join(str(x) for x in [
                    slot, len(b), 'camera_track', owner, grp.get(owner, ''), *[''] * 13,
                    t['frames'], len(t['blocks']), hashlib.md5(b).hexdigest()[:8],
                    'camera path (eye,target) for stage %s, slot offset +%d' % (owner, slot - owner if owner != '' else 0)]))
            except ValueError:
                rows.append('%d,%d,unknown' % (slot, len(b)))
    pathlib.Path(out).write_text('\n'.join(rows) + '\n')
    print('wrote', out, len(rows) - 1, 'rows')


def cmd_sheet(d, out):
    from PIL import Image, ImageDraw
    import tempfile
    files = load_dir(d)
    cells = []
    for slot, b in files.items():
        if parse_container(b):
            st = parse_stage(b, deep=False)
            tf = tempfile.mktemp(suffix='.png')
            wire_png(st, tf, (0, 2), 300)
            if os.path.exists(tf):
                im = Image.open(tf).convert('RGB')
                ImageDraw.Draw(im).text((6, 4), '%04d' % slot, fill=(255, 220, 80))
                cells.append(im)
                os.unlink(tf)
    cols = 9
    rows_ = (len(cells) + cols - 1) // cols
    sheet = Image.new('RGB', (cols * 300, rows_ * 300), (0, 0, 0))
    for i, c in enumerate(cells):
        sheet.paste(c, ((i % cols) * 300, (i // cols) * 300))
    sheet.save(out)


def main(argv):
    if len(argv) < 3:
        print(__doc__)
        return 2
    cmd = argv[1]
    if cmd == 'summary':
        cmd_summary(argv[2])
    elif cmd == 'catalog':
        cmd_catalog(argv[2], argv[3] if len(argv) > 3 else 'a4_catalog.csv')
    elif cmd == 'export':
        export_stage(argv[2], argv[3])
    elif cmd == 'track':
        t = parse_track(pathlib.Path(argv[2]).read_bytes())
        s = track_csv(t)
        if len(argv) > 3:
            pathlib.Path(argv[3]).write_text(s)
        else:
            sys.stdout.write(s)
    elif cmd == 'sheet':
        cmd_sheet(argv[2], argv[3])
    else:
        print(__doc__)
        return 2
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
