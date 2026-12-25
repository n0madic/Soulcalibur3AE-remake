#!/usr/bin/env python3
"""Decoder / exporter / validator for root.olk sub-archive 3 ("event scene packages").

Every a3 file is a chunk container (see tools/chunks.py, docs/formats/chunk-container.md) with the slot layout

    0      script            ('\\x87EVt' header + Shift-JIS scene name + byte code)
    1      motion pack       (u32 count, u32 stamp, offsets, compressed motion clips)
    2..17  camera tracks     (16 slots, eye/target/fov per frame, 32 bytes per frame)
    18     model container   (nested chunk container of PS2 models incl. their GS texture uploads)
    19     always empty
    20     'mmp' sound bank  (SPU2 ADPCM, see tools/mmp_vag.py)     [absent in N=20 files]
    21..   lighting / shader parameter tables (5760 bytes each)

Usage:
    python3 -I tools/a3_parse.py summary <a3dir>          # per-file table + coverage statistics (validates ALL files)
    python3 -I tools/a3_parse.py export  <file> <outdir>   # dump everything decodable from one file
    python3 -I tools/a3_parse.py cam     <file> <slot> [csv]  # print/write one camera track
Library: parse_file(path) -> dict
"""
import collections
import json
import os
import struct
import sys
from typing import Any

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from chunks import parse_container, split  # noqa: E402
import mmp_vag  # noqa: E402

try:                                   # texture decoding re-uses olk-a2's GS memory emulator
    import a2_gstx  # noqa: E402
except ImportError:                    # pragma: no cover
    a2_gstx = None

SCRIPT_MAGIC = 0x74564587          # bytes 87 45 56 74
CAM_SLOTS = range(2, 18)
MODEL_SLOT = 18
MMP_SLOT = 20
PARAM_FIRST = 21
PARAM_SIZE = 5760
PARAM_HDR = 0x80
PARAM_REC = 0xB0
PARAM_NAME_OFF = 0x74


