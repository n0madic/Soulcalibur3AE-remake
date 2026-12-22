#!/usr/bin/env python3
"""The fighters' light blocks as a saved frame's VU1 packets hold them (docs/formats/root-a4.md 4.1 "Into VU1",
docs/formats/motion-commands.md 5 "The strong hit's light").

A lit draw of a fighter's model node sends its constants with one VIF UNPACK (V4-32, 19 qwords at VU1 0x1ad): the node's
model-view-projection matrix (4 rows, row vectors), the light matrix (the transform tuple (7, p): the block's directions
+0x10..+0x40 in the node's frame, one per column; program 2 puts its highlight direction in the fourth column, FUN_0010ae40),
the four colours (block +0x60..+0x90 x the material's diffuse; program 2's fourth is block +0x50 x the specular entry's
colour), the ambient (min(material ambient + block +0xa0, 1) x the brightness) and constants that are the same in every
packet (the GS offsets, `MARK`, then the clamp and the specular words).  The packet buffers alternate frame by frame: a save
state holds the packets of the frame the picture shows (built on each fighter's previous matrix array and the camera the
render context's pointers still name) and those of the newest frame (the current arrays and the other camera buffer), which
equal the state's evaluated blocks.  `picture_blocks` pairs the two frames' packets node by node and gives the picture's
blocks: what the picture was lit with, where the state's evaluation is a frame later.  The stage's blocks carry their node's
world x the frame's view-projection: `picture_nodes` gives the worlds the picture's frame drew the nodes the state's frame
moved at, and `picture_stage_light` channel 0's block and brightness of the picture's frame.

Program 2's highlight direction is FUN_001041f8's half vector (A10; `FighterLight.half_vector`): normalize(block +0x00 +
normalize(eye - P)), P the body model's instance matrix (slot 1) or a weapon node's own translation [C: every program-2
packet of the 12 states' newest frames to 1e-4].
"""
import base64
import math
import struct
from dataclasses import dataclass
from typing import Any

import numpy as np

UNPACK = 0x6c1381ad                      # VIF UNPACK V4-32 of 0x13 qwords at VU1 0x1ad
MVP, LIGHT, COLOURS, AMBIENT = 0x00, 0x40, 0x80, 0xc0
MARK, MARK_VALUE = 0xd0, (-2048.0, -2048.0)   # the GS offset row every lit packet of this layout carries
QWORDS = 0x13
BLOCK, BLOCK_SIZE = 0x910, 0xc0          # StageLights.BLOCK: the evaluator's blocks, + 0xc0 ch
B_DIRS, B_COLS, B_AMBIENT = 0x00, 0x50, 0xa0
B_WAVE, B_DIM, B_SHARE = 0x10c, 0x8c, 0xcc   # the evaluator's factors of a channel's brightness, + 4 ch (`brightness`)
STAGE_CH = 0                             # the stage's light channel
VOLUME = 1e-4                            # a node whose normalised rows span less gives no light directions (`_volume`)
CHANNELS = (1, 2)                        # P1 / P2's light channels
NODE_TOL = 1e-3                          # a packet's MVP x VP^-1 against a slot's matrix
SAME = 1e-5                              # a colour or direction equal to the block's (x its material's factor, program 1)
BODY_SLOT = 1                            # the body model's instance matrix: program 2's point (FUN_001041f8, mode 1 / 3)
STAGE_UNPACKS = (UNPACK, 0x6c0f81ad)     # a stage block's constants at VU1 0x1ad: the lit (19 qwords) and the unlit (15) layout
EXACT = 1e-5                             # a stage packet's MVP x VP^-1 against a node's world, relative to its largest entry
MOVED_ROT, MOVED_POS = 0.01, 0.1         # the most a node's rows / translation move in a frame (the 21 states: 5.2e-3 / 0.044;
                                         # 912's one node without its packet: the nearest 1.9 / 9.9)
FAR_ROT, FAR_POS = 0.25, 1.0             # ... of a fast one (0792's shards tumble 0.2 / 0.45, 0014's birds move 0.8) ...
FAR_CLEAR = 4.0                          # ... when any other packet and any other node is this many times farther (`_far`)
RIGID = 1e-5                             # a view matrix's rows against an orthonormal set (`picture_viewproj`)
CAMERA_SLOTS = 4                         # the bones whose packets must fit a view-projection (the states: 24 .. 27)


