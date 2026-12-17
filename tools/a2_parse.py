#!/usr/bin/env python3
"""Parser / classifier / extractor for root.olk sub-archive #2 (a2) of Soul Calibur III Arcade Edition.

Documentation: docs/formats/root-a2.md (families), docs/formats/mmp.md (sound-bank container).

Families recognised (see docs):
  gstx    '03 04 04 00' / '02 04 04 00'  GS texture pack: pre-baked PS2 DMA chain of GS uploads + TEX0 descriptors
  mmp     'mmp\\0'                        SPU2 sound bank container (PHDp tables + VAG/ADPCM data)
  chunks  u32 N, N+1 offsets              generic chunk container (tools/chunks.py); chunks may be gstx / langtext / ...
  ps2d    'PS2D'                          PS2 memory-card icon.sys (964 B)
  text    ASCII word lists                name-entry filter word lists
  credits u16-command text stream         staff-roll script
  other   everything else (listed as 'unknown' in stats)

Usage (always python3 -I):
  python3 -I tools/a2_parse.py stats  <a2_dir>                     # classify all files, validate, coverage table
  python3 -I tools/a2_parse.py tree   <a2_dir> [NNNN ...]          # per-file structure
  python3 -I tools/a2_parse.py tex    <a2_dir> <outdir> [NNNN ...] # export every texture of gstx files (also nested chunks) to PNG
  python3 -I tools/a2_parse.py mmp    <a2_dir> [NNNN ...]          # dump mmp banks/entries
  python3 -I tools/a2_parse.py lang   <a2_dir> <outdir>            # dump UI text tables of the 7 language files to .txt

Library: classify(bytes) -> kind, parse_mmp(bytes), parse_langtable(bytes), a2_gstx.parse(bytes) ...
"""
import os
import pathlib
import sys
import struct
import collections
from typing import Any

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import chunks as CH          # noqa: E402
import a2_gstx as GX         # noqa: E402

LANG_IDS = {0: 'Japanese', 1: 'English', 3: 'German', 4: 'French', 5: 'Spanish', 6: 'Italian', 7: 'Korean'}


# ---------------------------------------------------------------- helpers
def stamp_bytes(u0, u1):
    """Build stamp used by Namco tools: u32 {day, month, year16}, u32 {sec, min, hour, 0}."""
    return GX.stamp(u0, u1)


# ---------------------------------------------------------------- mmp
def parse_mmp(b) -> dict[str, Any]:
    """Parse an 'mmp' sound-bank container. Returns dict (see docs/formats/mmp.md) or raises ValueError."""
    if b[:4] != b'mmp\0':
        raise ValueError('no mmp magic')
    size, st0, st1, ver, nb = struct.unpack_from('<IIIII', b, 4)[0:1] + struct.unpack_from('<II', b, 8) + struct.unpack_from('<II', b, 0x10)
    pairs = struct.unpack_from('<%dI' % (nb * 4), b, 0x18)
    banks = []
    for k in range(nb):
        phdp_off, phdp_len, data_off, data_len = pairs[4 * k:4 * k + 4]
        bank: dict[str, Any] = dict(phdp_off=phdp_off, phdp_len=phdp_len, data_off=data_off, data_len=data_len, entries=[])
        if b[phdp_off:phdp_off + 4] != b'PHDp':
            raise ValueError('bank %d: no PHDp at %#x' % (k, phdp_off))
        ver16, z16, count, tbl_end, total = struct.unpack_from('<HHHHI', b, phdp_off + 4)
        bank.update(phdp_ver=ver16, count=count, tbl_len=tbl_end, wave_bytes=total)
        for i in range(count):
            e = phdp_off + 0x10 + 0x50 * i
            w = struct.unpack_from('<20I', b, e)
            ent: dict[str, Any] = dict(idx=w[0] & 0xffff, b2=(w[0] >> 16) & 255, b3=w[0] >> 24, w=w, size=w[14], off=w[15])
            ent['inside'] = ent['off'] + ent['size'] <= data_len
            ent['vag_ok'] = False
            if ent['inside'] and ent['size'] >= 16 and ent['size'] % 16 == 0:
                last = b[data_off + ent['off'] + ent['size'] - 16:data_off + ent['off'] + ent['size']]
                ent['vag_ok'] = bool(last[1] & 1)           # end-of-sample flag on the last ADPCM block
            bank['entries'].append(ent)
        banks.append(bank)
    return dict(size=size, stamp=stamp_bytes(st0, st1), ver=ver, nbanks=nb, banks=banks)


