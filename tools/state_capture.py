#!/usr/bin/env python3
"""Emulator save states at the strong hit's light, and what the port needs to draw their frame (docs/formats/motion-commands.md 5
"The strong hit's light", remake/tests/render_state.gd).

A PCSX2x6 save state (`sstates/*.p2s`, a zip of zstd members) holds EE RAM (`eeMemory.bin`) and the GS's local memory
(`GS.bin`) of one moment: the game's picture and the state it was drawn from, with no PINE read racing the game.
The emulator saves a slot's state into its `sstates` folder: `SC3_SSTATES=<folder>` names it, else PCSX2x6's on macOS
(STATE_DIR); `capture` here and `tools/glow_capture.py` read the slots there (`slot_path`).

    python3 -I tools/state_capture.py capture --states 4 --delays 2,6,10 --out-dir work/captures/states [--slot 1] [--timeout 900]
        [--force STAGE [--layout N]] [--fighters ID,ID]
        (watches channels 1 / 2's light lists; `delay` frames after a new strong-hit light (kind 8, hue 0.015,
        `HitSparks.LIGHT_STRONG`) it saves a state into the slot and copies it to the out dir; --force puts every attract bout
        on that stage (tools/stage_capture.py), e.g. one without a screen filter (stage-geometry.md 3.1, kind 6: the soft glow
        adds a blurred copy of the frame, so the fighters' own colours show only on a stage without one, such as 20 = a4/0358))
    python3 -I tools/state_capture.py extract <state.p2s> <out.json> [--a4-dir work/dvd/ex/a4]   (--a4-dir: stage_nodes,
        their `picture`: light_packets.picture_nodes, the worlds the picture's frame drew the nodes the state's frame moved at)
        (both fighters' ids, variants, weapons and three matrix arrays, the render context's view and projection matrices (the
        fighters' camera; `fx_camera` the other buffer's, the effects', CAMERA), the
        scene matrices, the light evaluator and the strong-hit lights of channels 1 / 2 (level, position, the task's frames left and
        total), the tick (dt), the shadow pass's objects, the effects' draw records (tools/draw_records.py), the light blocks
        the picture's frame drew the fighters with (`picture_light`, tools/light_packets.py: from its VU1 packets, where the
        evaluator already holds the next frame's), the attract bout's profile panel (`panel`: its task's fighter, state and
        slides, `profile_panel`), and the emulator's picture of the moment (`Screenshot.png`, 640 x 480 with the
        display's borders) as <out>.png; `GS.bin`'s local memory, from its byte 425, holds the same frame unscaled (FBP 0x8c,
        PSMCT16) and the shadow pass's mask (FBP 0x168), docs/05 3 "Shadows")
    python3 -I tools/state_capture.py compare <out.json> [--side-by-side out.png]
        (the port's pictures of the state, <out>_port_<age>.png of remake/tests/render_state.gd (age 0: each fighter's current
        matrix array, 1: its previous one, 2: the one before), placed on the game's picture by
        the scale and offset that fit best, and the colours of the game and the port where the port drew a fighter and the game
        drew no overlay (`overlays`: white HUD texts and sparks, the attract's profile panel (`panel_mask`), the effects the state's draw records put there in front of the
        fighters (`fx_mask` of `effects`, depth-tested on <out>_depth_<age>.png; the picture's frame from the game's own packets of
        the reset ordering table, draw_records.picture_strips), or without them the hit's flash about the strong light's point); `red`: those
        pixels the strong light reddens in the port, by its <out>_nored_<age>.png); `sides`: the same for each fighter on its own,
        by the side pictures <out>_side_<age>.png)
"""
import argparse
import base64
import json
import logging
import os
import shutil
import struct
import sys
import time
import zipfile
from typing import Any

import numpy as np
from PIL import Image, ImageFilter

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import a4_parse  # noqa: E402
import draw_records  # noqa: E402
import flame_capture  # noqa: E402
import glow_capture  # noqa: E402
import light_packets  # noqa: E402
import model_anims  # noqa: E402
from light_capture import DATA_SHIFT, EVAL_SIZE, addrs, lights  # noqa: E402
from pine_dump import Pine  # noqa: E402
from pad_script import force_fighters_early  # noqa: E402
from stage_capture import ATTRACT_INTRO, force_stage, layout as stage_layout, stage_files  # noqa: E402
from swing_capture import BUILDS as FIGHTERS, F_COUNTER, read  # noqa: E402
from legend_capture import SCENE as FLOW_SCENE  # noqa: E402

log = logging.getLogger('state_capture')
STATE_DIR = '~/Library/Application Support/PCSX2x6/sstates'   # the emulator's save states on macOS; SC3_SSTATES overrides it
STATE_NAME = 'NM00031 (00000000).%02d.p2s'
KIND, HUE = 0x35, 0xa0                   # light object: kind byte, hue (HSV x) of an effect light (kind 8)
LEVEL, POS = 0x44, 0x90                  # light object: level (EffectLights._update), position (x, y, z, w)
TASK = 0x50                              # an effect light's task holds its light object at +0x50 (EffectLights)
T_LEVEL, T_RATE, T_LEFT, T_TOTAL = 0x154, 0x158, 0x15c, 0x160   # the task's level and decay (life < 0), frames left and total
POINT_KIND = 8
STRONG_HUE = 0.015                       # HitSparks.LIGHT_STRONG (0x5284b0)
WATCHED = (1, 2)                         # the fighters' light channels
GAP = 120                                # frames between two saves
F_ID, F_RES, F_SLOT_ID, F_VARIANT, F_WEAPON = 0x2320, 0x2322, 0x232c, 0x232e, 0x235a   # docs/04 2.2.1
F_SHOWN = 0x2334                       # the body drawn, the weapon drawn (+0x2338): FUN_001e1c20's words
ARRAYS = (0x54d0, 0x94d0, 0xd4d0)        # the fighter's three matrix arrays (test_fighter_pose.gd)
AGES = len(ARRAYS)                       # render_state.gd's pictures: each fighter's current array, its previous one, the one before
DRAWN_AGE = 1                            # the saved picture shows each fighter on its previous array (+0xb98): it fits best on every
                                         # fighter whose red the test compares (tools/test_state_capture.py)
F_CUR, F_PREV = 0xb94, 0xb98            # pointers to this frame's and the previous frame's array
ARRAY_BYTES = ARRAYS[1] - ARRAYS[0]      # a whole array, slots 0 .. 255 (bone k at slot k + 2: the body, the weapon bones, the
                                         # fingers, the helper and spring bones up to slot 0xbc; docs/07 +0x54d0)
CTX = dict(view=0x44c, proj=0x454, scene_inv=0x414, scene=0x418, viewproj=0x448)
CTX_BUFFER = 0x1c0                       # the render context's two camera buffers at its +0 and +0x1c0 (view-projection +0, view +0x40,
                                         # projection +0xc0); its pointers name the current one
CTX_ROT = 0x80                           # a buffer's second view (+0x80): the picture's rotation rows when the view word is the next
                                         # frame's (draw_records.picture_view)
CAMERA = ('view', 'proj', 'viewproj')    # the picture's fighters stand on the current buffer's camera (the other one's while the
                                         # pointers have not turned yet, light_packets.pointers_late; the frame's placement in the
                                         # picture stays constant on it), the effects' draw records on the other one's (`fx_camera`: every visible
                                         # sprite keeps the w of that camera, written by its draw: the newest frame's, a frame after
                                         # the picture [L]), docs formats/motion-commands.md 5
