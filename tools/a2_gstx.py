"""Parser for the '03 04 04 00' GS texture pack (DMA-chain of GS uploads). See docs/formats/root-a2.md."""
import os, sys, struct
import pathlib
from typing import Any

import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from gsmem import GSMem

DMA_NAMES = {0:'refe',1:'cnt',2:'next',3:'ref',4:'refs',5:'call',6:'ret',7:'end'}
PSM = {0:'CT32',1:'CT24',2:'CT16',0xa:'CT16S',0x13:'T8',0x14:'T4',0x1b:'T8H',0x24:'T4HL',0x2c:'T4HH'}

def walk_chain(d, start=0x20, limit=200000):
    pos = start; stack = []; out = []
    for _ in range(limit):
        if pos + 16 > len(d): raise ValueError('chain out of range %#x' % pos)
        w0, w1 = struct.unpack_from('<II', d, pos)
        qwc = w0 & 0xffff; idn = (w0 >> 28) & 7
        out.append((pos, DMA_NAMES[idn], qwc, w1))
        if idn == 0 or idn == 7: break
        if idn == 1: pos += 16 + qwc*16
        elif idn == 2: pos = w1
        elif idn in (3, 4): pos += 16
        elif idn == 5: stack.append(pos + 16); pos = w1
        elif idn == 6:
            if not stack: break
            pos = stack.pop()
    return out

def scan_uploads(d, chain):
    """Find GS host->local uploads in a walked DMA chain: cnt(6 qw: GIFtag A+D x4 + IMAGE tag) + ref(data)."""
    ups = []; i = 0
    while i < len(chain) - 1:
        pos, nm, qwc, a = chain[i]
        if nm == 'cnt' and qwc == 6:
            lo, hi = struct.unpack_from('<QQ', d, pos+16)
            if (hi & 0xf) == 0xe and (lo >> 60) == 1 and (lo & 0x7fff) == 4:
                regs = {}
                for k in range(4):
                    dl, ah = struct.unpack_from('<QQ', d, pos+32+k*16)
                    regs[ah & 0xff] = dl
                nxt = chain[i+1]
                if nxt[1] == 'ref' and 0x50 in regs:
                    bb, rr, pp = regs[0x50], regs[0x52], regs.get(0x51, 0)
                    ups.append(dict(dbp=(bb >> 32) & 0x3fff, dbw=(bb >> 48) & 0x3f, psm=(bb >> 56) & 0x3f,
                                    dsax=(pp >> 32) & 0x7ff, dsay=(pp >> 48) & 0x7ff,
                                    rrw=rr & 0xffff, rrh=(rr >> 32) & 0xffff,
                                    off=nxt[3], qw=nxt[2], tagpos=pos,
                                    stripped=nxt[3] + nxt[2]*16 > len(d)))
                    i += 1
        i += 1
    return ups

def segment_records(d, a) -> list[dict[str, Any]]:
    """Segments of one upload group, from its A record `a` (5 words).  Segment 0 is the A record itself, segment s >= 1
    node s-1 of the linked list at word 1 (the engine's FUN_00119410); both use one layout:
        {u32 master list, u32 next node, u32 base_dbp << 16 | count, u32 tracks, u32 ntracks}
    master list = call...ret program of the segment's uploads; tracks -> ntracks x {u32 frames, u32 nframes}, frames ->
    nframes x u32 offsets of call programs that each upload one flip-book frame (stage-geometry.md 5).
    -> list of dict(start, tracks = [[frame program offsets] per track])."""
    def tracks(tp, nt):
        out = []
        for i in range(nt if 0 < tp and tp + 8 * nt <= len(d) else 0):
            fp, n = struct.unpack_from('<2I', d, tp + 8 * i)
            out.append(list(struct.unpack_from('<%dI' % n, d, fp)) if fp + 4 * n <= len(d) else [])
        return out
    recs: list[dict[str, Any]] = [dict(start=a[0], tracks=tracks(a[3], a[4]))]
    p, seen = a[1], set()
    while p and p not in seen and p + 20 <= len(d):
        seen.add(p)
        start, nxt, _base, tp, nt = struct.unpack_from('<5I', d, p)
        if not 0x20 <= start < len(d): break
        recs.append(dict(start=start, tracks=tracks(tp, nt)))
        p = nxt
    return recs

MAGICS = (0x00040403, 0x00040402)


def is_gstx(d) -> bool:
    """A GS texture pack starts with one of the MAGICS (a chunk container does not: its first word is the chunk count)."""
    return len(d) >= 8 and struct.unpack_from('<I', d, 0)[0] in MAGICS