# ---------------------------------------------------------------- language tables (0009..0015)
def parse_langtable(c):
    """chunk: u32 lang, u32 count, u32 offsets[count] (relative to the string area), NUL-terminated strings."""
    lang, cnt = struct.unpack_from('<II', c, 0)
    offs = struct.unpack_from('<%dI' % cnt, c, 8)
    base = 8 + 4 * cnt
    out = []
    for o in offs:
        e = c.find(b'\0', base + o)
        out.append(c[base + o:e if e >= 0 else len(c)])
    return lang, out


def decode_text(lang, s):
    if lang in (1, 3, 4, 5, 6):
        return s.decode('latin-1')
    return None        # Japanese / Korean use a custom 2-byte font index code (not decoded)


# ---------------------------------------------------------------- PS2D icon.sys
def parse_icon_sys(b) -> dict[str, Any]:
    """PS2 icon.sys (964 bytes): magic, title line-break, bg alpha, 4 bg corner colours (u32 r,g,b,a),
    3 light directions + 3 light colours + ambient (vec4 floats), 68-byte Shift-JIS title, 3 x 64-byte icon file names."""
    magic, _, title_br, _, bg_alpha = struct.unpack_from('<4sHHII', b, 0)
    bg = [struct.unpack_from('<4I', b, 0x10 + 16 * i) for i in range(4)]
    ldir = [struct.unpack_from('<4f', b, 0x50 + 16 * i) for i in range(3)]
    lcol = [struct.unpack_from('<4f', b, 0x80 + 16 * i) for i in range(3)]
    amb = struct.unpack_from('<4f', b, 0xb0)
    title = b[0xc0:0x104].decode('shift_jis', 'replace').rstrip('\0')
    names = [b[o:o + 64].split(b'\0')[0].decode('ascii', 'replace') for o in (0x104, 0x144, 0x184)]
    return dict(magic=magic, title_linebreak=title_br, bg_alpha=bg_alpha, bg=bg, light_dirs=ldir, light_colors=lcol,
                ambient=amb, title=title, files=names)


# ---------------------------------------------------------------- classification
def container(b):
    """CH.parse_container of a file that classify() calls 'chunks' (never None there)."""
    r = CH.parse_container(b, strict=False)
    assert r is not None
    return r


def classify(b):
    m = b[:4]
    if m in (b'\x03\x04\x04\x00', b'\x02\x04\x04\x00'):
        return 'gstx'
    if m == b'mmp\0':
        return 'mmp'
    if m == b'PS2D':
        return 'ps2d'
    if m[0] == 0x09 and m[2:] == b'\x1c\x0b':
        return 'model0b1c0e09'
    t = b.rstrip(b'\0')
    if len(t) > 8 and all(c in (10, 13) or 0x20 <= c < 0x7f for c in t):
        return 'text'
    if m[:2] == b'\x0d\x00' and b'SOULCALIBUR' in b[:64]:
        return 'credits'
    r = CH.parse_container(b, strict=False)
    if r is not None and r[0] <= 64 and 4 * (r[0] + 2) <= r[1][0] <= 0x1000 and r[1][-1] == len(b):
        return 'chunks'
    if m == b'\x0c\x02\x00\x00' and len(b) == 5760:
        return 'param0c02'
    if len(b) == 1600 and b[:4] == b'\x10\x27\x00\x00':
        return 'table2710'
    if b[:6] == b'\x00\x00\x01\x00\x04\x00' and struct.unpack_from('<I', b, 8)[0] == 15:
        return 'quadlist'
    return 'other'