# the shadow volumes (B03, docs/05 3 "Shadows"): an Sdw object's draw callback (+0x1c) and vtable (+0x4c), its instance (task
# +0x50), the ChkLand task's vtable and bytes (side +0x28, floors +0x50 ..), the sides' shadow directions DAT_0042e0c0 and the
# pass's flags DAT_0042b243
SDW_DRAW, SDW_VT, SDW_INST, SDW_INST_SIZE = 0x1f9eb0, 0x4b1190, 0x50, 0x130
CHKLAND_VT, CHKLAND_SIZE = 0x4b3080, 0x100
SHADOW_DIRS, SHADOW_FLAGS = 0x42e0c0, 0x42b243
CTX_SIZE = 0x600
# the attract bout's profile panel (the task's update +0x14: PROFILE B03 0x1eb8d8 = A10 FUN_001ebdc0, PROFILEK B03 0x1ebed0 = A10
# FUN_001ec3b8, the Legend boss bout's P1): the fighter id +0x50, its state +0x54 and the three slides +0x60 (the name, its reading
# and the line), +0x64 (the labels; PROFILEK: the boxes, medal and trophy), +0x68 (the values; PROFILEK: the Diagram); the text
# language DAT_00419e3c (B03 0x41983c, 0: Japanese)
PANEL_UPDATE, PANEL_ID, PANEL_STATE, PANEL_SLIDES = 0x1eb8d8, 0x50, 0x54, 0x60
PANEL_K_UPDATE = 0x1ebed0
PANEL_KINDS = {PANEL_UPDATE: 'PROFILE', PANEL_K_UPDATE: 'PROFILEK'}
T_UPDATE, T_FLAGS, T_DEAD, T_FREE = 0x14, 0xc, 0x25, 0xffff
LANGUAGE = 0x41983c


def u32(b: bytes, o: int) -> int:
    return struct.unpack_from('<I', b, o)[0]


def f32(b: bytes, o: int) -> float:
    return struct.unpack_from('<f', b, o)[0]


def ee_read(ee: bytes, addr: int, size: int) -> bytes:
    """`size` bytes of a save state's EE memory at `addr` (its cached / uncached mirrors folded)."""
    a = addr & 0x0fffffff
    return bytes(ee[a:a + size])


def strong_lights(chans: dict) -> set:
    """The addresses of the strong hit's lights on the watched channels' lists (lights() of light_capture)."""
    out = set()
    for ch in WATCHED:
        for it in chans.get(ch, []):
            lb = base64.b64decode(it['light_bytes'])
            if len(lb) > HUE + 4 and lb[KIND] == POINT_KIND and abs(f32(lb, HUE) - STRONG_HUE) < 1e-6:
                out.add(it['light'])
    return out


def slot_path(slot: int) -> str:
    """The emulator's state file of save slot `slot`: in the folder `SC3_SSTATES` names, else STATE_DIR."""
    return os.path.join(os.path.expanduser(os.environ.get('SC3_SSTATES') or STATE_DIR), STATE_NAME % slot)


def wait_saved(path: str, since: float, timeout: float = 30.0) -> bool:
    """True once `path` was written after `since` and its size held for half a second."""
    t0, last = time.time(), -1
    while time.time() - t0 < timeout:
        if os.path.exists(path) and os.path.getmtime(path) >= since:
            size = os.path.getsize(path)
            if size == last and size > 0:
                return True
            last = size
        time.sleep(0.5)
    return False


def keep_state(pine, slot: int, path: str) -> bool:
    """The game's state now, saved through the emulator's `slot` (written over) and copied to `path`; False when it was not written."""
    src, since = slot_path(slot), time.time() - 1.0
    pine.save_state(slot)
    if not wait_saved(src, since):
        log.warning('the state %s was not written', path)
        return False
    shutil.copyfile(src, path)
    return True


def capture(pine, build: str, states: int, delays: list[int], slot: int, out_dir: str, timeout: float,
            force: int | None = None, layout: int = 0, fighters: list[int] | None = None) -> list[dict[str, Any]]:
    """`fighters`: both sides' fighter ids written into every attract bout at the title's pick, before its battle load
    (`pad_script.force_fighters_early`; the stage, `force`, after it)."""
    if fighters is not None and build != 'B03':
        raise ValueError('--fighters: the B03 addresses alone (tools/pad_script.py)')
    A = addrs(build)
    p1 = FIGHTERS[build]['fighters'][0]
    os.makedirs(out_dir, exist_ok=True)
    src = slot_path(slot)
    out: list[dict[str, Any]] = []
    known: set = set()
    pending: dict[str, Any] | None = None
    last, ticks, last_save, t0 = -1, 0, -GAP, time.time()
    forced = force is None and fighters is None
    while len(out) < states and time.time() - t0 < timeout:
        if not forced:                                   # the next attract bout with `fighters` on `force`
            if fighters is not None:
                ok = force_fighters_early(pine, dict(fighters=fighters, costumes=[0, 1]), timeout - (time.time() - t0))
                log.info('forced fighters %s: %s', fighters, ok)
            if force is not None:
                log.info('forced stage %d over %d', force, force_stage(pine, build, force, timeout - (time.time() - t0), layout))
            forced, known, pending = True, set(), None
        counter = u32(read(pine, p1 + F_COUNTER, 4), 0)
        if counter == last:
            continue
        last, ticks = counter, ticks + 1
        if (force is not None or fighters is not None) and struct.unpack('<i', read(pine, A['stage_var'], 4))[0] == ATTRACT_INTRO:
            forced = False                               # the bout ended: force the next one too
            continue
        _, chans = lights(pine, A['lists'], channels=max(WATCHED) + 1)
        strong = strong_lights(chans)
        fresh = strong - known
        known = strong
        if fresh and pending is None and ticks - last_save >= GAP:
            d = delays[len(out) % len(delays)]
            pending = dict(seen=counter, at=ticks + d, delay=d, light=min(fresh))
        if pending is not None and ticks >= pending['at']:
            since = time.time() - 1.0
            pine.save_state(slot)
            if not wait_saved(src, since):
                log.warning('state of frame %d not written', counter)
                pending = None
                continue
            name = 'strong_%06d_d%d.p2s' % (pending['seen'], pending['delay'])
            shutil.copyfile(src, os.path.join(out_dir, name))
            out.append(dict(pending, requested=counter, file=name))
            log.info('saved %s (light %#x seen at %d, requested at %d)', name, pending['light'], pending['seen'], counter)
            last_save, pending = ticks, None
    with open(os.path.join(out_dir, 'index.json'), 'w') as f:
        json.dump(dict(build=build, slot=slot, states=out), f, indent=1)
    return out


# --- extract -------------------------------------------------------------------------------------------------------------------

def members(path: str) -> dict[str, bytes]:
    with zipfile.ZipFile(path) as z:
        return {n: z.read(n) for n in ('eeMemory.bin', 'Screenshot.png')}


def b64(b: bytes) -> str:
    return base64.b64encode(b).decode()


def picture_buffer(p: int, ctx: int) -> int:
    """The other camera buffer's copy of the render context's matrix pointer `p` (CAMERA: the effect records' camera)."""
    return p + CTX_BUFFER if p - ctx < CTX_BUFFER else p - CTX_BUFFER