def parse(d) -> dict[str, Any]:
    """Return dict: header, uploads[], descs[], tail info."""
    magic, nums = struct.unpack_from('<II', d, 0)
    if magic not in MAGICS: raise ValueError('bad magic %#x' % magic)
    nA, nB, nC = nums & 255, (nums >> 8) & 255, (nums >> 16) & 255
    offA, offB, offC, offD = struct.unpack_from('<4I', d, 8)
    astride = 12 if magic == 0x00040402 else 20      # v2 (2003) records are 3 words, v3 5 words
    A = [struct.unpack_from('<5I', d, offA + astride*k) if astride == 20 else
         struct.unpack_from('<3I', d, offA + astride*k) + (0, 0) for k in range(nA)]
    chain = []; groups = []; ups = []; segments = []
    for a in A:
        ch = walk_chain(d, a[0]); chain += ch
        gu = scan_uploads(d, ch); groups.append(gu); ups += gu
        recs = segment_records(d, a) if astride == 20 else [dict[str, Any](start=a[0], tracks=[])]
        for k, r in enumerate(recs):
            r['uploads'] = gu if k == 0 else scan_uploads(d, walk_chain(d, r['start']))
            r['frame0'] = [scan_uploads(d, walk_chain(d, fr[0])) if fr else [] for fr in r['tracks']]
            if k: ups += r['uploads']
        segments.append(recs)
    B = list(struct.unpack_from('<%dI' % nB, d, offB)) if nB else []
    # texture descriptors (B entries): GIFtag(NLOOP=3|5, EOP, A+D) + regs.
    #   a2 packs : TEX1_2(0x15) TEX0_2(0x07) CLAMP_2(0x09)                       (NLOOP=3)
    #   model blobs (a3/a2 chunks): TEX1_1(0x14) TEX0_1(0x06) CLAMP_1 ALPHA_1(0x42) TEST_1(0x47) (NLOOP=5); `alpha` / `test` = those
    #   two registers' values, None when the descriptor has none (a2 packs); a mip-mapped texture adds MIPTBP1_1(0x34) (NLOOP=6:
    #   a5/0086 and 0266 +0x2b10, model.md 2.2 "Texture filter")
    # B[i] = offset | qwc  (qwc 3, 5 or 6)
    descs: list[dict[str, Any]] = []
    for bv in B:
        pos = bv & ~0xf
        if pos + 16 > len(d) or any(x['pos'] == pos for x in descs): continue      # a2/0000: B[0] duplicates B[1]
        w0, w1, regs, slot, idx, seg, w, h = struct.unpack_from('<IIBBBBHH', d, pos)
        nloop = w0 & 0x7fff
        if nloop not in (3, 5, 6) or (w1 >> 28) != 1 or regs != 0xe or pos + 16 + 16 * nloop > len(d): continue
        r = {}
        for k in range(nloop):
            dl, ah = struct.unpack_from('<QQ', d, pos + 16 + 16 * k)
            r[ah & 0xff] = (dl, ah)
        t0 = r.get(0x07) or r.get(0x06)
        if t0 is None: continue
        t1 = r.get(0x15) or r.get(0x14) or (0, 0)
        cl = r.get(0x09) or r.get(0x08) or (0, 0)
        descs.append(dict(pos=pos, idx=idx, slot=slot, seg=seg >> 4, w=w, h=h, tex1=t1[0], tex0=t0[0], clamp=cl[0],
                          cbp_hint=t1[1] >> 48, ctx=2 if 0x07 in r else 1, nloop=nloop,
                          alpha=r[0x42][0] if 0x42 in r else None, test=r[0x47][0] if 0x47 in r else None,
                          miptbp1=r[GS_MIPTBP1][0] if GS_MIPTBP1 in r else None))
    C = [struct.unpack_from('<2I', d, offC + 8*k) for k in range(nC)]
    D = struct.unpack_from('<2I', d, offD)
    return dict(nA=nA, nB=nB, nC=nC, offs=(offA, offB, offC, offD), A=A, B=B, C=C, D=D, chain=chain, groups=groups, segments=segments, uploads=ups, descs=descs)

def stamp(u0, u1):
    day, mon, year = u0 & 255, (u0 >> 8) & 255, u0 >> 16
    sec, mn, hr = u1 & 255, (u1 >> 8) & 255, (u1 >> 16) & 255
    return '%04d-%02d-%02d %02d:%02d:%02d' % (year, mon, day, hr, mn, sec)

def tex0_fields(t) -> dict[str, Any]:
    return dict(tbp0=t & 0x3fff, tbw=(t >> 14) & 63, psm=(t >> 20) & 63, tw=(t >> 26) & 15,
                th=((t >> 30) & 3) | (((t >> 32) & 3) << 2), tcc=(t >> 34) & 1, tfx=(t >> 35) & 3,
                cbp=(t >> 37) & 0x3fff, cpsm=(t >> 51) & 15, csm=(t >> 55) & 1, csa=(t >> 56) & 31, cld=(t >> 61) & 7)