def chunk_kind(c):
    if not c:
        return 'empty'
    m = c[:4]
    if m in (b'\x03\x04\x04\x00', b'\x02\x04\x04\x00'):
        return 'gstx'
    if m == b'mmp\0':
        return 'mmp'
    if m == b'\x09\x0e\x1c\x0b':
        return 'model0b1c0e09'
    if m == b'WP10':
        return 'WP10'
    if len(c) > 0x20 and c[0] == 0x80 and c[1] == 0 and b'(c)CRI' in c[:0x40]:
        return 'adx'
    if m == b'\xa5\x53\x63\x46':
        return 'a5536346'
    return 'raw:' + c[:4].hex()


# ---------------------------------------------------------------- model blobs (0x0b1c0e09)
def model_header(c) -> dict[str, Any]:
    """Header words of a model blob (layout documented in docs/formats/a3-scene-package.md section 6 and root-a2.md)."""
    w = struct.unpack_from('<20I', c, 0)
    return dict(words=w, node_size=w[3], vtx_end=w[8], dma_start=w[9], footer=w[13])


def model_pack(c):
    """Slice of a model blob holding the embedded GS texture pack: [w9, w13)."""
    h = model_header(c)
    return c[h['dma_start']:h['footer']]


def model_footer(c):
    h = model_header(c)
    f = c[h['footer']:h['footer'] + 0x40]
    u0, u1 = struct.unpack_from('<II', f, 0)
    return GX.stamp(u0, u1), f[8:].split(b'\0')[0].decode('ascii', 'replace')


# ---------------------------------------------------------------- gstx validation / coverage
def gstx_coverage(d, info):
    """Return (accounted_bytes, unexplained_nonzero_bytes)."""
    n = len(d)
    cov = bytearray(n)

    def mark(s, e):
        s = max(0, s); e = min(n, e)
        if e > s:
            cov[s:e] = b'\x01' * (e - s)
    mark(0, 0x20)
    for pos, nm, qwc, a in info['chain']:
        mark(pos, pos + 16)
        if nm == 'cnt':
            mark(pos + 16, pos + 16 + 16 * qwc)
        if nm == 'ref':
            mark(a, a + 16 * qwc)
    for dsc in info['descs']:
        mark(dsc['pos'], dsc['pos'] + 16 + 16 * dsc['nloop'])
    offA, offB, offC, offD = info['offs']
    ast = 12 if d[0] == 2 else 20
    mark(offA, offA + ast * info['nA']); mark(offB, offB + 4 * info['nB'])
    mark(offC, offC + 8 * info['nC']); mark(offD, offD + 8)
    unexpl = sum(1 for i in range(n) if not cov[i] and d[i])
    return sum(cov), unexpl


def analyse_gstx(d) -> dict[str, Any]:
    info = GX.parse(d)
    cov, unexpl = gstx_coverage(d, info)
    ok = 0
    kinds = collections.Counter()
    for dsc, g in GX.iter_textures(d, info):
        tx = GX.tex0_fields(dsc['tex0'])
        kinds[GX.PSM.get(tx['psm'], hex(tx['psm']))] += 1
        if g is not None:
            ok += 1
    return dict(info=info, covered=cov, unexplained=unexpl, tex_ok=ok, kinds=kinds,
                stripped=sum(1 for u in info['uploads'] if u['stripped']))


# ---------------------------------------------------------------- commands
def load_dir(d):
    out = {}
    for f in sorted(os.listdir(d)):
        if f.endswith('.bin'):
            out[f[:4]] = pathlib.Path(os.path.join(d, f)).read_bytes()
    return out