_STAGE_FILES: dict[str, Any] = {}        # stage_files per a4 folder (stage_nodes)


SPRING_WIND = 0x55b720                     # B03: W of the last spring pass, the stage's (FUN_001d0958)


def stage_nodes(ee: bytes, a4dir: str) -> dict[str, Any] | None:
    """The stage's node-stream outputs in a B03 state (stage-geometry.md 3.2): the a4 file whose footer the stage file's model
    blob (draw_records.stage_file) holds, and at its file offsets (stage_capture.layout; the blob's pointers are `base + offset`)
    every drawn node's world matrix (`world`: offset -> b64 of 16 floats) and weight word (`weight`: offset -> float), each
    matrix array's current element (`arrays`: header offset -> element offset) and elements (`mem`: first offset -> b64), the
    skinned packets' palettes, the springs' arrays' current element a frame earlier, the picture's (`previous`: they step through
    three buffers, a4_parse.spring_sets) with the wind their last pass took (`wind`), and the model's own animated floats (`anims`, model_anims.stage_anims); None without the
    stage file or its a4 file."""
    sf = draw_records.stage_file(ee)
    if sf is None:
        return None
    files = _STAGE_FILES.setdefault(os.path.abspath(a4dir), stage_files(a4dir))
    stamp = base64.b64decode(sf['stamp'])
    hit = next(((slot, m, h) for slot, (m, h) in files.items()
                if h['footer'] == sf['footer'] and m[h['footer']:h['footer'] + draw_records.STAMP] == stamp), None)
    if hit is None:
        log.warning('no a4 file has the stage footer at %#x', sf['footer'])
        return None
    slot, m, h = hit
    base = sf['base']
    draws = a4_parse.parse_stage(_stage_bytes(a4dir, slot), deep=False)['draws']
    out: dict[str, Any] = dict(slot=slot, base=base, world={}, weight={}, arrays={}, mem={}, previous={})
    arrays = dict(stage_layout(m, h)['arrays'])
    springs = a4_parse.spring_sets(m, h)
    for n in a4_parse.node_streams(m, h)[2]:          # every node, the skinned packets' too (stage_capture.layout's are the
        if n['world'] is not None:                    # rigid drawn ones: a skinned node's weight 0 read as 1)
            out['world'][str(n['world'])] = b64(ee[base + n['world']:base + n['world'] + 0x40])
        if n['weight'] is not None:
            out['weight'][str(n['weight'])] = f32(ee, base + n['weight'])
        if n.get('skin'):                             # their arrays (the gimmick objects' too, 3.1)
            arrays.setdefault(str(n['skin']['array']), a4_parse.array_range(m, springs, n['skin']['array']))
    for pp, (lo, hi) in arrays.items():
        out['arrays'][pp] = u32(ee, base + int(pp)) - base
        out['mem'][str(lo)] = b64(ee[base + lo:base + hi])
    for s in springs:
        pp = str(s['array'])
        if out['arrays'][pp] in s['buffers']:
            out['previous'][pp] = s['buffers'][s['buffers'].index(out['arrays'][pp]) - 1]
            out['wind'] = list(struct.unpack_from('<3f', ee, SPRING_WIND))
    out['anims'] = model_anims.stage_anims(ee, base, m, h, draws)
    return out


def _matrices(b64s: dict[str, str]) -> dict[str, np.ndarray]:
    return {k: np.frombuffer(base64.b64decode(v), '<f4').reshape(4, 4).astype(np.float64) for k, v in b64s.items()}


def _stage_bytes(a4dir: str, slot: int) -> bytes:
    with open(os.path.join(a4dir, '%04d.bin' % slot), 'rb') as f:
        return f.read()


def extract(path: str, build: str = 'B03', a4dir: str | None = None, a5dir: str | None = None) -> dict[str, Any]:
    m = members(path)
    ee = m['eeMemory.bin']
    A = addrs(build)
    fighters = []
    for f in FIGHTERS[build]['fighters']:
        fighters.append(dict(base=f, id=struct.unpack_from('<h', ee, f + F_ID)[0], res=struct.unpack_from('<h', ee, f + F_RES)[0],
                             slot_id=struct.unpack_from('<h', ee, f + F_SLOT_ID)[0], k=ee[f + F_VARIANT], w=ee[f + F_WEAPON],
                             shown=list(struct.unpack_from('<2i', ee, f + F_SHOWN)),
                             counter=u32(ee, f + F_COUNTER), cur=u32(ee, f + F_CUR) - f, prev=u32(ee, f + F_PREV) - f,
                             arrays=list(ARRAYS), matrices=[b64(ee[f + a:f + a + ARRAY_BYTES]) for a in ARRAYS]))
    ctx = u32(ee, A['ctx_ptr'])
    out: dict[str, Any] = dict(file=os.path.basename(path), build=build, fighters=fighters,
                               stage=list(struct.unpack_from('<2I', ee, A['stage_var'])), ctx=b64(ee[ctx:ctx + CTX_SIZE]))
    out['fx_camera'] = {}
    for k, o in CTX.items():
        p = u32(ee, ctx + o)
        out[k] = b64(ee[p:p + 0x40]) if p else None
        if p and k in CAMERA:
            q = picture_buffer(p, ctx)
            out['fx_camera'][k] = b64(ee[q:q + 0x40])
    if out['viewproj'] and light_packets.pointers_late(ee, out):
        out.update({k: out['fx_camera'][k] for k in CAMERA}, fx_camera={k: out[k] for k in CAMERA})
    if out['viewproj'] and out['viewproj'] == out['fx_camera']['viewproj']:       # no buffer holds the picture's any more
        vp = light_packets.picture_viewproj(ee, out)
        if vp:
            out['viewproj'] = b64(vp)
    rotations = [ee[ctx + b + CTX_ROT:ctx + b + CTX_ROT + 0x40] for b in (0, CTX_BUFFER)]
    view, proj, viewproj = (base64.b64decode(out[k]) for k in CAMERA)
    pv, out['picture_view_exact'] = draw_records.picture_view(view, proj, viewproj, rotations)
    out['picture_view'] = b64(pv)
    ev = u32(ee, A['evaluator'])
    out['eval'] = b64(ee[ev:ev + EVAL_SIZE])
    out['sun'] = b64(ee[A['sun']:A['sun'] + 0x10])
    _, chans = lights(ee, A['lists'], channels=max(WATCHED) + 1, rd=ee_read)
    strong = strong_lights(chans)
    out['strong'] = []
    for ch in WATCHED:
        for it in chans.get(ch, []):
            if it['light'] in strong:
                lb = base64.b64decode(it['light_bytes'])
                t = ee_read(ee, it['light'] - TASK, T_TOTAL + 4)
                out['strong'].append(dict(ch=ch, light=it['light'], level=f32(lb, LEVEL),
                                          pos=list(struct.unpack_from('<4f', lb, POS)), task_level=f32(t, T_LEVEL),
                                          rate=f32(t, T_RATE), left=f32(t, T_LEFT), total=f32(t, T_TOTAL)))
    out['dt'] = f32(ee_read(ee, FIGHTERS[build]['c1'], 4), 0)
    if build == 'B03':
        out['flow_scene'] = struct.unpack_from('<i', ee, FLOW_SCENE)[0]   # the game flow's scene (docs/03 2.4): a title has no bout
        out['shadow'] = shadow_tasks(ee)
        out['panel'] = profile_panel(ee)
        out['draws'] = draw_records.extract(ee, build)
        out['flames'] = fl = flame_capture.of_memory(ee)   # Inferno's (stage-geometry.md 3.1 type 18), else None
        if fl and out['draws']['picture']:                 # `picture`: those the picture's frame drew
            across = f32(ee, ctx + draw_records.CTX_FOCAL) * f32(ee, ctx + draw_records.CTX_ASPECT)
            fl['picture'] = flame_capture.of_packets(out['draws']['picture'], rows(out['viewproj']), rows(out['proj']), across)
        out['picture_light'] = light_packets.picture_blocks(ee, out)
        if a5dir:                                     # the fighters' and weapons' op 8 floats, gears and flickers (model_anims)
            out['models'] = model_anims.fighter_models(ee, a5dir)
        if a4dir:
            out['stage_nodes'] = sn = stage_nodes(ee, a4dir)
            if sn:
                out['haze'] = haze_packet(ee, a4dir, sn['slot'])
                # the picture's frame's worlds of the nodes the state's frame moved
                worlds = _matrices(sn['world'])
                sn['picture'] = light_packets.picture_nodes(ee, out, worlds)
                stage_light = light_packets.picture_stage_light(ee, out, worlds, _matrices(sn['picture']['world']))
                if stage_light:
                    out['picture_light'][str(light_packets.STAGE_CH)] = stage_light
                if sn['picture']['camera_lost']:
                    log.warning('%s: both cameras are the newest frame\'s and no packet holds the picture\'s: save another frame',
                                os.path.basename(path))
    return out


