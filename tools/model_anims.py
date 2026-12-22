#!/usr/bin/env python3
"""The model animations a B03 save state holds in the loaded files (docs/formats/model.md 2.2 "UV animation", 3.2,
docs/formats/stage-geometry.md 3.2, 4.1): the engine steps an op 8's floats, a flip-book's counter and the anim records' angles and
times in place in the model blobs, so the picture's textures and gears stand where the state's floats say, not at the files'.
`fighter_models` finds the fighters' and weapons' blobs in EE, `stage_anims` reads the stage's (tools/state_capture.py `extract`).

Each entry holds the file's values (`init`) and the state's (`live`): a runtime that starts from the file's finds its own by them
(remake/tests/render_state.gd)."""
from __future__ import annotations

import base64
import logging
import os
import re
import struct
import sys
from typing import Any

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import a4_parse  # noqa: E402
import a5_parse  # noqa: E402
import draw_records  # noqa: E402

log = logging.getLogger(__name__)

MAGIC = re.compile(rb'\x09[\x00-\xff]\x1c\x0b')      # a model blob's first word (a5_parse.parse_header)
ALIGN = 16
F32 = 4
_A5_MODELS: dict[str, dict[tuple[int, bytes], tuple[int, bytes]]] = {}     # a5 folder -> `a5_models`


def _floats(b: bytes, at: int, n: int) -> list[float]:
    return list(struct.unpack_from('<%df' % n, b, at))


def a5_models(a5dir: str) -> dict[tuple[int, bytes], tuple[int, bytes]]:
    """{(footer offset, its first draw_records.STAMP bytes): (slot, model blob)} of the CHAR and WEAP files of `a5dir` (the first
    file of several with one model: a costume's two voice languages)."""
    key = os.path.abspath(a5dir)
    if key not in _A5_MODELS:
        out: dict[tuple[int, bytes], tuple[int, bytes]] = {}
        for name in sorted(n for n in os.listdir(a5dir) if n.endswith('.bin')):
            with open(os.path.join(a5dir, name), 'rb') as f:
                data = f.read()
            ch = a5_parse.split(data) if data else None
            if not ch or not ch[0] or not MAGIC.match(ch[0]):
                continue
            blob = bytes(ch[0])
            footer = a5_parse.parse_header(blob)['footer']
            out.setdefault((footer, blob[footer:footer + draw_records.STAMP]), (int(name[:4]), blob))
        _A5_MODELS[key] = out
    return _A5_MODELS[key]


def model_entries(blob: bytes) -> dict[str, list[dict[str, Any]]]:
    """The animated floats of an a5 model: dict(uv = [dict(mode, cols, at, init)] per op 8 with floats, spins / flickers =
    [dict(at, init)] of its records 4 (speed, angle) and 6 (a, b, t))."""
    m = a5_parse.Model(blob)
    seen: dict[int, dict[str, Any]] = {}
    for d in m.draws:
        e = d['entry']
        if e.get('uv_anim'):
            a = e['uv_anim']
            seen[e['uv_at']] = dict(mode=a['mode'], cols=a['cols'], at=e['uv_at'], init=a['values'])
    out: dict[str, list[dict[str, Any]]] = dict(uv=list(seen.values()), spins=[], flickers=[])
    for op, _ch, at in a5_parse.anim_records(blob, m.h):
        if op == a5_parse.ANIM_ROTATION:
            out['spins'].append(dict(at=at, init=_floats(blob, at, 2)))
        elif op == a5_parse.ANIM_FLICKER:
            out['flickers'].append(dict(at=at, init=_floats(blob, at, 3)))
    return out


def _live(ee: bytes, base: int, entries: dict[str, list[dict[str, Any]]]) -> dict[str, list[dict[str, Any]]]:
    return {k: [{**{n: v for n, v in e.items() if n != 'at'}, 'live': _floats(ee, base + e['at'], len(e['init']))} for e in es]
            for k, es in entries.items()}


def fighter_models(ee: bytes, a5dir: str) -> list[dict[str, Any]]:
    """The a5 models loaded in EE, by address: [dict(slot, base, uv, spins, flickers)] (`model_entries` with `live`)."""
    models = a5_models(a5dir)
    out = []
    for hit in MAGIC.finditer(ee):
        b = hit.start()
        if b % ALIGN or b + draw_records.MODEL_HEAD > len(ee):
            continue
        footer = struct.unpack_from('<20I', ee, b)[draw_records.W_FOOTER] - b
        if not 0 < footer < len(ee) - b:
            continue
        known = models.get((footer, ee[b + footer:b + footer + draw_records.STAMP]))
        if known:
            out.append(dict(slot=known[0], base=b, **_live(ee, b, model_entries(known[1]))))
    return out


def stage_anims(ee: bytes, base: int, m: bytes, h: dict[str, Any], draws: list[dict[str, Any]]) -> dict[str, Any]:
    """The stage model's (`m`, `h`, its draws `draws`: a4_parse's) animated floats in the state: dict(uv = [dict(node, mode,
    cols, init, live)] per block with an op 8, books = [dict(count, init = [rate, frame], live)] per flip-book counter)."""
    uv = {}
    for d in draws:
        a = d['uv_anim']
        if a:
            uv[a['at']] = dict(node=d['node'], mode=a['mode'], cols=a['cols'], init=a['values'],
                               live=_floats(ee, base + a['at'], len(a['values'])))
    books = []
    for count, rate, frame in a4_parse.flipbook_counters(m, h):
        books.append(dict(count=count, init=_floats(m, rate, 1) + _floats(m, frame, 1),
                          live=_floats(ee, base + rate, 1) + _floats(ee, base + frame, 1)))
    return dict(uv=list(uv.values()), books=books)