def cmd_stats(d):
    files = load_dir(d)
    classes = collections.defaultdict(list)
    for k, b in files.items():
        classes[classify(b)].append(k)
    tot = sum(len(b) for b in files.values())
    print('files %d  bytes %d' % (len(files), tot))
    acc_total = 0
    for kind, ks in sorted(classes.items(), key=lambda x: -len(x[1])):
        size = sum(len(files[k]) for k in ks)
        line = '%-14s files %3d  bytes %9d' % (kind, len(ks), size)
        acc = 0; bad = []
        if kind == 'gstx':
            tex = 0; unexp = 0
            for k in ks:
                try:
                    a = analyse_gstx(files[k])
                except Exception as e:
                    bad.append((k, str(e))); continue
                acc += a['covered']; unexp += a['unexplained']; tex += a['tex_ok']
                if a['unexplained']:
                    bad.append((k, 'unexplained nonzero bytes %d' % a['unexplained']))
            line += '  textures_decoded %d  unexplained_nonzero %d' % (tex, unexp)
        elif kind == 'mmp':
            ne = ok = ext = 0
            for k in ks:
                try:
                    m = parse_mmp(files[k])
                except Exception as e:
                    bad.append((k, str(e))); continue
                bnd = 0x18 + 16 * m['nbanks']
                acc += bnd
                for bk in m['banks']:
                    acc += bk['phdp_len'] + bk['data_len']
                    for en in bk['entries']:
                        ne += 1; ok += en['vag_ok']; ext += (not en['inside'])
            line += '  banks_entries %d  adpcm_end_flag_ok %d  outside_data(external) %d' % (ne, ok, ext)
        elif kind == 'chunks':
            kinds = collections.Counter(); mtex = 0
            for k in ks:
                n, offs = container(files[k])
                for i in range(n):
                    c = files[k][offs[i]:offs[i + 1]]
                    kinds[chunk_kind(c)] += 1
                    if chunk_kind(c) == 'gstx':
                        try:
                            a = analyse_gstx(c); acc += a['covered']
                        except Exception as e:
                            bad.append((k, 'chunk %d gstx: %s' % (i, e)))
                    elif chunk_kind(c) == 'model0b1c0e09':
                        acc += len(c)
                        try:
                            a = analyse_gstx(model_pack(c)); mtex += a['tex_ok']
                        except Exception as e:
                            bad.append((k, 'chunk %d model pack: %s' % (i, e)))
                    elif chunk_kind(c) in ('adx', 'WP10', 'a5536346') or c[:1] == b'\x01':
                        acc += len(c)
                acc += offs[0]
            line += '  chunk kinds %s  model_blob_textures_decoded %d' % (dict(kinds), mtex)
        elif kind in ('ps2d', 'text', 'credits', 'param0c02', 'table2710', 'quadlist'):
            acc = size
        print(line + ('  [accounted %d bytes]' % acc if acc else ''))
        if bad:
            for x in bad[:10]:
                print('    PROBLEM', x)
        if kind in ('other',):
            print('    ', ks)
        acc_total += acc
    print('structurally accounted bytes (headers/tables/payload recognised): %d of %d (%.1f%%)' % (acc_total, tot, 100.0 * acc_total / tot))


def cmd_tree(d, keys):
    files = load_dir(d)
    for k in keys or sorted(files):
        b = files[k]; kind = classify(b)
        print('%s %-12s %d bytes' % (k, kind, len(b)))
        if kind == 'gstx':
            a = analyse_gstx(b); i = a['info']
            print('   version %#x nA=%d nB=%d nC=%d stamp=%s uploads=%d descs=%d stripped=%d kinds=%s' % (
                struct.unpack_from('<I', b, 0)[0], i['nA'], i['nB'], i['nC'], GX.stamp(*i['D']), len(i['uploads']),
                len(i['descs']), a['stripped'], dict(a['kinds'])))
            for dsc in i['descs']:
                tx = GX.tex0_fields(dsc['tex0'])
                print('   tex idx=%d slot=%d %dx%d %s tbp0=%#x tbw=%d cbp=%#x' % (dsc['idx'], dsc['slot'], dsc['w'], dsc['h'],
                      GX.PSM.get(tx['psm'], hex(tx['psm'])), tx['tbp0'], tx['tbw'], tx['cbp']))
        elif kind == 'chunks':
            n, offs = container(b)
            for i in range(n):
                c = b[offs[i]:offs[i + 1]]
                print('   chunk %2d off=%#x len=%d %s' % (i, offs[i], len(c), chunk_kind(c)))
        elif kind == 'mmp':
            m = parse_mmp(b)
            print('   size=%d stamp=%s banks=%d' % (m['size'], m['stamp'], m['nbanks']))
            for bk in m['banks']:
                print('   bank phdp@%#x(+%#x) data@%#x(+%#x) entries=%d wave_bytes=%d' % (
                    bk['phdp_off'], bk['phdp_len'], bk['data_off'], bk['data_len'], bk['count'], bk['wave_bytes']))
        elif kind == 'ps2d':
            print('  ', parse_icon_sys(b))