def haze_packet(ee: bytes, a4dir: str, slot: int) -> dict[str, Any] | None:
    """The distortion haze's draw packet the picture's frame drew (stage-geometry.md 3.1 type 2), None on a stage without one: of
    the task's three buffers the one built before its current one, the grid as the strips' texture coordinates
    (glow_capture.warp_meshes: `st` rows x strips x 2 x 2, `x` / `y` their edges), and the mix's FIX, mode and colour."""
    try:
        rec = glow_capture.filter_record(a4dir, slot)
    except ValueError:
        return None
    if rec['type'] != glow_capture.HAZE:
        return None
    meshes = sorted(glow_capture.warp_meshes(ee, *rec['cfg'][2:4]), key=lambda m: m['addr'])
    at = [m['addr'] for m in meshes]
    cur = glow_capture.haze_current(ee, at)
    if cur not in at:
        return None
    m = meshes[(at.index(cur) - 1) % len(at)]
    fix, mode, tint = glow_capture.mix_params(rec)
    return dict(st=b64(m['st'].astype('<f4').tobytes()), shape=list(m['st'].shape), x=[int(v) for v in m['x']],
                y=[int(v) for v in m['y']], fix=fix, mode=mode, tint=list(tint))


def shadow_tasks(ee: bytes) -> dict[str, Any]:
    """The shadow pass's objects of a B03 state: every Sdw object's instance, both ChkLand tasks, the directions and the flags."""
    w = np.frombuffer(ee[:len(ee) // 4 * 4], '<u4')
    sdw = []
    for i in np.nonzero(w == SDW_DRAW)[0]:
        t = int(i) * 4 - 0x1c
        if t >= 0 and w[(t + 0x4c) // 4] == SDW_VT:
            sdw.append(dict(task=t, inst=b64(ee[t + SDW_INST:t + SDW_INST + SDW_INST_SIZE])))
    chk = [dict(task=int(i) * 4 - 0x4c, bytes=b64(ee[int(i) * 4 - 0x4c:int(i) * 4 - 0x4c + CHKLAND_SIZE]))
           for i in np.nonzero(w == CHKLAND_VT)[0]]
    return dict(sdw=sdw, chk=chk, dirs=b64(ee[SHADOW_DIRS:SHADOW_DIRS + 0x40]), flags=ee[SHADOW_FLAGS])


def profile_panel(ee: bytes) -> dict[str, Any] | None:
    """The attract bout's profile panel of a B03 state (the live task whose update is one of PANEL_KINDS): {task, kind, id,
    state, slides, language}, None without one."""
    w = np.frombuffer(ee[:len(ee) // 4 * 4], '<u4')
    for i in np.nonzero(np.isin(w, list(PANEL_KINDS)))[0]:
        t = int(i) * 4 - T_UPDATE
        if t < 0 or struct.unpack_from('<H', ee, t + T_FLAGS)[0] == T_FREE or ee[t + T_DEAD]:
            continue
        return dict(task=t, kind=PANEL_KINDS[int(w[i])], id=struct.unpack_from('<i', ee, t + PANEL_ID)[0],
                    state=struct.unpack_from('<i', ee, t + PANEL_STATE)[0],
                    slides=list(struct.unpack_from('<3f', ee, t + PANEL_SLIDES)), language=ee[LANGUAGE])
    return None


# --- compare -------------------------------------------------------------------------------------------------------------------

FRAME = (640, 448)                       # the game's frame buffer (render_state.gd's picture)
# What the displayed picture shows of the scene's 8-bit colour 0 .. 255, the mean over the end copy's dither matrix
# (glow_capture.to_picture: 5 bits a channel, `(X + DIMX + 6) >> 3`): 2 for black, X + 1.75 in between, 248 at the top.
# Regression: the colours were compared as they are up to 248, so a port 1.75 levels too bright read as equal.
SHOWN = glow_capture.to_picture(np.broadcast_to(np.arange(256)[:, None, None, None], (256, 4, 4, 1)).reshape(1024, 4, 1)) \
    .reshape(256, 16).mean(axis=1)
EDGE = 5                                 # the mask shrinks by this window (MinFilter): the silhouette's edge pixels are not compared


def place(port: Image.Image, size: tuple[int, int], s: tuple[float, float], o: tuple[float, float]) -> tuple[np.ndarray, np.ndarray]:
    """The port's RGBA frame scaled by s about its centre, the centre put at o of a picture of `size` (scale and position
    stay independent that way), its colours as the game's displayed picture has them (SHOWN): (rgb float array, mask bool array)."""
    cx, cy = FRAME[0] / 2, FRAME[1] / 2
    data = (1 / s[0], 0, cx - o[0] / s[0], 0, 1 / s[1], cy - o[1] / s[1])
    w = port.transform(size, Image.Transform.AFFINE, data, resample=Image.Resampling.BILINEAR)
    a = w.getchannel('A').point(lambda v: 255 if v == 255 else 0).filter(ImageFilter.MinFilter(EDGE))
    return SHOWN[np.asarray(w.convert('RGB'))].astype(np.float32), np.asarray(a) > 0


FIT_PIXELS = 500                         # fewer fighter pixels than this outside `excl` cannot place the frame (`score`)


def score(game: np.ndarray, port: Image.Image, s: tuple[float, float], o: tuple[float, float],
          excl: np.ndarray | None = None, min_pixels: int = FIT_PIXELS) -> float:
    """The mean difference of the fighters' pixels (but `excl`) with each side's mean taken off (an overall shift of the colours,
    such as a screen filter's glow, does not move the fit)."""
    rgb, m = place(port, (game.shape[1], game.shape[0]), s, o)
    if excl is not None:
        m &= ~excl
    if m.sum() < max(min_pixels, 1):
        return 1e9
    g, q = game[m], rgb[m]
    return float(np.abs((g - g.mean(0)) - (q - q.mean(0))).mean())


FIT_START = (1.0, 427 / 448), (320.0, 239.5)   # sx, sy and the frame centre: the picture's 427 lines between its black borders


def fit(game: np.ndarray, port: Image.Image, excl: np.ndarray | None = None) -> tuple[tuple[float, float], tuple[float, float], float]:
    """The scale and offset of the frame in the picture that fit the port's fighters best, but the game's pixels `excl`
    (coordinate descent, shrinking steps)."""
    p = [*FIT_START[0], *FIT_START[1]]
    best = score(game, port, (p[0], p[1]), (p[2], p[3]), excl)
    for step in ((0.01, 0.01, 2.0, 2.0), (0.004, 0.004, 1.0, 1.0), (0.001, 0.001, 0.25, 0.25)):
        moved = True
        while moved:
            moved = False
            for i in range(4):
                for d in (-step[i], step[i]):
                    q = list(p)
                    q[i] += d
                    v = score(game, port, (q[0], q[1]), (q[2], q[3]), excl)
                    if v < best:
                        best, p, moved = v, q, True
    return (p[0], p[1]), (p[2], p[3]), best


NUDGE_MAX = 1.0                          # picture pixels: a fighter too small to place the frame on its own moves this far at most
NUDGE_STEPS = (0.5, 0.25)                # from the given placement (both fighters'), by its own pixels (`nudge`)
NUDGE_PIXELS = FIT_PIXELS // 5           # fewer than this cannot fit two parameters either (912 P2's 3 pixels beside the panel)


def nudge(game: np.ndarray, port: Image.Image, s: tuple[float, float], o: tuple[float, float],
          excl: np.ndarray | None = None) -> tuple[float, float]:
    """The offset within NUDGE_MAX of `o` (the scale kept) that fits the port's pixels best: the frame's placement differs a
    little per fighter (`compare`), by up to a picture pixel on the eighteen states, which a fighter of fewer than FIT_PIXELS
    pixels cannot fit in four parameters but can in two (`o` itself below NUDGE_PIXELS)."""
    p = list(o)
    best = score(game, port, s, o, excl, NUDGE_PIXELS)
    if best >= 1e9:
        return o
    for step in NUDGE_STEPS:
        moved = True
        while moved:
            moved = False
            for i in range(2):
                for d in (-step, step):
                    q = list(p)
                    q[i] += d
                    if abs(q[i] - o[i]) > NUDGE_MAX:
                        continue
                    v = score(game, port, s, (q[0], q[1]), excl, NUDGE_PIXELS)
                    if v < best:
                        best, p, moved = v, q, True
    return p[0], p[1]


def stats(game: np.ndarray, rgb: np.ndarray, m: np.ndarray) -> dict[str, Any]:
    if not m.any():
        return dict(pixels=0)
    g, q = game[m], rgb[m]
    return dict(pixels=int(m.sum()), game=[round(float(x), 1) for x in g.mean(0)], port=[round(float(x), 1) for x in q.mean(0)],
                diff=[round(float(x), 1) for x in (q - g).mean(0)], abs=round(float(np.abs(q - g).mean()), 2),
                median_abs=[round(float(x), 1) for x in np.median(np.abs(q - g), 0)])


RED_LIT = 24                             # the strong hit's light adds at least this much red to a port pixel (8-bit)
HIT_RADIUS = 100                         # picture pixels about the strong light's point: the hit's flash and sparks (not drawn here)
WHITE, WHITE_GROW = 170, 9               # game pixels with every channel above WHITE (HUD texts, sparks), grown by a WHITE_GROW window
XY_OFFSET = (2048 - FRAME[0] / 2, 2048 - FRAME[1] / 2)   # the GS's XYOFFSET (render_state.gd CENTRE)


def rows(b64s: str) -> np.ndarray:
    return np.frombuffer(base64.b64decode(b64s), '<f4')[:16].reshape(4, 4).astype(np.float64)


def frame_point(data: dict[str, Any], pos: list[float]) -> tuple[float, float] | None:
    """The frame pixel of world point `pos` through the picture's view (`picture_view`) and projection (row vectors), None
    behind the eye."""
    v = np.append(np.asarray(pos[:3], np.float64), 1.0) @ rows(data['picture_view'])
    h = np.append(v[:3], 1.0) @ rows(data['proj'])
    if h[3] <= 0:
        return None
    return h[0] / h[3] - XY_OFFSET[0], h[1] / h[3] - XY_OFFSET[1]


FX_LEVEL = 6                             # 8-bit levels: a pixel the game's effects move by this much or more (draw_records.picture)
FX_GROW = 5                              # the effects' mask grows by this window (the fit's placement and the bilinear port picture)


def fx_mask(change: np.ndarray, size: tuple[int, int], s: tuple[float, float], o: tuple[float, float]) -> np.ndarray:
    """The picture's pixels (`size`, the frame placed by scale s and offset o as `place` does) that the effects' draw records
    move by FX_LEVEL or more (`change`: draw_records.picture's, in frame pixels), grown by FX_GROW."""
    yy, xx = np.mgrid[0:size[1], 0:size[0]]
    fx = np.rint((xx - o[0]) / s[0] + FRAME[0] / 2).astype(int)
    fy = np.rint((yy - o[1]) / s[1] + FRAME[1] / 2).astype(int)
    inside = (fx >= 0) & (fx < FRAME[0]) & (fy >= 0) & (fy < FRAME[1])
    m = np.zeros((size[1], size[0]), np.uint8)
    m[inside] = (change[fy[inside], fx[inside]] >= FX_LEVEL) * 255
    return np.asarray(Image.fromarray(m).filter(ImageFilter.MaxFilter(FX_GROW))) > 0


def overlays(game: np.ndarray, points: list[tuple[float, float]], fx: np.ndarray | None = None) -> np.ndarray:
    """The game's pixels the port's picture cannot hold, from the game's picture and the state alone: white overlays (HUD
    texts, sparks) and the effects `fx` (`fx_mask`), or without them the hit's flash about each point (picture pixels)."""
    white = Image.fromarray(((game.min(2) > WHITE) * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(WHITE_GROW))
    m = np.asarray(white) > 0
    if fx is not None:
        return m | fx
    yy, xx = np.mgrid[0:game.shape[0], 0:game.shape[1]]
    for x, y in points:
        m |= (xx - x) ** 2 + (yy - y) ** 2 < HIT_RADIUS ** 2
    return m


# the profile panel's layout in frame pixels (A10 FUN_001ebdc0, slides a, b, c of +0x60 / +0x64 / +0x68): the name (y 232) and
# its reading (y 274) right-aligned at x 320 - 320 (1 - a) (FUN_00191018), the line FUN_002d9410 at x -320 (1 - a), y 264, 320 x 2
# with a 1-pixel border, the labels at x 32 - 160 (1 - b) and the values at x 128 (192 in English) - 32 (1 - c) on the rows y 296 /
# 328 / 360 (FUN_00190a00, their tops); the Japanese values take about 20 pixels a glyph (Setsuka's 10-glyph weapon spans 128 ..
# 328 in strong_000759_d10) and the longest of the profiles holds 17 glyphs (text ids 0x60001ac + 4 i .. 0x60001ae + 4 i); the
# English values (the small font, `$s`) end at x 615 at most (Zasalamel's birthplace, 423 pixels from x 192: the port's system
# font on the bank's texts, remake/engine/profile_panel.gd)
PANEL_NAME_Y, PANEL_READING_BOTTOM, PANEL_RIGHT = 232, 288, 320
PANEL_ROWS, PANEL_ROW_H = (296, 328, 360), 22
PANEL_LABEL_X, PANEL_LABEL_SLIDE, PANEL_VALUE_X, PANEL_VALUE_X_EN, PANEL_VALUE_SLIDE = 32, 160, 128, 192, 32
PANEL_GLYPH, PANEL_GLYPHS = 20, 17
PANEL_VALUE_RIGHT_EN = 615
PANEL_PAD = 6                            # the texts' dark outline and shadow
# PROFILEK (A10 FUN_001ec3b8): at -160 (1 - b) the slanted boxes (-8, 316) 200 x 20 and (-8, 364) 168 x 20 with their stubs and
# lean (to x 217), the medal (64, 328) and the trophy (64, 372), each 32 x 64 (y 296 .. 404), "Lv. n" at (96, 312); the Diagram at
# (512 + 320 (1 - c), 320) at the scale 0.75: its centre 6 up-left, the diamond 72 out, the labels 66 + 8 up / out (about 24
# wide each side), the values of 100 and more and the crowns below the spots
PANEL_K_LEFT, PANEL_K_RIGHT, PANEL_K_TOP, PANEL_K_BOTTOM = -12, 217, 296, 404
PANEL_K_DIAGRAM, PANEL_K_DIAGRAM_SLIDE, PANEL_K_CENTRE = (512, 320), 320, 6
PANEL_K_REACH_X, PANEL_K_UP, PANEL_K_DOWN = 102, 82, 106


def panel_boxes(panel: dict[str, Any] | None) -> list[tuple[float, float, float, float]]:
    """The frame rectangles (x0, y0, x1, y1) the profile panel draws over (none without one): its name, line and reading, and
    PROFILE's rows of labels and values (in English to x PANEL_VALUE_RIGHT_EN), PROFILEK's boxes, medal and trophy and its
    Diagram."""
    if not panel:
        return []
    a, b, c = panel['slides']
    out = []
    if a > 0:
        out.append((0.0, PANEL_NAME_Y - PANEL_PAD, PANEL_RIGHT * a + PANEL_PAD, PANEL_READING_BOTTOM + PANEL_PAD))
    if panel.get('kind') == 'PROFILEK':
        x = -PANEL_LABEL_SLIDE * (1 - b)
        if b > 0:
            out.append((x + PANEL_K_LEFT - PANEL_PAD, PANEL_K_TOP - PANEL_PAD, x + PANEL_K_RIGHT + PANEL_PAD,
                        PANEL_K_BOTTOM + PANEL_PAD))
        cx = PANEL_K_DIAGRAM[0] + PANEL_K_DIAGRAM_SLIDE * (1 - c) - PANEL_K_CENTRE
        cy = PANEL_K_DIAGRAM[1] - PANEL_K_CENTRE
        if cx - PANEL_K_REACH_X < FRAME[0]:
            out.append((cx - PANEL_K_REACH_X - PANEL_PAD, cy - PANEL_K_UP - PANEL_PAD, cx + PANEL_K_REACH_X + PANEL_PAD,
                        cy + PANEL_K_DOWN + PANEL_PAD))
        return out
    if b > 0 or c > 0:
        label = PANEL_LABEL_X - PANEL_LABEL_SLIDE * (1 - b)
        value = (PANEL_VALUE_X_EN if panel['language'] else PANEL_VALUE_X) - PANEL_VALUE_SLIDE * (1 - c)
        right = (value - PANEL_VALUE_X_EN + PANEL_VALUE_RIGHT_EN if panel['language'] else value + PANEL_GLYPH * PANEL_GLYPHS) \
            + PANEL_PAD
        out.append((min(label, value) - PANEL_PAD, PANEL_ROWS[0] - PANEL_PAD, right, PANEL_ROWS[-1] + PANEL_ROW_H + PANEL_PAD))
    return out


def panel_mask(panel: dict[str, Any] | None, size: tuple[int, int], s: tuple[float, float], o: tuple[float, float]) -> np.ndarray:
    """The picture's pixels (`size`, the frame placed by scale s and offset o as `place` does) under the profile panel's boxes."""
    m = np.zeros((size[1], size[0]), bool)
    for x0, y0, x1, y1 in panel_boxes(panel):
        px = [int(np.floor(o[0] + s[0] * (x0 - FRAME[0] / 2))), int(np.ceil(o[0] + s[0] * (x1 - FRAME[0] / 2)))]
        py = [int(np.floor(o[1] + s[1] * (y0 - FRAME[1] / 2))), int(np.ceil(o[1] + s[1] * (y1 - FRAME[1] / 2)))]
        m[max(py[0], 0):max(py[1], 0), max(px[0], 0):max(px[1], 0)] = True
    return m


SIDE_CHANNELS = (0, 1)                   # render_state.gd's side pictures: P1 red, P2 green; blue is the stage in front of them
SIDE_ON, SIDE_OFF = 200, 50              # a side's pixel: its channel above SIDE_ON, the other two below SIDE_OFF (the resize's
                                         # edges mix a fighter with the other or with the stage)


def sides(base: str, age: int) -> list[np.ndarray] | None:
    """Each fighter's pixels of the port's frame at `age` (render_state.gd's <state>_side_<age>.png), None without the picture."""
    path = '%s_side_%d.png' % (base, age)
    if not os.path.exists(path):
        return None
    im = np.asarray(Image.open(path).convert('RGBA'))
    return [(im[..., on] > SIDE_ON) & (np.delete(im[..., :3], on, axis=2) < SIDE_OFF).all(axis=2) & (im[..., 3] == 255)
            for on in SIDE_CHANNELS]


def only(port: Image.Image, m: np.ndarray) -> Image.Image:
    """The port's frame with only the pixels `m` drawn."""
    a = np.asarray(port).copy()
    a[..., 3] = np.where(m, a[..., 3], 0)
    return Image.fromarray(a, 'RGBA')


def measure(game: np.ndarray, port: Image.Image, nored: Image.Image | None, hits: list[tuple[float, float]],
            excl: np.ndarray, change: np.ndarray | None = None,
            at: tuple[tuple[float, float], tuple[float, float]] | None = None,
            panel: dict[str, Any] | None = None) -> dict[str, Any]:
    """The fit of the port's drawn pixels on the game's picture, the colours of those pixels and (`red`, with the `nored`
    picture) of those the strong hit's light reddens in the port by RED_LIT or more, without the game's overlays (`overlays`);
    `lit_share`: the median share of that added red the game's pixel shows; `change`: the effects' (draw_records.picture), whose
    mask replaces the flash's discs; `at`: the frame's placement (scale, offset) instead of the fit (`placed` 'given'); `panel`:
    the attract's profile panel (`panel_mask`, an overlay too)."""
    if at is None:
        s, o, best = fit(game, port, excl)
    else:
        s, o = at
        best = score(game, port, s, o, excl, 1)
    size = (game.shape[1], game.shape[0])
    rgb, m = place(port, size, s, o)
    over = overlays(game, [(o[0] + s[0] * (x - FRAME[0] / 2), o[1] + s[1] * (y - FRAME[1] / 2)) for x, y in hits],
                    None if change is None else fx_mask(change, size, s, o)) | panel_mask(panel, size, s, o)
    r: dict[str, Any] = dict(scale=[round(x, 4) for x in s], offset=[round(x, 2) for x in o], fit=round(best, 2),
             placed='fit' if at is None else 'given',
             **stats(game, rgb, m & ~over), covered=int((m & over).sum()))
    if nored is not None:
        dark, _ = place(nored, (game.shape[1], game.shape[0]), s, o)
        lit = m & (rgb[..., 0] - dark[..., 0] >= RED_LIT)
        red = lit & ~over
        if red.sum():
            r['red'] = stats(game, rgb, red)
            g, q = game[red], rgb[red]
            r['red']['covered'] = int((lit & over).sum())
            r['red']['median_diff'] = [round(float(x), 1) for x in np.median(q - g, 0)]
            r['red']['r_share'] = [round(float(np.median(x[:, 0] / np.maximum(x.sum(1), 1))), 3) for x in (g, q)]
            # how much of the red the light adds in the port the game shows: (game - nored) / (port - nored) on R
            d = dark[red]
            r['red']['lit_share'] = round(float(np.median((g[:, 0] - d[:, 0]) / (q[:, 0] - d[:, 0]))), 3)
    return r


def effects(data: dict[str, Any], packs: dict[str, draw_records.Pack], depth_path: str) -> tuple[np.ndarray, np.ndarray]:
    """draw_records.picture's added colours and change map of the state's effects in the picture's frame (`back`: the game's
    own packets of that frame), tested against the fighters' depth of that age's arrays (render_state.gd's depth picture;
    without it every effect counts as drawn).  Where the next frame wrote over a packet's vertices (`lost`), what it drew is
    unknown: the newest frame's records count too, the same effects a step on (s0310_900: a trail over half of P2)."""
    depth = draw_records.load_depth(depth_path) if os.path.exists(depth_path) else None
    add, change, counts = draw_records.picture(data, packs, depth, back=True)
    if counts['lost']:
        newest = draw_records.picture(data, packs, depth)
        add, change = np.maximum(add, newest[0]), np.maximum(change, newest[1])
    return add, change


def without_flames(data: dict[str, Any]) -> dict[str, Any]:
    """The extract without the sprite packets of Inferno's flames, which render_state.gd draws: the effects it leaves out."""
    draws = data['draws']
    return dict(data, draws=dict(draws, picture=[p for p in draws['picture'] if not flame_capture.is_flame(p)]))


def scene_only(scene: Image.Image, port: Image.Image) -> Image.Image:
    """The scene picture (render_state.gd `<state>_scene_<age>.png`: the stage under the fighters) with only the stage's pixels
    drawn: those where the port picture has no trace of a fighter, its shadow darkening them included."""
    return only(scene.convert('RGBA'), np.asarray(port)[..., 3] == 0)


def glowed(scene: Image.Image, slot: int, a4dir: str, mask: str | None = None, fx: np.ndarray | None = None) -> Image.Image:
    """The scene picture under the soft glow of its stage a4/`slot` (glow_capture.run: the packet's passes; the picture itself
    where the stage has none, or the haze), the frame's alpha from the port's glow mask `mask` where the glow tests it.  `fx`:
    what the game's effects add to the frame (`effects`): the glow blurs them too, so it is run on the scene with them and what
    it changes is put on the scene without."""
    try:
        rec = glow_capture.filter_record(a4dir, slot)
    except ValueError:
        return scene
    if rec['type'] != glow_capture.GLOW:
        return scene
    base = np.asarray(scene.convert('RGB')).astype(np.int64)
    rgb = base if fx is None else np.clip(base + np.rint(fx).astype(np.int64), 0, 255)
    alpha = glow_capture.mask_alpha(mask, rgb.shape[:2])
    out = glow_capture.run(np.concatenate([rgb, alpha[..., None]], axis=-1), rec['cfg'], glow_capture.hsv_tint(*rec['params'][:3]))
    return Image.fromarray(np.clip(base + out['scene'][..., :3].astype(np.int64) - rgb, 0, 255).astype(np.uint8))


def with_glow(picture: Image.Image, scene: Image.Image, lit: Image.Image) -> Image.Image:
    """A picture of the fighters (their alpha kept) with what the stage's soft glow adds to the frame: `lit` less `scene`,
    the whole frame with and without it (`glowed`)."""
    px = np.asarray(picture).astype(np.int64)
    px[..., :3] += np.asarray(lit.convert('RGB')).astype(np.int64) - np.asarray(scene.convert('RGB')).astype(np.int64)
    return Image.fromarray(np.clip(px, 0, 255).astype(np.uint8), 'RGBA')


def composite(picture: Image.Image, scene: Image.Image) -> np.ndarray:
    """(h, w, 3) int: a picture of the fighters laid over the scene picture by its alpha."""
    px = np.asarray(picture).astype(np.float64)
    a = px[..., 3:] / 255
    return np.rint(px[..., :3] * a + np.asarray(scene.convert('RGB')) * (1 - a)).astype(np.int64)


def haze_change(picture: Image.Image, scene: Image.Image, haze: dict[str, Any], fx: np.ndarray | None = None) -> np.ndarray:
    """(h, w, 3) int: what the distortion haze (`haze_packet`) adds to the frame of the fighters' picture over the scene, the
    game's effects `fx` in it (glow_capture.haze: the packet's own arithmetic)."""
    rgb = composite(picture, scene)
    if fx is not None:
        rgb = np.clip(rgb + np.rint(fx).astype(np.int64), 0, 255)
    mesh = dict(st=np.frombuffer(base64.b64decode(haze['st']), '<f4').reshape(haze['shape']).astype(np.float64),
                x=np.array(haze['x']), y=np.array(haze['y']))
    full = np.full(rgb.shape[:2] + (1,), glow_capture.FULL_ALPHA, dtype=np.int64)
    out = glow_capture.haze(np.concatenate([rgb, full], axis=-1), mesh, haze['fix'], haze['mode'], tuple(haze['tint']))
    return out[..., :3] - rgb


def changed(picture: Image.Image, d: np.ndarray) -> Image.Image:
    """The picture with `d` added to its colours, its alpha kept."""
    px = np.asarray(picture.convert('RGBA')).astype(np.int64)
    px[..., :3] += d
    return Image.fromarray(np.clip(px, 0, 255).astype(np.uint8), 'RGBA')


def measure_scene(game: np.ndarray, scene: Image.Image, port: Image.Image, excl: np.ndarray, change: np.ndarray | None = None,
                  hits: list[tuple[float, float]] | None = None, panel: dict[str, Any] | None = None) -> dict[str, Any]:
    """`measure` of the stage alone (`scene_only`), fitted on its own pixels: the lit stage against the game's picture."""
    return measure(game, scene_only(scene, port), None, hits or [], excl, change, panel=panel)


def compare(json_path: str, side_by_side: str | None = None, a4dir: str | None = None) -> list[dict[str, Any]]:
    """Per age of the matrix arrays (render_state.gd): `measure` of both fighters, and with the side pictures (`sides`) of each
    fighter on its own (its pixels fitted alone: the frame's placement differs a little per fighter, see FIT_START; a fighter
    with fewer than FIT_PIXELS pixels outside the overlays on both fighters' placement, nudged by up to NUDGE_MAX).
    `a4dir` (the extracted a4 files): the effects drawn with the stage's textures (draw_records.load_stage_pack), else those
    untextured, and the soft glow of the state's stage over the fighters and the stage (`glowed`); the distortion haze of the
    extract's `haze` packet runs over both too (`haze_change`).  With Inferno in the state both take what his flames add
    (render_state.gd's `<state>_flames_<age>.png` less the scene).  Regression: the flames before a fighter counted as his error."""
    base = os.path.splitext(json_path)[0]
    game = np.asarray(Image.open(base + '.png').convert('RGB'), dtype=np.float32)
    with open(json_path) as f:
        data = json.load(f)
    hits = [p for p in (frame_point(data, s['pos']) for s in data.get('strong', [])) if p is not None]
    panel = data.get('panel')
    burning = bool((data.get('flames') or {}).get('picture'))
    if burning:                                  # Inferno's flames: drawn by the port, no effect it leaves out
        data = without_flames(data)
    packs = draw_records.load_packs() if 'draws' in data else {}
    if a4dir and 'draws' in data:
        packs['stage'] = draw_records.load_stage_pack(a4dir, data['draws'].get('stage_file'))
    out = []
    for a in range(AGES):
        path = '%s_port_%d.png' % (base, a)
        if not os.path.exists(path):
            continue
        fx, change = effects(data, packs, '%s_depth_%d.png' % (base, a)) if 'draws' in data else (None, None)
        excl = overlays(game, [(FIT_START[1][0] + FIT_START[0][0] * (x - FRAME[0] / 2),
                                FIT_START[1][1] + FIT_START[0][1] * (y - FRAME[1] / 2)) for x, y in hits],
                        None if change is None else fx_mask(change, (game.shape[1], game.shape[0]), *FIT_START)) \
            | panel_mask(panel, (game.shape[1], game.shape[0]), *FIT_START)
        port = Image.open(path).convert('RGBA')
        nored_path = '%s_nored_%d.png' % (base, a)
        nored = Image.open(nored_path).convert('RGBA') if os.path.exists(nored_path) else None
        scene_path = '%s_scene_%d.png' % (base, a)
        scene = lit = None
        if os.path.exists(scene_path):
            scene = lit = Image.open(scene_path)
            flames_path = '%s_flames_%d.png' % (base, a)
            if burning and os.path.exists(flames_path):
                d = np.asarray(Image.open(flames_path).convert('RGB')).astype(np.int64) - np.asarray(scene.convert('RGB'))
                port, scene, nored = changed(port, d), changed(scene, d), nored and changed(nored, d)
                lit = scene
            mask = '%s_glowmask_%d.png' % (base, a)
            if a4dir and data.get('stage_nodes'):       # the stage's soft glow lies over the fighters too
                lit = glowed(scene, data['stage_nodes']['slot'], a4dir, mask if os.path.exists(mask) else None, fx)
                port = with_glow(port, scene, lit)
                nored = nored and with_glow(nored, scene, lit)
            if data.get('haze'):                        # so does the distortion haze, which bends them (no stage has both)
                d = haze_change(port, scene, data['haze'], fx)
                nored = nored and changed(nored, haze_change(nored, scene, data['haze'], fx))
                port, lit = changed(port, d), changed(scene, d)
        r: dict[str, Any] = dict(age=a, **measure(game, port, nored, hits, excl, change, panel=panel))
        masks = sides(base, a)
        if masks is not None:
            r['sides'] = [measure(game, only(port, m), nored, hits, excl, change, panel=panel) for m in masks]
            # a fighter with too few pixels to place the frame on its own takes the placement of both fighters' pixels,
            # nudged by its own (`nudge`)
            given = tuple(r['scale']), tuple(r['offset'])
            r['sides'] = [x if x['fit'] < 1e9 else
                          measure(game, only(port, m), nored, hits, excl, change,
                                  (given[0], nudge(game, only(port, m), *given, excl)), panel)
                          for x, m in zip(r['sides'], masks)]
        if a == DRAWN_AGE and lit is not None:
            r['scene'] = measure_scene(game, lit, port, excl, change, hits, panel)
        out.append(r)
    if side_by_side and any(r['age'] == DRAWN_AGE for r in out):
        a = [r['age'] for r in out].index(DRAWN_AGE)
        port = Image.open('%s_port_%d.png' % (base, out[a]['age'])).convert('RGBA')
        rgb, m = place(port, (game.shape[1], game.shape[0]), tuple(out[a]['scale']), tuple(out[a]['offset']))
        sbs = Image.new('RGB', (game.shape[1] * 2, game.shape[0]))
        sbs.paste(Image.fromarray(game.astype(np.uint8)), (0, 0))
        mixed = np.where(m[..., None], rgb, game * 0.25)
        sbs.paste(Image.fromarray(mixed.astype(np.uint8)), (game.shape[1], 0))
        sbs.save(side_by_side)
    return out


def main(argv: list[str]) -> int:
    logging.basicConfig(level=logging.INFO, format='%(message)s')
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('capture')
    c.add_argument('--states', type=int, default=4)
    c.add_argument('--delays', default='2,6,10', help='frames after the light appears, in turn')
    c.add_argument('--slot', type=int, default=1)
    c.add_argument('--out-dir', required=True)
    c.add_argument('--timeout', type=float, default=900.0)
    c.add_argument('--build', default='B03', choices=sorted(DATA_SHIFT))
    c.add_argument('--force', type=int, help='STAGE: put every attract bout on this stage id')
    c.add_argument('--layout', type=int, default=0)
    c.add_argument('--fighters', help='ID,ID: both sides\' fighter ids in every attract bout (B03)')
    e = sub.add_parser('extract')
    e.add_argument('state')
    e.add_argument('out')
    e.add_argument('--build', default='B03', choices=sorted(DATA_SHIFT))
    e.add_argument('--a4-dir', help='the extracted a4 files: the stage\'s node matrices and weights (stage_nodes)')
    e.add_argument('--a5-dir', help='the extracted a5 files: the fighters\' and weapons\' animated floats (models)')
    m = sub.add_parser('compare')
    m.add_argument('json')
    m.add_argument('--side-by-side')
    m.add_argument('--a4-dir', help='the extracted a4 files: draw the effects with the stage\'s textures')
    a = ap.parse_args(argv)
    if a.cmd == 'compare':
        for r in compare(a.json, a.side_by_side, a.a4_dir):
            print(json.dumps(r))
        return 0
    if a.cmd == 'capture':
        got = capture(Pine(), a.build, a.states, [int(x) for x in a.delays.split(',')], a.slot, a.out_dir, a.timeout,
                      a.force, a.layout, [int(x, 0) for x in a.fighters.split(',')] if a.fighters else None)
        log.info('%d states', len(got))
        return 0 if got else 1
    data = extract(a.state, a.build, a.a4_dir, a.a5_dir)
    with open(a.out, 'w') as f:
        json.dump(data, f)
    with open(os.path.splitext(a.out)[0] + '.png', 'wb') as f:
        f.write(members(a.state)['Screenshot.png'])
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