def mip_levels(tex1: int) -> int:
    """TEX1's MXL (bits 2..4): the mip levels past the base one (0: the GS samples the base level alone; model.md 2.2
    "Texture filter")."""
    return (tex1 >> 2) & 7


GS_MIPTBP1 = 0x34                       # MIPTBP1_1: the base pointers and widths of levels 1 .. 3


def lod_bias(tex1: int) -> float:
    """TEX1's K (bits 32..43, signed fixed point with 4 fraction bits): the LOD bias, LOD = log2(1 / |Q|) x 2^L + K with LCM 0
    (model.md 2.2 "Texture filter")."""
    k = (tex1 >> 32) & 0xFFF
    return (k - 0x1000 if k & 0x800 else k) / 16.0


def lod_mode(tex1: int) -> tuple[int, int, int]:
    """TEX1's LCM (bit 0: 1 = the LOD is K alone), MMIN (bits 6..8: the minification filter) and L (bits 19..20)."""
    return tex1 & 1, (tex1 >> 6) & 7, (tex1 >> 19) & 3


GS_MMIN_MIPMAP = (2, 3, 4, 5)          # TEX1 MMIN of the filters that sample mip levels (0 / 1: the base level alone)
GS_MMIN_ROUND = (2, 4)                  # *_MIPMAP_NEAREST: the level is LOD rounded to the nearest; 3 / 5 blend the two levels


def samples_mips(tex1: int) -> bool:
    """Whether the GS samples mip levels of the texture: MXL > 0 and a mip-mapping MMIN (14 stage descriptors set MXL 2 with
    MMIN 1, linear on the base level)."""
    return mip_levels(tex1) > 0 and lod_mode(tex1)[1] in GS_MMIN_MIPMAP


def mip_level_base(miptbp1: int, n: int) -> tuple[int, int]:
    """MIPTBP1's (TBPn, TBWn) of level n = 1 .. 3: 20 bits a level, TBP 14 bits then TBW 6."""
    w = miptbp1 >> (20 * (n - 1))
    return w & 0x3FFF, (w >> 14) & 63


def mip_images(g, tx, tex1, miptbp1, w, h, raw_alpha=False):
    """rgba of a texture's levels 1 .. MXL (TEX1, `mip_levels`), None when one does not decode: each at MIPTBP1's base pointer
    and width (`mip_level_base`), half the size of the level before (at least 1), with the base level's format and CLUT
    (`tx`: its tex0_fields; w, h its size); the packs upload them with the base level (model.md 2.2 "Texture filter").
    `raw_alpha`: the GS's own alpha (`decode_texture`)."""
    out = []
    for n in range(1, mip_levels(tex1) + 1):
        tbp, tbw = mip_level_base(miptbp1, n)
        lv = decode_texture(g, dict(tx, tbp0=tbp, tbw=tbw), max(1, w >> n), max(1, h >> n), raw_alpha)
        if lv is None:
            return None
        out.append(lv)
    return out


def split_alpha(rgba):
    """A raw-alpha decode (`decode_texture` raw_alpha) as (rgba with the alpha scaled 0x80 -> 255, the GS's own alpha plane);
    (None, None) for None."""
    if rgba is None:
        return None, None
    raw = rgba[..., 3].copy()
    rgba[..., 3] = scale_alpha(raw)
    return rgba, raw


def decode_both(g, tx, w, h):
    """`decode_texture` as `split_alpha`'s pair: the material's pixels and the GS's alpha (the glow masks, sc3_gltf.glow_masks)."""
    return split_alpha(decode_texture(g, tx, w, h, raw_alpha=True))


def mip_both(g, tx, tex1, miptbp1, w, h):
    """`mip_images` as (levels with the alpha scaled, their GS alphas); (None, None) when a level does not decode."""
    lv = mip_images(g, tx, tex1, miptbp1, w, h, raw_alpha=True)
    if lv is None:
        return None, None
    pairs = [split_alpha(x) for x in lv]
    return [p[0] for p in pairs], [p[1] for p in pairs]


def apply_upload(g, d, u):
    g.write(u['psm'], u['dbp'], u['dbw'], u['dsax'], u['dsay'], u['rrw'], u['rrh'], d[u['off']:u['off'] + u['qw']*16])