def cmd_tex(d, outdir, keys):
    from PIL import Image
    files = load_dir(d)
    total = 0
    for k in keys or sorted(files):
        b = files[k]; kind = classify(b)
        items = []
        if kind == 'gstx':
            items.append((k, b))
        elif kind == 'chunks':
            n, offs = container(b)
            for i in range(n):
                c = b[offs[i]:offs[i + 1]]
                if chunk_kind(c) == 'gstx':
                    items.append(('%s_c%02d' % (k, i), c))
                elif chunk_kind(c) == 'model0b1c0e09':
                    items.append(('%s_c%02d_model' % (k, i), model_pack(c)))
        for name, blob in items:
            try:
                info, n = GX.export(None, os.path.join(outdir, name), blob)
            except Exception as e:
                print(name, 'ERROR', e); continue
            total += n
    print('exported', total, 'textures to', outdir)


def cmd_mmp(d, keys):
    files = load_dir(d)
    for k in keys or [k for k in sorted(files) if classify(files[k]) == 'mmp']:
        m = parse_mmp(files[k])
        print('%s size=%d stamp=%s hdr_ver=%#x banks=%d' % (k, m['size'], m['stamp'], m['ver'], m['nbanks']))
        for bi, bk in enumerate(m['banks']):
            print('  bank %d: PHDp@%#x len %#x, data@%#x len %#x, entries %d, wave_bytes %#x' % (
                bi, bk['phdp_off'], bk['phdp_len'], bk['data_off'], bk['data_len'], bk['count'], bk['wave_bytes']))
            for en in bk['entries'][:int(os.environ.get('MMP_ROWS', '4'))]:
                print('    #%d %s size=%#x off=%#x inside=%s vag_end=%s' % (
                    en['idx'], ' '.join('%08x' % x for x in en['w'][:14]), en['size'], en['off'], en['inside'], en['vag_ok']))


def cmd_lang(d, outdir):
    files = load_dir(d)
    os.makedirs(outdir, exist_ok=True)
    for k in sorted(files):
        b = files[k]
        if classify(b) != 'chunks':
            continue
        n, offs = container(b)
        c0 = b[offs[0]:offs[1]]
        if len(c0) < 12 or struct.unpack_from('<I', c0, 0)[0] not in LANG_IDS or n != 8 or b[offs[0] + 8:offs[0] + 12] != b'\0\0\0\0':
            continue
        lang = struct.unpack_from('<I', c0, 0)[0]
        with open(os.path.join(outdir, '%s_%s.txt' % (k, LANG_IDS[lang])), 'w', encoding='utf-8') as f:
            for ci in range(n):
                l, strs = parse_langtable(b[offs[ci]:offs[ci + 1]])
                f.write('## table %d (%d strings)\n' % (ci, len(strs)))
                for si, s in enumerate(strs):
                    t = decode_text(l, s)
                    f.write('%d\t%s\n' % (si, t.replace('\n', '\\n') if t is not None else s.hex()))
        print('wrote', k, LANG_IDS[lang])


if __name__ == '__main__':
    if len(sys.argv) < 3:
        print(__doc__); sys.exit(1)
    cmd, d = sys.argv[1], sys.argv[2]
    if cmd == 'stats':
        cmd_stats(d)
    elif cmd == 'tree':
        cmd_tree(d, sys.argv[3:])
    elif cmd == 'tex':
        cmd_tex(d, sys.argv[3], sys.argv[4:])
    elif cmd == 'mmp':
        cmd_mmp(d, sys.argv[3:])
    elif cmd == 'lang':
        cmd_lang(d, sys.argv[3])
    else:
        print(__doc__); sys.exit(1)