# --------------------------------------------------------------------------------------- script (slot 0)
def parse_script(c) -> dict[str, Any]:
    magic, hsize = struct.unpack_from('<II', c, 0)
    if magic != SCRIPT_MAGIC or hsize not in (0x40, 0x48):
        raise ValueError('bad script header')
    raw = c[8:0x28].split(b'\0')[0]
    name = raw.decode('cp932')
    w = struct.unpack_from('<%dI' % ((hsize - 0x28) // 4), c, 0x28)
    d = dict(name=name, header_size=hsize, words=list(w))
    if hsize == 0x48:
        # the cast of FUN_0028d7f0 [B03]: per actor its fighter id and costume (byte 0 / 2 of its word) and its weapon (-1 the costume's)
        weapons = struct.unpack_from('<4h', c, 0x3c)
        d.update(code_base=w[0], actors=[(c[0x2c + 4 * i], c[0x2e + 4 * i], weapons[i]) for i in range(4)],
                 stage=struct.unpack_from('<H', c, 0x44)[0])
    else:
        d.update(code_base=w[0])
    d['code_len'] = len(c.rstrip(b'\0')) - hsize
    return d


# --------------------------------------------------------------------------------------- motion pack (slot 1)
def parse_motion_pack(c) -> dict[str, Any]:
    n, stamp = struct.unpack_from('<II', c, 0)
    if n == 0 or n > 256:
        raise ValueError('bad clip count')
    offs = list(struct.unpack_from('<%dI' % n, c, 8))
    data0 = (8 + 4 * n + 7) // 8 * 8             # table padded to 8 bytes
    if offs[0] != data0:
        raise ValueError('first clip offset %#x != %#x' % (offs[0], data0))
    ends = offs[1:] + [len(c)]
    if any(offs[i] > ends[i] for i in range(n)) or ends[-1] > len(c):
        raise ValueError('offsets not monotonic')
    clips = []
    for i in range(n):
        if ends[i] == offs[i]:
            clips.append(None)
            continue
        s = c[offs[i]:ends[i]]
        v0, hlen = struct.unpack_from('<HH', s, 0)
        m0, m1 = struct.unpack_from('<II', s, 8)          # channel-presence masks (bones); m1 only used for > 32 channels
        nb = bin(m0).count('1') + bin(m1).count('1')
        if hlen > len(s) or offs[i] % 8 or hlen != 6 * nb - 20:     # header_len == 6*bones - 20 (confirmed on all 1448 clips)
            raise ValueError('bad clip header (clip %d: hlen %d, bones %d)' % (i, hlen, nb))
        clips.append(dict(index=i, off=offs[i], size=len(s), v0=v0, header_len=hlen,
                          bones=nb, mask0=m0, mask1=m1))
    return dict(count=n, stamp=stamp, clips=clips, used=sum(1 for x in clips if x))


# --------------------------------------------------------------------------------------- camera track (slots 2..17)
def parse_camera(c) -> dict[str, Any] | None:
    """Return None for the 256-byte empty stub, else dict(frames, cuts, data=list of 8-float tuples)."""
    typ, one = struct.unpack_from('<II', c, 0)
    if typ != 2 or one != 1:
        raise ValueError('bad camera header')
    cap = struct.unpack_from('<I', c, 12)[0]
    cuts = [x for x in struct.unpack_from('<32H', c, 0x48) if x]
    ver, k, frames, speed, one2, zero, bits, nbytes, z = struct.unpack_from('<HHIfIIIII', c, 0x88)
    if frames == 0:
        if len(c) != 256:
            raise ValueError('stub with unexpected size')
        return None
    if (ver, k, one2, zero, bits) != (1, 4, 1, 0, 256) or nbytes != frames * 28:
        raise ValueError('bad camera block header')
    need = (0xA8 + frames * 32 + 0x7F) // 0x80 * 0x80
    if len(c) != need:
        raise ValueError('size %d != expected %d' % (len(c), need))
    data = [struct.unpack_from('<8f', c, 0xA8 + 32 * i) for i in range(frames)]
    return dict(capacity=cap, frames=frames, speed=speed, cuts=cuts, data=data)


def camera_csv(cam):
    rows = ['frame,eye_x,eye_y,eye_z,target_x,target_y,target_z,fov_rad,extra']
    for i, r in enumerate(cam['data']):
        rows.append(str(i) + ',' + ','.join('%.6g' % v for v in r))
    return '\n'.join(rows) + '\n'


# --------------------------------------------------------------------------------------- models (slot 18)
def parse_model_header(s) -> dict[str, Any]:
    w = struct.unpack_from('<20I', s, 0)
    if s[:1] != b'\x09' or s[2:4] != b'\x1c\x0b':
        raise ValueError('bad model magic')
    d = dict(kind=s[1], words=list(w), size=len(s))
    d.update(node_size=w[3], vtx_end=w[8], dma_start=w[9], footer=w[13], base=w[10], xtra=w[11])
    return d


def parse_footer(s, off) -> dict[str, Any] | None:
    """Model footer @w13: u8[8] build time (see _stamp), then a NUL-terminated ASCII tag (author/tool id),
    then uninitialised tool memory (looks like leaked stack/heap bytes) up to the end of the blob (64 or 176 bytes)."""
    f = s[off:off + 0x40]
    if len(f) < 0x10:
        return None
    name = f[8:].split(b'\0')[0]
    try:
        name = name.decode('ascii')
    except UnicodeDecodeError:
        name = name.hex()
    return dict(stamp=_stamp(f[0:8]), tag=name, tail_len=len(s) - off)


def _stamp(b8):
    # same packing as in 'mmp': day, month, u16 year, sec, min, hour, 0   (0f 06 d5 07 12 2d 14 00 = 2005-06-15 20:45:18)
    return mmp_vag.decode_time(b8)


def scan_gs_uploads(s):
    """Find GS IMAGE uploads inside a model blob: GIFtag(NLOOP=4,REGS=A+D) with BITBLTBUF/TRXPOS/TRXREG/TRXDIR."""
    out = []
    for o in range(0, len(s) - 16 * 8, 16):
        lo, hi = struct.unpack_from('<II', s, o)
        if (lo & 0x7FFF) != 4 or (hi >> 28) != 1 or (hi >> 26) & 3:
            continue
        if struct.unpack_from('<Q', s, o + 8)[0] & 0xF != 0xE:
            continue
        regs = [struct.unpack_from('<QQ', s, o + 16 + 16 * i) for i in range(4)]
        if [r[1] & 0xFF for r in regs] != [0x50, 0x51, 0x52, 0x53]:
            continue
        bb, trx = regs[0][0], regs[2][0]
        ilo, ihi = struct.unpack_from('<II', s, o + 16 + 64)
        out.append(dict(off=o, dbp=(bb >> 32) & 0x3FFF, dbw=(bb >> 48) & 0x3F, psm=(bb >> 56) & 0x3F,
                        w=trx & 0xFFFFFFFF, h=trx >> 32, nloop=ilo & 0x7FFF, flg=(ihi >> 26) & 3,
                        data=o + 16 + 64 + 16))
    return out


def scan_tex0(s):
    """Find TEX0_1/2 A+D writes (reg 0x06/0x07) -> decoded fields."""
    out = []
    for o in range(0, len(s) - 15, 16):
        d, r = struct.unpack_from('<QQ', s, o)
        if r in (6, 7) and d:
            psm = (d >> 20) & 0x3F
            if psm in (0x00, 0x02, 0x13, 0x14, 0x1B, 0x24):
                out.append(dict(off=o, tbp0=d & 0x3FFF, tbw=(d >> 14) & 0x3F, psm=psm, tw=(d >> 26) & 0xF,
                                th=(d >> 30) & 0xF, cbp=(d >> 37) & 0x3FFF, cpsm=(d >> 51) & 0xF,
                                csm=(d >> 55) & 1, csa=(d >> 56) & 0x1F))
    return out



def model_pack(s, h):
    """Slice of a model blob holding the GS texture pack ('03 04 04 00' family): [dma_start, footer)."""
    return s[h['dma_start']:h['footer']]


def pack_descriptors(d, info):
    """a3 texture descriptors: GIFtag(NLOOP=5, A+D) + [TEX1_1, TEX0_1, CLAMP_1, ALPHA_1, TEST_1];
    header word @+8: u8 regs=0x0e, u8 slot (group), u8 idx, u8 segment << 4, u16 width, u16 height.  (a2 packs use ctx2 / 3 regs.)"""
    out = []
    for bv in info['B']:
        pos = bv & ~0xF
        if pos + 16 > len(d):
            continue
        w0, w1, regs, slot, idx, seg, w, h = struct.unpack_from('<IIBBBBHH', d, pos)
        if (w0 & 0x7FFF) != 5 or regs != 0xE or pos + 16 + 80 > len(d):
            continue
        r = {}
        for k in range(5):
            dd, rr = struct.unpack_from('<QQ', d, pos + 16 + 16 * k)
            r[rr & 0xFF] = dd
        if 6 not in r:
            continue
        out.append(dict(idx=idx, slot=slot, seg=seg >> 4, w=w, h=h, tex0=r[6], regs=r))
    return out


def decode_model_textures(s, h):
    """Return list of (descriptor, tex0 fields, RGBA ndarray|None) for one model blob (needs numpy + olk-a2 tools)."""
    if a2_gstx is None:
        raise RuntimeError('tools/a2_gstx.py not importable')
    d = model_pack(s, h)
    info = a2_gstx.parse(d)
    vram = a2_gstx.slot_vram(d, info)
    res = []
    for e in pack_descriptors(d, info):
        tx = a2_gstx.tex0_fields(e['tex0'])
        res.append((e, tx, a2_gstx.decode_texture(vram(e['slot'], e['seg']), tx, e['w'], e['h'])))
    return info, res


def parse_models(c):
    """Slot 18: nested chunk container; each non-empty sub-chunk is one model blob."""
    r = parse_container(c, strict=False)
    if r is None:
        raise ValueError('slot 18 is not a container')
    models = []
    for i, s in enumerate(split(c, strict=False)):
        if not s:
            models.append(None)
            continue
        h = parse_model_header(s)
        h['index'] = i
        h['uploads'] = scan_gs_uploads(s)
        h['tex0'] = scan_tex0(s)
        h['footer_info'] = parse_footer(s, h['footer'])
        try:
            info, tex = decode_model_textures(s, h)
            assert a2_gstx is not None               # decode_model_textures raises without it
            h['pack'] = dict(nA=info['nA'], nB=info['nB'], uploads=len(info['uploads']), stamp=a2_gstx.stamp(*info['D']),
                             textures=[dict(idx=e['idx'], w=e['w'], h=e['h'], psm=tx['psm'], tbp0=tx['tbp0'], cbp=tx['cbp'],
                                            decoded=im is not None) for e, tx, im in tex])
        except Exception as ex:          # noqa: BLE001
            h['pack'] = dict(error=str(ex), textures=[])
        h['blob'] = s
        models.append(h)
    return models


# --------------------------------------------------------------------------------------- parameter tables (21+)
def parse_param_table(c) -> dict[str, Any]:
    if len(c) != PARAM_SIZE:
        raise ValueError('size')
    count = c[0]
    recs = []
    for k in range(32):
        r = c[PARAM_HDR + PARAM_REC * k: PARAM_HDR + PARAM_REC * (k + 1)]
        nm = r[PARAM_NAME_OFF:PARAM_NAME_OFF + 8].split(b'\0')[0]
        recs.append(nm.decode('ascii', 'replace'))
    named = sum(1 for x in recs if x)
    return dict(count=count, flags=(c[1], c[2], c[3]), names=recs[:count], named=named,
                header_floats=list(struct.unpack_from('<8f', c, 4)))


# --------------------------------------------------------------------------------------- whole file
def parse_file(path) -> dict[str, Any]:
    with open(path, 'rb') as f:
        b = f.read()
    r = parse_container(b)
    if r is None:
        raise ValueError('not a chunk container')
    n, offs = r
    ch = split(b)
    res: dict[str, Any] = dict(path=path, n=n, size=len(b), errors=[])
    if n < 20:
        res['errors'].append('N<20')
        return res

    def guard(tag, fn):
        try:
            return fn()
        except Exception as e:          # noqa: BLE001  (coverage statistics want the reason, not a crash)
            res['errors'].append(f'{tag}: {e}')
            return None

    res['script'] = guard('script', lambda: parse_script(ch[0]))
    res['motion'] = guard('motion', lambda: parse_motion_pack(ch[1]))
    cams = {}
    for i in CAM_SLOTS:
        if ch[i]:
            cams[i] = guard(f'cam{i}', lambda i=i: parse_camera(ch[i]))
    res['cameras'] = cams
    res['models'] = guard('models', lambda: parse_models(ch[MODEL_SLOT])) if len(ch[MODEL_SLOT]) > 128 else []
    if ch[19]:
        res['errors'].append('slot 19 not empty')
    if n > MMP_SLOT and ch[MMP_SLOT]:
        def _mmp():
            p = mmp_vag.check(ch[MMP_SLOT])
            if p:
                raise ValueError('; '.join(p))
            return mmp_vag.parse_mmp(ch[MMP_SLOT])
        res['mmp'] = guard('mmp', _mmp)
    params = {}
    for i in range(PARAM_FIRST, n):
        if ch[i]:
            params[i] = guard(f'param{i}', lambda i=i: parse_param_table(ch[i]))
    res['params'] = params
    res['chunks'] = ch
    return res


# --------------------------------------------------------------------------------------- commands
def _write(path, data, mode='wb'):
    with open(path, mode) as f:
        f.write(data)


def cmd_summary(d):
    stats = collections.Counter()
    files = sorted(os.listdir(d))
    print('file  N  size     scene name                       cams(stub) models uploads mmp  params errors')
    for fn in files:
        r = parse_file(os.path.join(d, fn))
        stats['files'] += 1
        if r['errors']:
            stats['files_with_errors'] += 1
        sc = r.get('script') or {}
        cams = r.get('cameras', {})
        real = sum(1 for v in cams.values() if v)
        stub = sum(1 for v in cams.values() if v is None and True)
        models = [m for m in (r.get('models') or []) if m]
        ups = sum(len(m['uploads']) for m in models)
        mm = r.get('mmp')
        print(f"{fn[:4]} {r['n']:2d} {r['size']:8d} {sc.get('name', '?'):28s} {real:3d}({len(cams) - real:2d}) {len(models):3d} {ups:5d} "
              f"{(mm['count'] if mm else 0):4d} {len(r.get('params', {})):3d}   {'; '.join(r['errors'])}")
        stats['script_ok'] += bool(r.get('script'))
        stats['motion_ok'] += bool(r.get('motion'))
        stats['motion_clips'] += (r.get('motion') or {}).get('used', 0)
        stats['camera_tracks'] += real
        stats['camera_stubs_or_empty'] += len(cams) - real
        stats['camera_frames'] += sum(v['frames'] for v in cams.values() if v)
        stats['models'] += len(models)
        stats['gs_uploads'] += ups
        for m in models:
            pk = m.get('pack', {})
            stats['pack_ok'] += 'error' not in pk
            stats['pack_uploads_walked'] += pk.get('uploads', 0)
            stats['textures_described'] += len(pk.get('textures', []))
            stats['textures_decoded'] += sum(1 for t in pk.get('textures', []) if t['decoded'])
        stats['mmp_ok'] += bool(mm)
        stats['mmp_samples'] += (mm or {}).get('count', 0)
        stats['param_tables'] += len([v for v in r.get('params', {}).values() if v])
    print()
    for k, v in stats.items():
        print(f'{k}: {v}')
    return stats['files_with_errors']


def cmd_export(path, out):
    r = parse_file(path)
    os.makedirs(out, exist_ok=True)
    ch = r['chunks']
    meta: dict[str, Any] = dict(n=r['n'], errors=r['errors'], script=r.get('script'))
    _write(os.path.join(out, 'script.bin'), ch[0], 'wb')
    _write(os.path.join(out, 'motion_pack.bin'), ch[1], 'wb')
    for i, cam in r['cameras'].items():
        if cam:
            _write(os.path.join(out, f'camera_{i:02d}.csv'), camera_csv(cam), 'w')
    for m in r.get('models') or []:
        if m:
            _write(os.path.join(out, f"model_{m['index']:02d}.bin"), m['blob'], 'wb')
    meta['models'] = [None if m is None else {k: v for k, v in m.items() if k != 'blob'} for m in (r.get('models') or [])]
    if a2_gstx is not None:
        from PIL import Image
        for m in r.get('models') or []:
            if not m:
                continue
            try:
                _info, tex = decode_model_textures(m['blob'], m)
            except Exception as ex:      # noqa: BLE001
                print('model', m['index'], 'texture decode failed:', ex)
                continue
            for e, tx, im in tex:
                if im is not None:
                    Image.fromarray(im, 'RGBA').save(os.path.join(out, f"model_{m['index']:02d}_tex{e['idx']:02d}.png"))
    if r.get('mmp'):
        _write(os.path.join(out, 'sound_bank.mmp'), ch[MMP_SLOT], 'wb')
        mmp_vag_dir = os.path.join(out, 'sfx')
        os.makedirs(mmp_vag_dir, exist_ok=True)
        m = r['mmp']
        seen = set()
        for e in m['entries']:
            key = (e['off'], e['size'])
            if key in seen:
                continue
            seen.add(key)
            a = m['data_off'] + e['off']
            pcm = mmp_vag.decode_vag(ch[MMP_SLOT][a:a + e['size']])
            mmp_vag.write_wav(os.path.join(mmp_vag_dir, f"{e['idx']:02d}.wav"), pcm, mmp_vag.safe_rate(e))
        meta['mmp'] = {k: v for k, v in m.items()}
    meta['params'] = r.get('params')
    _write(os.path.join(out, 'meta.json'), json.dumps(meta, indent=1, default=str), 'w')
    print('exported', path, '->', out, '| errors:', r['errors'])


def main(argv):
    if len(argv) < 3:
        sys.exit(__doc__)
    if argv[1] == 'summary':
        sys.exit(1 if cmd_summary(argv[2]) else 0)
    elif argv[1] == 'export':
        cmd_export(argv[2], argv[3])
    elif argv[1] == 'cam':
        r = parse_file(argv[2])
        cam = r['cameras'][int(argv[3])]
        s = camera_csv(cam)
        if len(argv) > 4:
            _write(argv[4], s, 'w')
        else:
            print(s)
    else:
        sys.exit(__doc__)


if __name__ == '__main__':
    main(sys.argv)