@dataclass
class Packet:
    addr: int
    mvp: np.ndarray                      # 4 x 4
    light: np.ndarray                    # 4 x 4: rows x, y, z, w of the node-frame directions, one light per column
    cols: np.ndarray                     # 4 x 3
    ambient: np.ndarray                  # 3


def packets(ee: bytes) -> list[Packet]:
    """Every lit fighter packet of this layout in EE memory, in address order."""
    w = np.frombuffer(ee[:len(ee) // 4 * 4], '<u4')
    out = []
    for h in np.nonzero(w == UNPACK)[0] * 4:
        q = int(h) + 4
        if q + QWORDS * 0x10 > len(ee) or struct.unpack_from('<2f', ee, q + MARK) != MARK_VALUE:
            continue
        m = np.frombuffer(ee, '<f4', 64, q).reshape(16, 4).astype(np.float64)
        out.append(Packet(int(h), m[0:4], m[4:8], m[8:12, :3], m[12, :3]))
    return out


def rows(b64s: str) -> np.ndarray:
    return np.frombuffer(base64.b64decode(b64s), '<f4')[:16].reshape(4, 4).astype(np.float64)


def eye_of(view: np.ndarray) -> np.ndarray:
    """The camera position of a view matrix (row vectors: p_view = p x V)."""
    return -view[3, :3] @ view[:3, :3].T


def node_frames(data: dict[str, Any], age: int) -> dict[int, np.ndarray]:
    """Per channel the matrix array `age` frames before the fighter's current one (0: current, 1: previous), slots x 4 x 4."""
    out = {}
    for ch, f in zip(CHANNELS, data['fighters']):
        i = (f['arrays'].index(f['cur']) - age) % len(f['arrays'])
        out[ch] = np.frombuffer(base64.b64decode(f['matrices'][i]), '<f4').reshape(-1, 4, 4).astype(np.float64)
    return out


def owned(pks: list[Packet], vp: np.ndarray, frames: dict[int, np.ndarray]) -> list[tuple[Packet, int, int]]:
    """The packets whose MVP is a slot's matrix of exactly one fighter times `vp`: (packet, channel, slot)."""
    inv = np.linalg.inv(vp)
    out = []
    for p in pks:
        m = p.mvp @ inv
        hit = []
        for ch, mats in frames.items():
            err = np.abs(mats - m).max(axis=(1, 2))
            k = int(err.argmin())
            if err[k] < NODE_TOL:
                hit.append((ch, k))
        if len(hit) == 1:
            out.append((p, *hit[0]))
    return out


def pointers_late(ee: bytes, data: dict[str, Any]) -> bool:
    """Whether a state was saved between the frame's packets and the turn of the render context's camera pointers: they still
    name the newest frame's buffer then, and the picture's fighters (the previous arrays) stand on the other one's camera
    [C: 3 of the 42 states of 2026-12-22, s0324_300, strong_000305_d2, strong_001388_d2: every packet of both frames]."""
    pks = packets(ee)
    drawn = lambda cam, age: bool(pks and owned(pks, rows(cam['viewproj']), node_frames(data, age)))   # noqa: E731
    return drawn(data['fx_camera'], 1) and drawn(data, 0) and not drawn(data, 1)


def world_dirs(p: Packet, node: np.ndarray) -> np.ndarray:
    """The packet's four light columns in world space (the node's rows normalised, as the light matrix takes them): 4 x 3."""
    a = node[:3, :3]
    r = a / np.linalg.norm(a, axis=1, keepdims=True)
    return (np.linalg.inv(r) @ p.light[:3]).T


def half_vector(s: np.ndarray, eye: np.ndarray, p: np.ndarray) -> np.ndarray:
    """FUN_001041f8: normalize(s + normalize(eye - p)), s itself when the two are opposite."""
    e = eye - p
    e = e / np.linalg.norm(e)
    if np.array_equal(e, -s):
        return s
    h = e + s
    return h / np.linalg.norm(h)


def from_half(h: np.ndarray, eye: np.ndarray, p: np.ndarray, length: float) -> np.ndarray:
    """The direction s of `length` whose half vector with the eye at `p` is the unit `h` (half_vector's inverse): s = t h - e
    with t = |s + e| the larger root of t^2 - 2 t (h . e) + 1 = length^2, the only positive one from length 1 up (the block's
    directions are unit; shorter ones would have two)."""
    e = eye - p
    e = e / np.linalg.norm(e)
    c = float(h @ e)
    t = c + np.sqrt(max(c * c - 1.0 + length * length, 0.0))
    return t * h - e


def block_of(ev: bytes, ch: int) -> dict[str, np.ndarray]:
    b = BLOCK + BLOCK_SIZE * ch
    v = np.frombuffer(ev, '<f4', BLOCK_SIZE // 4, b).reshape(12, 4).astype(np.float64)
    return dict(dirs=v[0:5, :3].copy(), cols=v[5:10, :3].copy(), ambient=v[10, :3].copy(), raw=v.copy())


def pack(blk: dict[str, np.ndarray]) -> bytes:
    v = blk['raw'].copy()
    v[0:5, :3] = blk['dirs']
    v[5:10, :3] = blk['cols']
    v[10, :3] = blk['ambient']
    return v.astype('<f4').tobytes()


def brightness(ev: bytes, ch: int) -> float:
    """The brightness a channel's draws take (StageLights.stage_brightness, FUN_00115b08; FighterLight.brightness, FUN_00115d70)."""
    wave, dim, share = (struct.unpack_from('<f', ev, o + 4 * ch)[0] for o in (B_WAVE, B_DIM, B_SHARE))
    turn = math.sin(wave * 0.25 * math.tau) if ch == STAGE_CH else 0.5 + 0.5 * math.sin((wave * 0.5 - 0.25) * math.tau)
    return min(max(turn * dim * share, 0.0), 1.0)


def paired_brightness(new: float, pairs: list[tuple]) -> float | None:
    """The brightness of the second frame of `pairs`, `new` the first's: a material of full ambient has min(1 + .., 1) x the
    brightness as its packets' ambient; None without such a pair."""
    vals = [float(b.ambient.mean()) for _, a, b in pairs
            if new > SAME and _same(a.ambient, np.full(3, new)) and np.ptp(b.ambient) <= SAME]
    return float(np.median(vals)) if vals else None


def _same(a: np.ndarray, b: np.ndarray) -> bool:
    return bool(np.abs(a - b).max() <= SAME * max(1.0, float(np.abs(b).max())))


def _pairs(new: list[tuple[Packet, int, int]], pic: list[tuple[Packet, int, int]], ch: int) -> list[tuple]:
    """The two frames' packets of channel `ch` node by node: the n-th packet of a slot in one frame with the n-th of the same slot
    in the other (a slot whose packet counts differ is left out)."""
    by: list[dict[int, list[Packet]]] = [{}, {}]
    for i, lst in enumerate((new, pic)):
        for p, c, k in lst:
            if c == ch:
                by[i].setdefault(k, []).append(p)
    out = []
    for k, a in by[0].items():
        b = by[1].get(k, [])
        if len(a) == len(b):
            out += [(k, x, y) for x, y in zip(a, b)]
    return out


def _material(cols: np.ndarray, lights: np.ndarray) -> np.ndarray | None:
    """The material's diffuse factor in a packet's light colours, `lights` x it channel by channel; None where a channel says
    nothing of it or the colours are not the lights'."""
    power = (lights * lights).sum(axis=0)
    if power.min() <= SAME:
        return None
    own = (cols * lights).sum(axis=0) / power
    return own if own.min() > SAME and _same(cols, own * lights) else None


def _median(vals: list[np.ndarray]) -> np.ndarray | None:
    return np.median(np.array(vals), axis=0) if vals else None


def recover(state: dict[str, np.ndarray], pairs: list[tuple], frames: tuple[dict, dict], eyes: tuple[np.ndarray, np.ndarray],
            ch: int, bright: tuple[float, float] = (1.0, 1.0)) -> tuple[dict[str, np.ndarray], dict[str, Any]]:
    """The block the second frame of `pairs` was lit with, from the first frame's block `state` and the node pairs (`bright`:
    the two frames' brightness, which scales the packets' ambient): the parts
    the paired packets say nothing of stay the state's (`kept`); a pair whose first packet's three directions are not the
    state's is another draw's packet of the same layout (`unlit`: 0.9 and more off in six of the twelve states, the lit ones
    2e-7 at most) and left out."""
    out = {k: v.copy() for k, v in state.items()}
    diffuse, dirs, fourth, spec, spec_col, amb = [], [], [], [], [], []
    unlit = 0
    for k, a, b in pairs:
        na, nb = frames[0][ch][k], frames[1][ch][k]
        da, db = world_dirs(a, na), world_dirs(b, nb)
        if not _same(da[:3], state['dirs'][1:4]):
            unlit += 1
            continue
        dirs.append(db[:3])
        own = _material(a.cols[:3], state['cols'][1:4])
        if own is not None:
            diffuse.append(b.cols[:3] / own)
        if _same(a.ambient / bright[0], state['ambient']):
            amb.append(b.ambient / bright[1])
        if _same(da[3], state['dirs'][4]):                 # program 1: the fourth diffuse light
            if own is not None and _same(a.cols[3], own * state['cols'][4]):
                fourth.append(np.concatenate([db[3], b.cols[3] / own]))
            continue
        s = state['dirs'][0]
        if np.linalg.norm(da[3]) < SAME or np.linalg.norm(db[3]) < SAME:
            continue
        ha = da[3] / np.linalg.norm(da[3])
        for pa, pb in ((frames[0][ch][BODY_SLOT][3, :3], frames[1][ch][BODY_SLOT][3, :3]), (na[3, :3], nb[3, :3])):
            if _same(half_vector(s, eyes[0], pa), ha):      # program 2: the half vector at the body or at the node
                spec.append(from_half(db[3] / np.linalg.norm(db[3]), eyes[1], pb, float(np.linalg.norm(s))))
                nz = np.abs(a.cols[3]) > SAME
                if nz.all():
                    spec_col.append(b.cols[3] * state['cols'][0] / a.cols[3])
                break
    kept = []
    for name, vals, put in (('diffuse', diffuse, lambda v: out['cols'].__setitem__(slice(1, 4), v)),
                            ('directions', dirs, lambda v: out['dirs'].__setitem__(slice(1, 4), v)),
                            ('fourth', fourth, lambda v: (out['dirs'].__setitem__(4, v[:3]), out['cols'].__setitem__(4, v[3:]))),
                            ('specular', spec, lambda v: out['dirs'].__setitem__(0, v)),
                            ('specular colour', spec_col, lambda v: out['cols'].__setitem__(0, v)),
                            ('ambient', amb, lambda v: out.__setitem__('ambient', v))):
        m = _median(vals)
        if m is None:
            kept.append(name)
        else:
            put(m)
    return out, dict(pairs=len(pairs), unlit=unlit, diffuse=len(diffuse), program1=len(fourth), program2=len(spec), kept=kept)


def stage_packets(ee: bytes) -> list[tuple[int, np.ndarray]]:
    """Every packet of either stage block layout in EE memory, in address order: (address, MVP)."""
    w = np.frombuffer(ee[:len(ee) // 4 * 4], '<u4')
    out = []
    for h in np.nonzero(np.isin(w, STAGE_UNPACKS))[0] * 4:
        if int(h) + 0x44 <= len(ee):
            m = np.frombuffer(ee, '<f4', 16, int(h) + 4).reshape(4, 4).astype(np.float64)
            if np.isfinite(m).all():
                out.append((int(h), m))
    return out


def picture_viewproj(ee: bytes, data: dict[str, Any]) -> bytes | None:
    """The view-projection the picture's frame was drawn with (16 floats, bit for bit) where both camera buffers hold the
    newest frame's.  The packets of the stage's nodes at the world's origin (an identity world matrix) are their frame's
    view-projection itself: the one (a rigid view x the context's projection) that puts the most bones of the fighters'
    previous arrays on their packets is the picture's [C: 7 of the 58 states of 2026-12-22, of 0578, 0674 and 0750, 24 .. 27 bones each; the
    newest frame's puts 2 at most].  None when no such packet beats the context's own camera (it is the picture's, or stands
    still)."""
    pks, prev = packets(ee), node_frames(data, 1)
    bones = lambda vp: len({(ch, slot) for _, ch, slot in owned(pks, vp, prev)})   # noqa: E731
    inv = np.linalg.inv(rows(data['proj']))
    best, out = max(bones(rows(data['viewproj'])), CAMERA_SLOTS - 1), None
    for b in {m.astype('<f4').tobytes(): None for _, m in stage_packets(ee)}:
        vp = np.frombuffer(b, '<f4').reshape(4, 4).astype(np.float64)
        view = vp @ inv
        if (np.abs(view[:3, :3] @ view[:3, :3].T - np.eye(3)).max() < RIGID and np.abs(view[:, 3] - (0, 0, 0, 1)).max() < RIGID
                and bones(vp) > best):
            best, out = bones(vp), b
    return out


def _far(nodes: np.ndarray, packs: np.ndarray) -> list[tuple[int, int]]:
    """The pairs (node, packet) of worlds (n x 4 x 4) that are each other's nearest within FAR_ROT and FAR_POS, every other
    packet and every other node FAR_CLEAR times farther (the rows' and the translation's largest changes in units of MOVED_ROT
    and MOVED_POS, summed)."""
    if not len(nodes) or not len(packs):
        return []
    d = np.abs(nodes[:, None] - packs[None])
    rot, pos = d[..., :3, :3].max(axis=(2, 3)), d[..., 3, :3].max(axis=2)
    dist = rot / MOVED_ROT + pos / MOVED_POS
    out = []
    for i, j in enumerate(dist.argmin(axis=1)):
        others = np.concatenate([np.delete(dist[i], j), np.delete(dist[:, j], i)])
        if rot[i, j] < FAR_ROT and pos[i, j] < FAR_POS and (not len(others) or others.min() >= FAR_CLEAR * dist[i, j]):
            out.append((i, int(j)))
    return out


def _stage_frames(ee: bytes, data: dict[str, Any], worlds: dict[str, np.ndarray]) -> tuple[list[tuple], dict[str, list[int]]]:
    """The packets of the stage block layouts with the frame that drew each (picture_nodes): (address, MVP, {frame: (its world
    under that frame's camera, the nodes it equals)}, frame), and the packets' addresses that belong to one frame alone
    (`anchors`; an empty list: the frames cannot be told apart, and no packet is given)."""
    pks = packets(ee)
    vps = dict(new=rows(data['fx_camera']['viewproj']), pic=rows(data['viewproj']))
    keys = list(worlds)
    W = np.array([worlds[k] for k in keys])
    scale = np.maximum(1.0, np.abs(W).max(axis=(1, 2)))
    inv = {k: np.linalg.inv(v) for k, v in vps.items()}
    stage = []
    for h, m in stage_packets(ee):
        per = {}
        for k in vps:
            w = m @ inv[k]
            per[k] = (w, {keys[i] for i in np.nonzero(np.abs(W - w).max(axis=(1, 2)) / scale < EXACT)[0]})
        stage.append((h, m, per))
    anchors = {k: [p.addr for p, _, _ in owned(pks, vps[k], node_frames(data, age))] for k, age in (('new', 0), ('pic', 1))}
    for h, _, per in stage:
        only = [k for k in vps if per[k][1]]
        if len(only) == 1:
            anchors[only[0]].append(h)
    if not all(anchors.values()):
        return [], anchors
    at = {k: np.array(v, np.int64) for k, v in anchors.items()}
    return [(h, m, per, min(at, key=lambda k: int(np.abs(at[k] - h).min()))) for h, m, per in stage], anchors


def picture_nodes(ee: bytes, data: dict[str, Any], worlds: dict[str, np.ndarray]) -> dict[str, Any]:
    """The picture's frame's world of each stage node the state's frame drew somewhere else (`worlds`: the state's node world
    matrices, offset -> 4 x 4; docs/formats/motion-commands.md 5 "It is the frame before"): a stage block's packet carries its
    node's world x the frame's view-projection (no scene matrix); each frame's packets lie in its own buffer, among the packets
    only that frame can have drawn (its fighter packets, `owned`, and the stage packets equal to a node's world x its VP alone),
    each packet taken by the nearest of those; a node of the newest frame's packets whose world x the picture's VP no packet of
    the picture's frame holds moved, and the picture's frame's packet nearest to it (rows within MOVED_ROT, translation within
    MOVED_POS, a world's nodes as one, each packet group and world once, the nearest pairs first; then the faster ones,
    `_far`) gives its world there.
    `world`: offset -> b64 of 16 floats; `drawn` / `kept` / `moved`: the counts of the newest frame's nodes, those the picture
    drew at the same world and those found moved; `camera_lost`: both camera buffers hold the newest frame's camera, the
    picture's packets were drawn with another one and picture_viewproj did not find it, so the port cannot stand where the
    picture was taken: save another frame; `lost`: the moved nodes without a packet of the picture's frame (culled
    there, or moved farther)."""
    out: dict[str, Any] = dict(world={}, drawn=0, kept=0, moved=0, lost=[], camera_lost=False)
    if not worlds:
        return out
    stage, anchors = _stage_frames(ee, data, worlds)
    if not all(anchors.values()):
        out['camera_lost'] = bool(anchors['new']) and data['viewproj'] == data['fx_camera']['viewproj']
        return out
    drawn: set[str] = set()
    kept: set[str] = set()
    groups: dict[bytes, np.ndarray] = {}
    for _, m, per, frame in stage:
        w, hit = per[frame]
        if frame == 'new':
            drawn |= hit
        elif hit:
            kept |= hit
        else:
            groups.setdefault(m.astype('<f4').tobytes(), w)
    moved = sorted(drawn - kept, key=int)
    same: dict[bytes, list[str]] = {}                   # nodes of one world move as one (0102: a ship's root and its parts)
    for k in moved:
        same.setdefault(worlds[k].astype('<f4').tobytes(), []).append(k)
    pairs = []
    for s, ks in same.items():
        for g, w in groups.items():
            d = w - worlds[ks[0]]
            rot, pos = float(np.abs(d[:3, :3]).max()), float(np.abs(d[3, :3]).max())
            if rot < MOVED_ROT and pos < MOVED_POS:
                pairs.append((pos + rot, s, g))
    used: set[bytes] = set()
    done: set[bytes] = set()
    found: dict[bytes, bytes] = {}
    for _, s, g in sorted(pairs, key=lambda t: t[0]):
        if s not in done and g not in used:
            used.add(g)
            done.add(s)
            found[s] = g
    left, free = [s for s in same if s not in done], [g for g in groups if g not in used]
    near = _far(np.array([worlds[same[s][0]] for s in left]), np.array([groups[g] for g in free]))
    found.update({left[i]: free[j] for i, j in near})
    for s, g in found.items():
        for k in same[s]:
            out['world'][k] = base64.b64encode(groups[g].astype('<f4').tobytes()).decode()
    out.update(drawn=len(drawn), kept=len(drawn & kept), moved=len(out['world']), lost=[k for k in moved if k not in out['world']])
    return out


def picture_stage_light(ee: bytes, data: dict[str, Any], worlds: dict[str, np.ndarray],
                        moved: dict[str, np.ndarray]) -> dict[str, Any] | None:
    """Channel 0's block and brightness the picture's frame drew the stage with, as picture_blocks gives the fighters', from
    the lit packets of the stage's nodes (`worlds`; `moved`: those the picture's frame drew elsewhere, picture_nodes): the
    evaluator's dimming at a strong hit moves both within a frame.  None when the two frames' packets cannot be told apart."""
    stage = _stage_frames(ee, data, worlds)[0] if worlds else []
    if not stage:
        return None
    frame_of = {h: f for h, _, _, f in stage}
    ev = base64.b64decode(data['eval'])
    cams = dict(new=(rows(data['fx_camera']['viewproj']), eye_of(rows(data['fx_camera']['view']))),
                pic=(rows(data['viewproj']), eye_of(rows(data['picture_view']))))
    at = dict(new=worlds, pic={**worlds, **moved})
    keys = list(worlds)
    own: dict[str, list[tuple[Packet, int, Any]]] = dict(new=[], pic=[])
    for p in packets(ee):
        kind = frame_of.get(p.addr)
        if kind is None:
            continue
        w = np.array([at[kind][k] for k in keys])
        err = np.abs(w - p.mvp @ np.linalg.inv(cams[kind][0])).max(axis=(1, 2)) / np.maximum(1.0, np.abs(w).max(axis=(1, 2)))
        k = int((err < EXACT).argmax())                  # the first node of that world: nodes of one world stand for each other
        if err[k] < EXACT:
            own[kind].append((p, STAGE_CH, keys[k]))
    # a fighter's packets at a stage node's world (its models' identity) are not the stage's
    state = block_of(ev, STAGE_CH)
    fighters = [block_of(ev, ch)['dirs'][1:4] for ch in CHANNELS]
    pairs = []
    for k, a, b in _pairs(own['new'], own['pic'], STAGE_CH):
        if min(_volume(worlds[k]), _volume(at['pic'][k])) < VOLUME:
            continue
        d = world_dirs(a, worlds[k])[:3]
        if _same(d, state['dirs'][1:4]) or not any(_same(d, f) for f in fighters):
            pairs.append((k, a, b))
    frames = [{STAGE_CH: {BODY_SLOT: np.eye(4), **at[k]}} for k in ('new', 'pic')]   # program 2's point is the node itself
    return _picture_light(ev, STAGE_CH, pairs, (frames[0], frames[1]), (cams['new'][1], cams['pic'][1]))


def _volume(m: np.ndarray) -> float:
    """The volume of a matrix' normalised rows: 0 where they span no space (a node shrunk away) and give no light directions."""
    a = m[:3, :3]
    n = np.linalg.norm(a, axis=1, keepdims=True)
    return abs(float(np.linalg.det(a / n))) if n.min() > 0 else 0.0


def _picture_light(ev: bytes, ch: int, pairs: list[tuple], frames: tuple[dict, dict], eyes: tuple[np.ndarray, np.ndarray]
                   ) -> dict[str, Any]:
    """Channel `ch`'s block and brightness of the second frame of `pairs` with the recovery's counts; `check`: the largest
    difference of the same recovery run back to the newest frame against the state's own block (the method's error)."""
    state = block_of(ev, ch)
    new = brightness(ev, ch)
    pic = paired_brightness(new, pairs)
    bright = (new, new if pic is None else pic) if min(new, 1.0 if pic is None else pic) > SAME else (1.0, 1.0)
    blk, info = recover(state, pairs, frames, eyes, ch, bright)
    back, _ = recover(blk, [(k, b, a) for k, a, b in pairs], frames[::-1], eyes[::-1], ch, bright[::-1])
    if pic is None:
        info['kept'].append('brightness')
    info['check'] = float(max(np.abs(back[n] - state[n]).max() for n in ('dirs', 'cols', 'ambient')))
    return dict(block=base64.b64encode(pack(blk)).decode(), brightness=new if pic is None else pic, **info)


def picture_blocks(ee: bytes, data: dict[str, Any]) -> dict[str, Any]:
    """The light blocks of channels 1 / 2 the picture's frame drew the fighters with (the packets on the previous arrays and
    the render context's camera), each with its pairing's counts and `check` (`_picture_light`)."""
    pks = packets(ee)
    ev = base64.b64decode(data['eval'])
    cams = dict(pic=(rows(data['viewproj']), eye_of(rows(data['picture_view']))),
                new=(rows(data['fx_camera']['viewproj']), eye_of(rows(data['fx_camera']['view']))))
    frames = dict(new=node_frames(data, 0), pic=node_frames(data, 1))
    own = {k: owned(pks, cams[k][0], frames[k]) for k in ('new', 'pic')}
    out: dict[str, Any] = dict(packets=len(pks), owned={k: len(v) for k, v in own.items()})
    for ch in CHANNELS:
        out[str(ch)] = _picture_light(ev, ch, _pairs(own['new'], own['pic'], ch), (frames['new'], frames['pic']),
                                      (cams['new'][1], cams['pic'][1]))
    return out