def slot_vram(d, info):
    """-> function (slot, seg) -> GSMem, the GS memory a descriptor of upload group `slot`, segment `seg` is drawn with.
    Descriptor header byte +0x09 = group (A record index), high nibble of +0x0b = segment of that group: the engine's VRAM
    relocation FUN_001194f8 selects descriptors by exactly these two fields [C].  Groups and segments of a pack reuse VRAM
    (CHAR 0008: group 1 over blocks 11328.. of group 0; WEAP 0498 and the stages: segment 2 over segment 0), and the engine
    uploads one group right before the descriptors that use it (FUN_00117848 + FUN_00117708) [C], so the memory is:
    segment 0 of every group in order, then the descriptor's own segment and frame 0 of its flip-book tracks (model.md 6,
    stage-geometry.md 5).  A slot / segment that does not exist leaves the first part alone."""
    segments, cache = info['segments'], {}
    def mem(slot, seg=0):
        key = (slot, seg) if slot < len(segments) and seg < len(segments[slot]) else None
        if key not in cache:
            own = [] if key is None else [segments[slot][seg]['uploads']] + segments[slot][seg]['frame0']
            g = GSMem()
            for grp in info['groups'] + own:
                for u in grp:
                    if not u['stripped']: apply_upload(g, d, u)
            cache[key] = g
        return cache[key]
    return mem

def iter_textures(d, info):
    """Yield (desc, gsmem). Replays the DMA programs against an emulated 4 MiB GS memory.
    nA == nB (e.g. 0304): one program per texture, VRAM reused -> decode descriptor k right after group k.
    otherwise: all groups are loaded first (texture and CLUT may be in different groups), then all descriptors decoded."""
    g = GSMem()
    groups, descs = info['groups'], info['descs']
    def load(grp):
        for u in grp:
            if not u['stripped']: apply_upload(g, d, u)
    if info['nA'] == info['nB'] == len(descs):
        for k, grp in enumerate(groups):
            load(grp)
            yield descs[k], (None if any(u['stripped'] for u in grp) else g)
    else:
        for grp in groups: load(grp)
        stripped = any(u['stripped'] for u in info['uploads'])
        for dsc in descs:
            yield dsc, g

def scale_alpha(a):
    """The GS's alpha (0x80 = 1.0) as an 8-bit image alpha: 0x80 -> 255, more than full clamped."""
    return np.minimum(a.astype(int)*2, 255).astype(np.uint8)

def decode_texture(g, tx, w, h, raw_alpha=False):
    """tx = tex0_fields; returns RGBA uint8 (h,w,4) with alpha scaled 0x80->255 (`raw_alpha`: the GS's own alpha), or None."""
    psm = tx['psm']
    if psm == 0x13:
        idx = g.read8(tx['tbp0'], tx['tbw'], w, h); pal = g.clut(tx['cbp'], 256)
    elif psm == 0x14:
        idx = g.read4(tx['tbp0'], tx['tbw'], w, h); pal = g.clut(tx['cbp'], 16, tx['csa'])
    elif psm in (0x1b, 0x24, 0x2c):
        px = g.read32(tx['tbp0'], tx['tbw'], w, h)
        if psm == 0x1b: idx = (px >> 24).astype(np.uint8); pal = g.clut(tx['cbp'], 256)
        elif psm == 0x24: idx = ((px >> 24) & 15).astype(np.uint8); pal = g.clut(tx['cbp'], 16, tx['csa'])
        else: idx = ((px >> 28) & 15).astype(np.uint8); pal = g.clut(tx['cbp'], 16, tx['csa'])
    elif psm == 0:
        px = g.read32(tx['tbp0'], tx['tbw'], w, h)
        a = px.view(np.uint8).reshape(h, w, 4).copy()
        if not raw_alpha:
            a[..., 3] = scale_alpha(a[..., 3])
        return a
    else:
        return None
    rgba = pal[idx].copy()
    if not raw_alpha:
        rgba[..., 3] = scale_alpha(rgba[..., 3])
    return rgba

def export(path, outdir, d=None):
    import os
    from PIL import Image
    d = d if d is not None else pathlib.Path(path).read_bytes()
    info = parse(d)
    os.makedirs(outdir, exist_ok=True)
    n = 0
    for k, (dsc, g) in enumerate(iter_textures(d, info)):
        if g is None: continue
        tx = tex0_fields(dsc['tex0'])
        im = decode_texture(g, tx, dsc['w'], dsc['h'])
        if im is None: continue
        Image.fromarray(im, 'RGBA').save('%s/tex%03d.png' % (outdir, k)); n += 1
    return info, n

if __name__ == '__main__':
    import sys
    info, n = export(sys.argv[1], sys.argv[2])
    print(n, 'textures;', 'descs', len(info['descs']), 'ups', len(info['uploads']), 'stamp', stamp(*info['D']))
