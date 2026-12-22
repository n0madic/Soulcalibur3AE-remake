#!/usr/bin/env python3
"""The stage glow (docs/formats/stage-geometry.md 3.1 "Screen filters", type 1, packet FUN_00171aa8; A10 addresses): the
packet's model and its check against the game's pictures.

The packet (built once by FUN_00172000 at the filter's init, queued every frame by FUN_00174900) works in context 2:
  1. clears the 320 x 224 buffer FBP 0x162 to (0, 0, 0, 0xff) and copies the 640 x 448 scene buffer FBP 0 into it, each pixel the
     bilinear sample between its 2 x 2 texels (TCC 1, DECAL), through the alpha test GEQUAL cfg[1] (a failing pixel keeps the clear);
  2. halves it into FBP 0x185 (160 x 112 in a 192-wide buffer), RGB only (TEST_2 0x33001: never, AFAIL RGB_ONLY);
  3. cfg[3] times: a copy into FBP 0x191 shifted by +1/2 texel (FUN_00171420 offsets +8), and back shifted by -1/2 (-8);
  4. doubles FBP 0x185 back into FBP 0x162 (FUN_00171368, RGB only);
  5. draws FBP 0x162 doubled over the scene buffer (MODULATE by the vertex colour `min(128 hsv, 255)`, ALPHA cfg[2]: 0x44 ->
     (Cs - Cd) FIX + Cd, 0x48 -> Cs FIX + Cd, 0x42 -> Cd - Cs FIX, FIX = cfg[0]), RGB only.
Every pass is a set of 64-pixel sprites whose texture coordinates are the destination pixel's centre scaled into the source
(region clamp to the source), so a pass is one bilinear sample per pixel.  A save state cannot show the buffers themselves
(it is taken while the next frame draws: the scene buffer is half drawn and texture uploads reuse the glow's pages), so the
check runs on the displayed buffer (FBP 0x8c, PSMCT16) of two states of the same frame from one start, with and without the
glow.

    python3 -I tools/glow_capture.py pair --force STAGE_ID [--layout N] --stage SLOT --out work/captures/glow/pair_0014
        [--frames 600] [--ticks 30] [--slot 1] [--timeout 900]
        (forces the next attract bout's stage (tools/stage_capture.py force_stage), saves a start state `frames` fighter ticks
        in, loads it twice and saves `ticks` ticks later: <out>_glow.p2s as it runs, <out>_flat.p2s with pass 5's FIX
        patched to 0 in the packet, again until both states hold the same fighter counter; prints the counters and the
        packet's FIX in both; each --aref K one more, <out>_arefK.p2s, with the copy's alpha test at AREF K: its TEST_2
        (ATST GEQUAL, AREF = the record's) patched, `find_copy_test` (K 0 passes everything); --from-base <an earlier
        <out>_base.p2s> repeats that pair's frame instead of a new start)
    python3 -I tools/glow_capture.py pair --title --stage 778 --out work/captures/glow/pair_0778 [--frames 120] ...
        (the same on the title, stage 50 = a4/0778 (docs/03 2.4 "The logos and the title"): waits for the title scene and
        counts vsyncs, the title having no fighter ticks; also <out>_prev.p2s, the vsync before <out>_glow.p2s)
    python3 -I tools/glow_capture.py compare <glow.p2s> <flat.p2s> --stage SLOT [--a4-dir work/dvd/ex/a4] [--png PREFIX]
        [--exclude x0,y0,x1,y1 ...] [--mask <glowmask png>] [--title]
        (the model `run` on the flat picture against the glow picture: the added colour's 8 x 8 block means, away from the
        boxes of the 2D layers drawn after the glow)

The haze (type 2, the distortion grid of 0310 / 0324 / 0331 / 0400) takes the same pair (`pair --force` with its stage: the
mix's FIX patched to 0 in FUN_00173418's packet) and `compare` then runs `haze` on the flat picture through each of the haze
state's three draw packets (FUN_00173750 rebuilds one every frame: the vertices' texture coordinates of that frame), pixel by
pixel (`compare_haze`).

    python3 -I tools/glow_capture.py grid --force STAGE_ID [--layout N] --stage SLOT --out work/captures/glow/grid_NNNN.json
        [--frames 240] [--timeout 900]
        (the haze task's grid (FUN_00173750's floats), its packet index and the libc rand state frame by frame on a forced
        attract bout; `check-grid FILE` steps the grid on the EE's FPU from frame to frame with the draws of the game's one
        rand state: `remake/tests/test_stage_filter.gd` with SC3_HAZE_GRID, `tools/test_glow_capture.py`)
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

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import a4_parse  # noqa: E402
from gsmem import GSMem  # noqa: E402
from legend_capture import FRAMES as VSYNC, SCENE as SCENE_WORD  # noqa: E402  (the vsync count, the game flow's scene)

log = logging.getLogger('glow_capture')

PICTURE_TOP = 248                       # the 16-bit picture's brightest value (5 bits a channel)
GS_LOCAL = 425                          # GS.bin: the local memory starts at this byte (docs/05 3 "Shadows", the saved mask)
GS_BYTES = 4 * 1024 * 1024
PAGE_BLOCKS = 32                        # a frame page (FBP unit, 2048 words) holds 32 blocks (TBP unit, 64 words)
SCENE = (0x000, 10, 640, 448)           # (FBP, FBW / 64, width, height): the scene buffer
HALF = (0x162, 5, 320, 224)             # the copy, later the doubled blur
QUARTER = (0x185, 3, 160, 112)          # the halved copy, blurred
SHIFTED = (0x191, 3, 160, 112)          # the blur passes' first halves
CLEAR = (0, 0, 0, 0xff)                 # RGBAQ of the clear: black, alpha 0xff
FULL_ALPHA = 0x80                       # the GS's full alpha: an AREF above it passes only pixels drawn with more
FRAC = 16                               # GS bilinear weights in 1/16 texel
GLOW, HAZE = 1, 2                       # the screen filters' types (node record kind 6)
MODE_MIX, MODE_ADD, MODE_SUB = 0x44, 0x48, 0x42


def gs_local(path: str) -> GSMem:
    """The GS local memory of a PCSX2x6 save state."""
    with zipfile.ZipFile(path) as z:
        b = z.read('GS.bin')
    g = GSMem()
    g.w = np.frombuffer(b[GS_LOCAL:GS_LOCAL + GS_BYTES], dtype='<u4').copy()
    return g


def buffer(g: GSMem, buf: tuple) -> np.ndarray:
    """(h, w, 4) int RGBA of a PSMCT32 buffer (FBP, FBW / 64, w, h)."""
    fbp, fbw, w, h = buf
    px = g.read32(fbp * PAGE_BLOCKS, fbw, w, h)
    return px.view(np.uint8).reshape(h, w, 4).astype(np.int64)


def sample(src: np.ndarray, u16: np.ndarray, v16: np.ndarray, size: tuple) -> np.ndarray:
    """The GS's bilinear sample of `src` (h, w, c) at the texture coordinates u16 / v16 (1/16 texel, the texel's corner at 0):
    the taps at (u - 8) / 16 and the next, each clamped to the region 0 .. size - 1 (REGION_CLAMP), weighted in 1/16 and the
    rows mixed first, each mix truncated (a + ((b - a) f >> 4)).  u16 / v16: a column's and a row's coordinates (1-D, a
    sprite's), or one pair per destination pixel (2-D, the same shape: the haze's triangles)."""
    if u16.ndim == 1:
        u16, v16 = np.broadcast_arrays(u16[None, :], v16[:, None])
    w, h = size
    u, v = u16 - FRAC // 2, v16 - FRAC // 2
    x0, y0 = u >> 4, v >> 4
    fu, fv = (u & 15)[..., None], (v & 15)[..., None]
    xa, xb = np.clip(x0, 0, w - 1), np.clip(x0 + 1, 0, w - 1)
    ya, yb = np.clip(y0, 0, h - 1), np.clip(y0 + 1, 0, h - 1)
    r0, r1 = src[ya, xa], src[ya, xb]
    top = r0 + ((r1 - r0) * fu >> 4)
    s0, s1 = src[yb, xa], src[yb, xb]
    bot = s0 + ((s1 - s0) * fu >> 4)
    return top + ((bot - top) * fv >> 4)


def coords(n: int, shift: int, up: bool, offset: int = 0) -> np.ndarray:
    """FUN_001712b0 (`up` False: (x16 + 8) << shift) / FUN_00171368 (`up`: (x16 + 8) >> shift) / FUN_00171420 (shift 0: x16 + 8 +
    offset): the texture coordinate (1/16 texel) at each destination pixel x = 0 .. n - 1, x16 = 16 x."""
    x16 = np.arange(n, dtype=np.int64) * FRAC
    if up:
        return (x16 + 8) >> shift
    return ((x16 + 8) << shift) + offset


def copy(scene: np.ndarray, aref: int) -> np.ndarray:
    """Pass 1: the scene halved into 320 x 224 through the alpha test (alpha >= aref), the failing pixels the clear's."""
    s = sample(scene, coords(320, 1, False), coords(224, 1, False), (640, 448))
    out = np.empty_like(s)
    out[...] = CLEAR
    ok = s[..., 3] >= aref
    out[ok] = s[ok]
    return out


def halve(half: np.ndarray) -> np.ndarray:
    """Pass 2: 320 x 224 -> 160 x 112 (RGB; the alpha column is the source's, unused)."""
    return sample(half, coords(160, 1, False), coords(112, 1, False), (320, 224))


def blur_first(q: np.ndarray) -> np.ndarray:
    return sample(q, coords(160, 0, False, 8), coords(112, 0, False, 8), (160, 112))


def blur_second(s: np.ndarray) -> np.ndarray:
    return sample(s, coords(160, 0, False, -8), coords(112, 0, False, -8), (160, 112))


def double(q: np.ndarray) -> np.ndarray:
    """Pass 4: 160 x 112 -> 320 x 224."""
    return sample(q, coords(320, 1, True), coords(224, 1, True), (160, 112))


def glow_source(half: np.ndarray, tint: tuple) -> np.ndarray:
    """Pass 5's source colour Cs on the 640 x 448 frame: the doubled buffer sampled at twice its size, MODULATE by the vertex
    colour (Ct x Cv >> 7, at most 255)."""
    t = sample(half, coords(640, 1, True), coords(448, 1, True), (320, 224))[..., :3]
    return np.minimum(t * np.array(tint[:3], dtype=np.int64) >> 7, 255)


def blend(cs: np.ndarray, cd: np.ndarray, mode: int, fix: int) -> np.ndarray:
    """Pass 5's ALPHA_2 ((A - B) x C >> 7) + D with C = FIX, clamped to 0 .. 255 (COLCLAMP)."""
    if mode == MODE_MIX:
        out = ((cs - cd) * fix >> 7) + cd
    elif mode == MODE_ADD:
        out = (cs * fix >> 7) + cd
    elif mode == MODE_SUB:
        out = ((0 - cs) * fix >> 7) + cd
    else:
        out = cs
    return np.clip(out, 0, 255)


def run(scene: np.ndarray, cfg: list, tint: tuple) -> dict[str, Any]:
    """The whole packet on a 640 x 448 RGBA scene: every buffer and the scene after the glow (RGB; the alpha kept)."""
    fix, aref, mode, passes = cfg[:4]
    h = copy(scene, aref)
    q = halve(h)
    s = None
    for _ in range(passes):
        s = blur_first(q)
        q = blur_second(s)
    d = double(q)
    out = scene.copy()
    out[..., :3] = blend(glow_source(d, tint), scene[..., :3], mode, fix)
    return dict(copy=h, quarter=q, shifted=s, half=d, scene=out)


def hsv_tint(h: float, s: float, v: float) -> tuple:
    """FUN_0011b098 (hue in sixths of a turn, saturation toward white, value; alpha 1) and FUN_0011aa20 with the factor 128
    (VMULi, VFTOI0: each channel min(trunc(c x 128), 255), the alpha 128): pass 5's vertex colour (RGBAQ bytes)."""
    i = int(h)
    if i > 5:
        h = h % 6.0
        i = int(h)
    f = h - i
    c = [(1, f, 0), (1 - f, 1, 0), (0, 1, f), (0, 1 - f, 1), (f, 0, 1), (1, 0, 1 - f)][i]
    sat = min(max(s, 0.0), 1.0)
    rgb = [(x * sat + (1 - sat)) * max(v, 0.0) for x in c]
    return tuple(min(int(x * 128.0), 255) for x in rgb) + (128,)


def pattern(w: int = 640, h: int = 448, alpha: int = 0x80) -> np.ndarray:
    """The synthetic frame of remake/tests/render_glow.gd (GS values per pixel), with the port's scene alpha."""
    y, x = np.mgrid[0:h, 0:w].astype(np.int64)
    out = np.empty((h, w, 4), dtype=np.int64)
    out[..., 0] = (x * 7 + y * 13) & 255
    out[..., 1] = ((x * 3) ^ (y * 5)) & 255
    out[..., 2] = ((x + y) * 9) & 255
    out[..., 3] = alpha
    return out


def filter_record(a4dir: str, slot: int) -> dict[str, Any]:
    """The stage's glow (type 1) or haze (type 2) record."""
    with open(os.path.join(a4dir, '%04d.bin' % slot), 'rb') as fh:
        b = fh.read()
    m = a4_parse.split(b)[a4_parse.CHUNK_MODEL]
    for f in a4_parse.screen_filters(m, a4_parse.parse_header(m)):
        if f['type'] in (GLOW, HAZE):
            return f
    raise ValueError('a4/%04d has no glow or haze record' % slot)


def mix_params(rec: dict[str, Any]) -> tuple[int, int, tuple]:
    """(FIX, ALPHA mode, vertex colour) of the record's last draw over the scene: the glow's pass 5 (cfg = (FIX, AREF, mode,
    passes), the colour from params[0 .. 2]) or the haze's mix (FUN_001749b0 -> FUN_00173418: cfg = (FIX, mode, columns,
    rows), the colour from params[5 .. 7])."""
    cfg, prm = rec['cfg'], rec['params']
    if rec['type'] == HAZE:
        return cfg[0], cfg[1], hsv_tint(*prm[5:8])
    return cfg[0], cfg[2], hsv_tint(*prm[:3])


ALPHA_CODE = {MODE_MIX: 100, MODE_ADD: 0x68, MODE_SUB: 0x62}   # pass 5's ALPHA_2 low word per mode (10 otherwise)
REG_ALPHA_2, REG_RGBAQ = 0x43, 0x01
REG_TEST_2 = 0x48
TEST_AREF = 0xff << 4                   # TEST's AREF field
COPY_TEST_REACH = 0x800                 # find_copy_test: how far before pass 5's ALPHA_2 the copy's TEST_2 lies (0764: 0x610)
ATTEMPTS = 8                            # pair: runs until the flat state's counter is the glow state's (the save lands a frame late)
LOAD_SETTLE = 2                         # pair: fighter ticks after a load before the packet is patched
DISPLAY = (0x8c, 10, 640, 448)          # the displayed buffer (PSMCT16, DTHE 1): the frame's end copies the scene into it
GS_DIMX = 52                            # GS.bin: the DIMX register (PCSX2x6's GSState freeze: the version word, PRIM, PRMODECONT,
                                        # TEXCLUT, SCANMSK, TEXA, FOGCOL, then DIMX, 8 bytes each)
DIMX_WORDS = (0x4656302074640212, 0x6474120256462030)   # the copy's two matrices, frame by frame in turn (the second the first
                                        # moved by 2 rows and 2 columns) [C states: each picture is its own state's DIMX]
PICTURE_BIAS = 6                        # the copy's rounding: the picture's 5 bits are (X + DIMX + 6) >> 3 [C picture, 0778's pair]
SCENE_TITLE = 6                         # docs/03 2.4: the title, stage 50 = a4/0778
ATTRACT_2D = [[144, 0, 624, 70], [230, 370, 420, 425], [450, 395, 640, 448]]  # the attract's banner, INSERT COIN and CREDIT


def packet_key(fix: int, mode: int, tint: tuple) -> bytes:
    """The mix's ALPHA_2 and RGBAQ writes (A+D qwords: (code | FIX << 32, 0x43, tint, 1)) in the packet built once at the
    filter's init: the glow's pass 5 (FUN_00172000) or the haze's mix (FUN_00173418)."""
    rgba = tint[0] | tint[1] << 8 | tint[2] << 16 | tint[3] << 24
    return struct.pack('<4Q', ALPHA_CODE.get(mode, 10) | fix << 32, REG_ALPHA_2, rgba, REG_RGBAQ)


def find_packets(ee: bytes, fix: int, mode: int, tint: tuple) -> list[int]:
    """The EE addresses of the mix's ALPHA_2 qword in the state's memory (the built packet and any queued copy)."""
    key, out, at = packet_key(fix, mode, tint), [], 0
    while (at := ee.find(key, at)) >= 0:
        if at % 16 == 0:
            out.append(at)
        at += 16
    return out


def find_copy_test(ee: bytes, packet: int, aref: int) -> int | None:
    """The EE address of the copy pass's TEST_2 write (A+D: value, 0x48) in the packet whose pass 5 ALPHA_2 lies at `packet`:
    the first TEST_2 within COPY_TEST_REACH before it whose AREF is the record's (0764: 0x3028b, ATE 1, ATST GEQUAL, AREF 40,
    AFAIL KEEP, 0x610 before; the halving's 0x33001 has AREF 0)."""
    for at in range(max(packet - COPY_TEST_REACH, 0) & ~0xf, packet, 16):
        v, r = struct.unpack_from('<QQ', ee, at)
        if r == REG_TEST_2 and v & 1 and (v & TEST_AREF) >> 4 == aref:
            return at
    return None


# the haze (type 2): FUN_00173750 builds its draw packet every frame into one of three buffers (FUN_00174b08)
WARP_KEY = struct.pack('<12I', 0x68028000, 2, 7, 0, 0x60, 0, 0x15, 0, 0xa0162, 0, 0x4d, 0)
WARP_KEY_AT = 0x30          # the key's offset in the packet: TEX0_2 (FBP 0 as a 1024 x 512 PSMCT32 texture, TCC 0, MODULATE),
                            # TEX1_2 0x60 (bilinear), FRAME_2 FBP 0x162 (640 wide; RGB only: TEST_2 0x33001)
WARP_STRIPS = 0xa0          # the first strip's GIF tag
WARP_TEX = (1024, 512)      # TW / TH: S and T are in the texture's units
XYOFFSET = (0x6c00, 0x7200)  # XYOFFSET_2 (1/16 pixel): the screen's corner
HAZE_TASK_PACKETS = 0x58    # the haze task's three packet buffers (FUN_001749b0), its current one at +0x50, the index at +0x80
HAZE_TASK_CURRENT = 0x50
HAZE_VTABLE = 0x4b2160      # B03: the haze task's vtable (task +0x4c; FUN_00174ba0's task, update FUN_00174b08)
HAZE_TASK_GRID = 0x54       # the grid FUN_00173750 steps: rows + 1 rows of `cols` (u, v) floats, the last the random source row
HAZE_TASK_PARAMS = 0x68     # p0 .. p4 (floats), then cols / rows (shorts at +0x14 / +0x16)
HAZE_TASK_INDEX = 0x80      # the packet buffer FUN_00174b08 built last (0 .. 2)
LIBC_SEED = 0x4b0590        # B03: newlib's 64-bit rand state, the one every caller of FUN_0036f300 draws from (A10 0x4b0b90)
LIBC_MUL = 0x5851f42d4c957f2d
LIBC_FLOAT = 2.0 ** -15     # FUN_00154d30: (rand & 0x7fff) x 3.0517578e-05
SPARK_SCALE = 2147483520.0  # FUN_00173750: a node sparks when rand < p3 x 0x4effffff (the float below 2^31)
GRID_WALK = 200000          # check_grid: the most libc draws between two captured frames
GRID_SETTLE = 12            # grid_capture: reads of a frame until two in a row agree with the counter unchanged


def warp_meshes(ee: bytes, cols: int, rows: int) -> list[dict[str, Any]]:
    """FUN_00173750's draw packets in a state's EE memory: for each its address, the strips' texture coordinates `st`
    [row, strip, left / right, S / T] (strip i is a triangle strip (i, 0), (i + 1, 0), (i, 1), (i + 1, 1), ...: a GIF tag with
    ST XYZ3 ST XYZ3, then one of rows - 1 loops of ST XYZ2 ST XYZ2), `x` the strips' left edges and the last right one, `y` the
    rows' (pixels)."""
    out, at, strip = [], 0, 64 + 32 * (rows - 1)
    while (at := ee.find(WARP_KEY, at)) >= 0:
        base, at = at - WARP_KEY_AT, at + 16
        if base % 16:
            continue
        st = np.zeros((rows, cols - 1, 2, 2))
        xy = np.zeros((rows, cols - 1, 2, 2), dtype=np.int64)
        for i in range(cols - 1):
            p = base + WARP_STRIPS + i * strip
            if struct.unpack_from('<Q', ee, p + 48)[0] & 0x7fff != rows - 1:
                break                                    # another grid's packet
            for j in range(rows):
                q = p + 16 if j == 0 else p + 64 + 32 * (j - 1)
                for side in (0, 1):
                    st[j, i, side] = struct.unpack_from('<2f', ee, q + 16 * side)
                    xy[j, i, side] = struct.unpack_from('<2H', ee, q + 8 + 16 * side)
        else:
            px = (xy - np.array(XYOFFSET)) >> 4
            x = np.append(px[0, :, 0, 0], px[0, -1, 1, 0])
            if not (np.array_equal(px[0, 1:, 0, 0], px[0, :-1, 1, 0]) and (px[..., 0] == px[:1, ..., 0]).all()):
                continue
            out.append(dict(addr=base, st=st, x=x, y=px[:, 0, 0, 1]))
    return out


def haze_current(ee: bytes, addrs: list[int]) -> int | None:
    """The haze task's current packet (+0x50: the one FUN_00174b08 built last), found by its three buffers (+0x58, in the
    order FUN_001749b0 allocated them)."""
    at = ee.find(struct.pack('<3I', *sorted(addrs))) if len(addrs) == 3 else -1
    if at < 0:
        return None
    return struct.unpack_from('<I', ee, at - HAZE_TASK_PACKETS + HAZE_TASK_CURRENT)[0]


def chop(x: float) -> float:
    """x (exact in a double: a product or sum of two floats) rounded toward zero to a float32: the EE FPU's mul.s / add.s."""
    f = np.float32(x)
    if f != 0 and abs(float(f)) > abs(x):
        f = np.nextafter(f, np.float32(0))
    return float(f)


def fpu_add(a: float, b: float) -> float:
    """a + b on the EE's FPU as PCSX2 runs it (remake/engine/stage_anim.gd `fpu_add`): the operand with the smaller exponent
    keeps its mantissa bits from (difference - 1) up, only its sign from a difference of 25, then the sum rounds toward zero."""
    x, y = struct.unpack('<2I', struct.pack('<2f', a, b))
    d = (x >> 23 & 0xff) - (y >> 23 & 0xff)
    if d >= 25:
        y &= 0x80000000
    elif d > 1:
        y &= 0xffffffff << (d - 1) & 0xffffffff
    elif d <= -25:
        x &= 0x80000000
    elif d < -1:
        x &= 0xffffffff << (-d - 1) & 0xffffffff
    a2, b2 = struct.unpack('<2f', struct.pack('<2I', x, y))
    return chop(a2 + b2)


def libc_next(s: int) -> int:
    """newlib's rand state after one draw (the draw is `s >> 32 & 0x7fffffff` of the new state)."""
    return (s * LIBC_MUL + 1) & 0xffffffffffffffff


def libc_draws(seed: int, n: int) -> list[int]:
    """The next `n` rand values from the state `seed`."""
    out = []
    for _ in range(n):
        seed = libc_next(seed)
        out.append(seed >> 32 & 0x7fffffff)
    return out


def haze_step(grid: list[float], p: list[float], cols: int, rows: int, draws) -> list[float]:
    """FUN_00173750's grid update on the EE's FPU (mul.s, add.s): every node top to bottom takes `v p0 + (node below) p1`, a
    node sparks (+ below x p4) when p3 > 0 and its rand is below p3 x 0x4effffff, then the source row (the last) takes
    `((r - 0.5) p2) x 0.625` / `x 0.875` of FUN_00154d30's floats; `draws` yields libc rand values."""
    g = list(grid)
    spark = chop(p[3] * SPARK_SCALE)
    for r in range(rows):
        for i in range(cols):
            a, b = (r * cols + i) * 2, ((r + 1) * cols + i) * 2
            for c in (0, 1):
                g[a + c] = fpu_add(chop(g[a + c] * p[0]), chop(g[b + c] * p[1]))
            if p[3] > 0 and float(next(draws)) < spark:
                for c in (0, 1):
                    g[a + c] = fpu_add(g[a + c], chop(g[b + c] * p[4]))
    src = rows * cols * 2
    for i in range(cols):
        for c, k in ((0, 0.625), (1, 0.875)):
            f = (next(draws) & 0x7fff) * LIBC_FLOAT
            g[src + i * 2 + c] = chop(chop(fpu_add(f, -0.5) * p[2]) * k)
    return g


def _source_row(draws: list[int], p: list[float], cols: int) -> list[float]:
    """FUN_00173750's source row from `cols` x 2 rand values (haze_step's last loop)."""
    out = []
    for i in range(cols * 2):
        f = (draws[i] & 0x7fff) * LIBC_FLOAT
        out.append(chop(chop(fpu_add(f, -0.5) * p[2]) * (0.625 if i % 2 == 0 else 0.875)))
    return out


def check_grid(cap: dict[str, Any]) -> dict[str, Any]:
    """The haze grid capture (`grid_capture`) read by read: between two reads the libc rand state walks from one captured
    state to the next (`draws`: every caller's draws in between) and the task's packet index tells how many times
    FUN_00173750 ran (`updates`, 0 .. 2: the reads follow P1's fighter counter, which a read can catch before the frame's
    tasks).  The last update's source row is found in that run of draws (`before`: the draws before it), an earlier one's by
    the row it feeds; FUN_00173750 on the EE's FPU (`haze_step`) from the earlier read's grid with the draws from there gives
    the later read's grid bit for bit (`equal`; with no update the grid stays and no draw is the haze's)."""
    cols, rows, p = cap['cols'], cap['rows'], cap['params']
    per = cols * 2 + (rows * cols if p[3] > 0 else 0)
    src, last = rows * cols * 2, (rows - 1) * cols * 2
    frames = [dict(f, g=list(np.frombuffer(base64.b64decode(f['grid']), '<f4').astype(np.float64))) for f in cap['frames']]
    out = []
    for f0, f1 in zip(frames, frames[1:]):
        if f0.get('torn') or f1.get('torn'):
            continue
        n = (f1['index'] - f0['index']) % 3
        s, seq, s1 = int(f0['seed'], 16), [], int(f1['seed'], 16)
        while s != s1 and len(seq) < GRID_WALK:
            s = libc_next(s)
            seq.append(s >> 32 & 0x7fffffff)
        row: dict[str, Any] = dict(counter=f1['counter'], updates=n, draws=len(seq) if s == s1 else None, before=None,
                                   equal=False)
        if s != s1:
            out.append(row)
            continue
        if n == 0:
            row['equal'] = bool(np.array_equal(np.array(f0['g'], np.float32), np.array(f1['g'], np.float32)))
            out.append(row)
            continue
        want = np.array(f1['g'][src:], np.float32)
        at = [o for o in range(len(seq) - per, -1, -1)
              if np.array_equal(np.array(_source_row(seq[o + per - cols * 2:o + per], p, cols), np.float32), want)]
        if at and p[3] <= 0:
            o2 = at[0]
            starts: list[int] | None = [o2]
            if n == 2:                         # the first update's source row: the one that gives the second's last row
                g1 = [fpu_add(chop(f0['g'][last + j] * p[0]), chop(f0['g'][src + j] * p[1])) for j in range(cols * 2)]
                wl = np.array(f1['g'][last:src], np.float32)
                starts = None
                for o1 in range(o2 - per, -1, -1):
                    s1r = _source_row(seq[o1:o1 + per], p, cols)
                    if np.array_equal(np.array([fpu_add(chop(g1[j] * p[0]), chop(s1r[j] * p[1]))
                                                for j in range(cols * 2)], np.float32), wl):
                        starts = [o1, o2]
                        break
            if starts is not None:
                g = f0['g']
                for o in starts:
                    g = haze_step(g, p, cols, rows, iter(seq[o:o + per]))
                row.update(before=starts, equal=bool(np.array_equal(np.array(g, np.float32), np.array(f1['g'], np.float32))))
        out.append(row)
    stepped = [r for r in out if r['updates']]
    return dict(pairs=len(out), updates=sum(r['updates'] for r in out), stepped=len(stepped),
                equal=sum(r['equal'] for r in stepped), idle_equal=sum(r['equal'] for r in out if not r['updates']),
                idle=len(out) - len(stepped), rows=out)


def grid_capture(force: int, layout: int, slot: int, out: str, frames: int, timeout: float) -> dict[str, Any]:
    """Force the next attract bout onto stage id `force` (a haze stage: 17 = a4/0310, ...) and read every frame (P1's fighter
    counter) the haze task's grid (+0x54), its packet index and the libc rand state (`seed`: 16 hex digits, JSON's numbers
    being doubles in Godot), each frame until two reads in a row agree with the counter unchanged (`torn`: never within
    GRID_SETTLE reads); JSON for `check_grid`."""
    from smoke_capture import MANAGER_PTR, TASKS, TASK_SIZE, T_FLAGS, FREE, pool_base
    from stage_capture import force_stage
    from swing_capture import Batch, read
    rec = filter_record('work/dvd/ex/a4', slot)
    at = clock()
    pine = connect()
    try:
        picked = force_stage(pine, 'B03', force, timeout, layout)
        log.info('forced stage %d layout %d over %s', force, layout, picked)
        task, t0 = None, time.time()
        while task is None and time.time() - t0 < timeout:
            base = pool_base(struct.unpack('<I', read(pine, MANAGER_PTR, 4))[0])
            pool = read(pine, base, TASKS * TASK_SIZE)
            for i in range(TASKS):
                o = i * TASK_SIZE
                if struct.unpack_from('<H', pool, o + T_FLAGS)[0] != FREE and \
                        struct.unpack_from('<I', pool, o + 0x4c)[0] == HAZE_VTABLE:
                    task = base + o
            time.sleep(0.2)
        if task is None:
            raise RuntimeError('no haze task')
        head = read(pine, task + HAZE_TASK_GRID, HAZE_TASK_PARAMS + 0x18 - HAZE_TASK_GRID)
        grid_at = struct.unpack_from('<I', head, 0)[0]
        p = list(struct.unpack_from('<5f', head, HAZE_TASK_PARAMS - HAZE_TASK_GRID))
        cols, rows = struct.unpack_from('<2h', head, HAZE_TASK_PARAMS - HAZE_TASK_GRID + 0x14)
        if [cols, rows] != list(rec['cfg'][2:4]):
            raise RuntimeError('the task\'s grid is %d x %d, the record\'s %s' % (cols, rows, rec['cfg'][2:4]))
        size = (rows + 1) * cols * 8
        res: dict[str, Any] = dict(force=force, layout=layout, slot=slot, picked=picked, task=hex(task), grid_at=hex(grid_at),
                                   cols=cols, rows=rows, params=[float(np.float32(x)) for x in p], frames=[])
        last, t0 = counter(pine, at), time.time()
        while len(res['frames']) < frames and time.time() - t0 < timeout:
            if counter(pine, at) == last:
                time.sleep(0.001)
                continue
            prev, torn, r = None, True, {}
            for _ in range(GRID_SETTLE):
                b = Batch()
                b.add('c', at, 4)
                b.add('g', grid_at, size)
                b.add('s', LIBC_SEED, 8)
                b.add('i', task + HAZE_TASK_INDEX, 4)
                r = b.run(pine)
                key = (r['c'], r['g'], r['s'], r['i'])
                if key == prev:
                    torn = False
                    break
                prev = key
                time.sleep(0.001)
            c = struct.unpack('<I', r['c'])[0]
            res['frames'].append(dict(counter=c, seed='%016x' % struct.unpack('<Q', r['s'])[0], index=struct.unpack('<I', r['i'])[0],
                                      grid=base64.b64encode(r['g']).decode(), torn=torn))
            last = c
        with open(out, 'w') as fh:
            json.dump(res, fh)
        return dict({k: v for k, v in res.items() if k != 'frames'}, frames=len(res['frames']),
                    torn=sum(f['torn'] for f in res['frames']))
    finally:
        pine.close()


def warp_st(mesh: dict[str, Any], size: tuple = (640, 448), split: bool = True) -> np.ndarray:
    """(h, w, 2): each pixel's S and T in the strips' triangles ((i, j), (i + 1, j), (i, j + 1)) and ((i + 1, j), (i, j + 1),
    (i + 1, j + 1)), linear in each (Q 1) at the pixel's integer position (the packet's +1/2048 and +1/1024 put an unshifted
    pixel on its texel's centre); `split` False: bilinear in each cell instead (the port's former model)."""
    w, h = size
    xl, yt, st = mesh['x'], mesh['y'], mesh['st']
    xs, ys = np.arange(w), np.arange(h)
    ci = np.clip(np.searchsorted(xl, xs, side='right') - 1, 0, len(xl) - 2)
    cj = np.clip(np.searchsorted(yt, ys, side='right') - 1, 0, len(yt) - 2)
    fx = ((xs - xl[ci]) / (xl[ci + 1] - xl[ci]))[None, :, None]
    fy = ((ys - yt[cj]) / (yt[cj + 1] - yt[cj]))[:, None, None]
    i, j = ci[None, :], cj[:, None]
    a00, a10, a01, a11 = st[j, i, 0], st[j, i, 1], st[j + 1, i, 0], st[j + 1, i, 1]
    if split:
        val = np.where(fx + fy <= 1, a00 + fx * (a10 - a00) + fy * (a01 - a00),
                       a11 + (1 - fx) * (a01 - a11) + (1 - fy) * (a10 - a11))
    else:
        val = (a00 * (1 - fx) + a10 * fx) * (1 - fy) + (a01 * (1 - fx) + a11 * fx) * fy
    return val


def warp_coords(mesh: dict[str, Any], size: tuple = (640, 448), split: bool = True) -> tuple[np.ndarray, np.ndarray]:
    """`warp_st` as the GS's texture coordinates (1/16 texel)."""
    val, (tw, th) = warp_st(mesh, size, split), WARP_TEX
    return np.floor(val[..., 0] * tw * FRAC).astype(np.int64), np.floor(val[..., 1] * th * FRAC).astype(np.int64)


def sample_float(src: np.ndarray, u: np.ndarray, v: np.ndarray, size: tuple) -> np.ndarray:
    """A float bilinear sample of `src` at the texel coordinates u / v (2-D, the texel's corner at 0), clamped to the region:
    the port's (Godot's linear filter), against `sample`'s 1/16 weights and truncation."""
    w, h = size
    x0, y0 = np.floor(u - 0.5).astype(np.int64), np.floor(v - 0.5).astype(np.int64)
    fu, fv = (u - 0.5 - x0)[..., None], (v - 0.5 - y0)[..., None]
    xa, xb = np.clip(x0, 0, w - 1), np.clip(x0 + 1, 0, w - 1)
    ya, yb = np.clip(y0, 0, h - 1), np.clip(y0 + 1, 0, h - 1)
    s = src.astype(np.float64)
    return (s[ya, xa] * (1 - fu) + s[ya, xb] * fu) * (1 - fv) + (s[yb, xa] * (1 - fu) + s[yb, xb] * fu) * fv


def haze(scene: np.ndarray, mesh: dict[str, Any], fix: int, mode: int, tint: tuple, split: bool = True,
         gs: bool = True) -> np.ndarray:
    """The haze on a 640 x 448 scene: FUN_00173750's warp into FBP 0x162 (the bilinear sample through `warp_coords`, region
    0 .. 639 x 0 .. 447, MODULATE by 0x80: the texel itself) and FUN_00173418's mix back (FUN_00171208's sprites at the texel
    centres with TEX1 0: a copy, MODULATE by `tint`, ALPHA `mode` / `fix`).  `gs` False: the port's arithmetic instead
    (`sample_float`, the mix unrounded; mode 0x44, the only one of the four stages)."""
    size = (scene.shape[1], scene.shape[0])
    out = scene.copy()
    if gs:
        u16, v16 = warp_coords(mesh, size, split)
        cs = np.minimum(sample(scene, u16, v16, (640, 448))[..., :3] * np.array(tint[:3], dtype=np.int64) >> 7, 255)
        out[..., :3] = blend(cs, scene[..., :3], mode, fix)
        return out
    st, (tw, th) = warp_st(mesh, size, split), WARP_TEX
    cs = np.minimum(sample_float(scene[..., :3], st[..., 0] * tw, st[..., 1] * th, (640, 448)) * np.array(tint[:3]) / 128, 255)
    return np.clip(scene[..., :3] + (cs - scene[..., :3]) * fix / 128, 0, 255)


def picture(path: str) -> np.ndarray:
    """(448, 640, 3) int: the displayed buffer's colours (5 bits each, as 8-bit values v << 3)."""
    fbp, fbw, w, h = DISPLAY
    v = gs_local(path).read16(fbp * PAGE_BLOCKS, fbw, w, h).astype(np.int64)
    return np.stack([(v & 31) << 3, (v >> 5 & 31) << 3, (v >> 10 & 31) << 3], axis=-1)


def dimx_matrix(word: int) -> np.ndarray:
    """(4, 4): the GS's DIMX entries (row r in bits 16 r .., column c in the nibble 4 c of it, 3-bit signed)."""
    n = np.array([[(word >> (16 * r + 4 * c)) & 7 for c in range(4)] for r in range(4)], dtype=np.int64)
    return np.where(n & 4, n - 8, n)


DIMX = dimx_matrix(DIMX_WORDS[0])


def dimx_word(path: str) -> int:
    """A save state's DIMX register (`GS.bin`, `GS_DIMX`)."""
    with zipfile.ZipFile(path) as z:
        b = z.read('GS.bin')
    return int.from_bytes(b[GS_DIMX:GS_DIMX + 8], 'little')


def state_dimx(path: str) -> np.ndarray:
    """(4, 4): the DIMX a save state's displayed picture was copied with: the GS's register at the save (the frame's end copy
    sets it and the next frame's scene writes no DIMX; the title's states: their own matrix maps 76 .. 82 % of the scene buffer
    onto the picture, the other one 45 .. 48 %)."""
    return dimx_matrix(dimx_word(path))


def dither(shape: tuple, dimx: np.ndarray = DIMX) -> np.ndarray:
    """(h, w, 1): DIMX's entry of each pixel of the displayed buffer (row y & 3, column x & 3)."""
    h, w = shape[:2]
    return dimx[np.arange(h)[:, None] & 3, np.arange(w)[None, :] & 3][..., None]


def to_picture(scene: np.ndarray, dimx: np.ndarray = DIMX) -> np.ndarray:
    """The frame's end copy of the scene's 8-bit colours (h, w, 3) into the displayed 16-bit buffer, as `picture` reads it:
    `((X + DIMX + PICTURE_BIAS) >> 3) << 3`, at most 248 (5 bits, COLCLAMP); `dimx`: the copy's matrix (`state_dimx`)."""
    return np.clip((scene + dither(scene.shape, dimx) + PICTURE_BIAS) >> 3, 0, 31) << 3


def scene_estimate(pic: np.ndarray, dimx: np.ndarray = DIMX) -> np.ndarray:
    """The scene's 8-bit colours behind a displayed picture: the middle of the values `to_picture` maps to each pixel's
    (X in b - DIMX - PICTURE_BIAS .. b - DIMX - PICTURE_BIAS + 7), and 255 where the picture is 248 (the scene's clamped
    highlights: 86 % of the title's saturated pixels hold 255, their mean 252.95); `dimx`: the picture's copy's matrix."""
    lo = pic - dither(pic.shape, dimx) - PICTURE_BIAS
    return np.where(pic >= 248, 255, (np.clip(lo, 0, 255) + np.clip(lo + 7, 0, 255)) >> 1)


def clock(title: bool = False) -> int:
    """The EE address of the frame count a pair steps by: the vsync count on the title (it has no fighter ticks), else P1's
    fighter counter (a load stalls the main loop while the vsync count runs on)."""
    if title:
        return VSYNC
    from swing_capture import BUILDS as FIGHTERS, F_COUNTER
    return FIGHTERS['B03']['fighters'][0] + F_COUNTER


def exclude_boxes(specs: list[str], title: bool = False) -> list[list[int]]:
    """`compare`'s boxes from the CLI's `x0,y0,x1,y1` specs; without any, the attract's 2D layers drawn after the glow
    (`ATTRACT_2D`), none on the title (no attract banner; its texts write an alpha below the AREF in both states)."""
    return [[int(v) for v in e.split(',')] for e in specs] or ([] if title else ATTRACT_2D)


def state_counter(path: str, title: bool = False) -> int:
    from state_capture import ee_read, members
    ee = members(path)['eeMemory.bin']
    return struct.unpack('<I', ee_read(ee, clock(title), 4))[0]


def blocks(a: np.ndarray, n: int = 8) -> np.ndarray:
    h, w = a.shape[0] // n * n, a.shape[1] // n * n
    return a[:h, :w].reshape(h // n, n, w // n, n, -1).mean(axis=(1, 3))


def mask_alpha(path: str | None, shape: tuple) -> np.ndarray:
    """The scene's alpha the model copies through: a glowmask picture of remake/tests/render_state.gd (the GS alpha the port's
    scene grid holds: the last alpha write of each pixel, the full alpha 0x80 where none wrote); without one 0x80 everywhere."""
    if not path:
        return np.full(shape, FULL_ALPHA, dtype=np.int64)
    from PIL import Image
    return np.asarray(Image.open(path).convert('L')).astype(np.int64)


def state_alpha(path: str) -> np.ndarray:
    """The scene buffer's alpha of a save state (`SCENE`): the frame the state was drawing, complete when the save fell after
    its last draw (the title's states: the alpha the GS wrote, 0x80 under the full-alpha draws, the env shards' 224)."""
    return buffer(gs_local(path), SCENE)[..., 3]


def compare(glow: str, flat: str, slot: int, a4dir: str, png: str | None = None, exclude: list | None = None,
            mask: str | None = None, title: bool = False, alpha: str | None = None,
            spots: tuple = ()) -> dict[str, Any]:
    """The game's glow against the packet's model: `flat` (pass 5's FIX patched to 0, so the scene alone) run through `run`
    gives the picture `glow` shows (the same frame of the same start).  Both pictures are the displayed 16-bit buffer
    (`to_picture`), so the model runs on the scene behind the flat picture (`scene_estimate`) and the added colours are compared
    on 8 x 8 block means (game: glow - flat, model: run(scene) - scene, both sides capped at the picture's PICTURE_TOP), away from the boxes `exclude` ([x0, y0, x1, y1]: the 2D
    layers drawn after the glow).  `mask`: the port's glow mask (`mask_alpha`) for a glow with an AREF; `alpha`: instead
    the scene alpha the game wrote, the scene buffer of that state (`state_alpha`: a title pair's <out>_prev.p2s drew the frame
    the pictures show); `title`: a title pair (its counters are vsyncs, `clock`); `spots`: frame points (x, y) whose 8 x 8
    block's largest |game - model| channel goes into `spots`."""
    rec = filter_record(a4dir, slot)
    if rec['type'] == HAZE:
        return compare_haze(glow, flat, rec, slot, png, exclude)
    cfg, tint = rec['cfg'], hsv_tint(*rec['params'][:3])
    a, b = picture(glow), picture(flat)
    est = scene_estimate(b, state_dimx(flat))
    sa = state_alpha(alpha) if alpha else mask_alpha(mask, b.shape[:2])
    model = run(np.concatenate([est, sa[..., None]], axis=-1), cfg, tint)['scene'][..., :3]
    keep = keep_mask(b.shape[:2], exclude)
    dg = (a - b).astype(np.float64)
    dm = (np.minimum(model, PICTURE_TOP) - np.minimum(est, PICTURE_TOP)).astype(np.float64)   # the picture shows no more
    kb = blocks(keep[..., None].astype(np.float64))[..., 0] == 1.0
    bg, bm = blocks(dg)[kb], blocks(dm)[kb]
    err = np.abs(bg - bm).max(axis=-1)
    res: dict[str, Any] = dict(glow=os.path.basename(glow), flat=os.path.basename(flat), slot=slot, cfg=cfg, tint=tint,
                               counters=[state_counter(glow, title), state_counter(flat, title)], blocks=int(kb.sum()),
                               game_mean=[round(float(x), 2) for x in dg[keep].mean(axis=0)],
                               model_mean=[round(float(x), 2) for x in dm[keep].mean(axis=0)],
                               block_err_p50=round(float(np.percentile(err, 50)), 2),
                               block_err_p95=round(float(np.percentile(err, 95)), 2),
                               block_err_max=round(float(err.max()), 2),
                               corr=[round(float(np.corrcoef(bg[:, c], bm[:, c])[0, 1]), 4)
                                     if bg[:, c].std() > 0 and bm[:, c].std() > 0 else None for c in range(3)],
                               spots=[round(float(np.abs(blocks(dg) - blocks(dm))[y // 8, x // 8].max()), 2) for x, y in spots])
    if png:
        from PIL import Image
        for name, img in (('glow', a), ('flat', b), ('model', to_picture(model, state_dimx(glow))), ('game_added', np.clip(dg * 2, 0, 255)),
                          ('model_added', np.clip(dm * 2, 0, 255))):
            Image.fromarray(np.clip(img, 0, 255).astype(np.uint8)).save('%s_%s.png' % (png, name))
    return res


def keep_mask(shape: tuple, exclude: list | None) -> np.ndarray:
    keep = np.ones(shape, dtype=bool)
    for x0, y0, x1, y1 in exclude or []:
        keep[y0:y1, x0:x1] = False
    return keep


def pixel_fit(game: np.ndarray, flat: np.ndarray, model: np.ndarray, keep: np.ndarray) -> dict[str, Any]:
    """Pixel by pixel on `keep`: the game's change (game - flat) against the model's (model - flat): the change's mean size,
    the pictures' mean absolute difference, the share of pixels within one 5-bit step (8 levels), of equal pixels and the
    changes' correlation per channel."""
    dg, dm = (game - flat)[keep].astype(np.float64), (model - flat)[keep].astype(np.float64)
    e = np.abs(game - model)[keep].max(axis=-1)
    return dict(changed=round(float(np.abs(dg).mean()), 2), err=round(float(np.abs(dg - dm).mean()), 2),
                within_step=round(float((e <= 8).mean()), 4), exact=round(float((e == 0).mean()), 4),
                corr=[round(float(np.corrcoef(dg[:, c], dm[:, c])[0, 1]), 4)
                      if dg[:, c].std() > 0 and dm[:, c].std() > 0 else None for c in range(3)])


def compare_haze(hz: str, flat: str, rec: dict[str, Any], slot: int, png: str | None = None,
                 exclude: list | None = None) -> dict[str, Any]:
    """The game's haze against the packet's model: `flat` (the mix's FIX patched to 0: the scene alone) through `haze` on each
    of the haze state's three draw packets (`age`: 0 the task's current one, 1 the one before, ...) gives the picture `hz`
    shows, pixel by pixel (`pixel_fit`, away from `exclude`); the packet the picture's frame drew also through the bilinear
    cells (`bilinear`) and without the warp (`unwarped`: the mix of the scene with itself), and that packet on the scene behind
    the flat picture (`scene_estimate`) put through the picture's rule (`picture`: `to_picture`, the game's own steps and
    dither); `same_grid`: the flat state holds the same packets (one random sequence in both runs)."""
    from state_capture import members
    fix, mode, tint = mix_params(rec)
    cols, rows = rec['cfg'][2:4]
    a, b = picture(hz), picture(flat)
    ee, ef = members(hz)['eeMemory.bin'], members(flat)['eeMemory.bin']
    meshes = sorted(warp_meshes(ee, cols, rows), key=lambda m: m['addr'])
    cur = haze_current(ee, [m['addr'] for m in meshes])
    at = [m['addr'] for m in meshes].index(cur) if cur in [m['addr'] for m in meshes] else None
    scene = np.concatenate([b, np.full(b.shape[:2] + (1,), FULL_ALPHA, dtype=np.int64)], axis=-1)
    keep = keep_mask(b.shape[:2], exclude)
    flat_meshes = {m['addr']: m['st'] for m in warp_meshes(ef, cols, rows)}
    res: dict[str, Any] = dict(haze=os.path.basename(hz), flat=os.path.basename(flat), slot=slot, cfg=rec['cfg'], tint=tint,
                               counters=[state_counter(hz), state_counter(flat)], packets=[hex(m['addr']) for m in meshes],
                               current=hex(cur) if cur is not None else None,
                               same_grid=all(m['addr'] in flat_meshes and np.array_equal(m['st'], flat_meshes[m['addr']])
                                             for m in meshes),
                               unwarped=pixel_fit(a, b, blend(np.minimum(b * np.array(tint[:3]) >> 7, 255), b, mode, fix),
                                                  keep),
                               fits={})
    best = None
    for k, m in enumerate(meshes):
        age = (at - k) % len(meshes) if at is not None else k
        model = haze(scene, m, fix, mode, tint)[..., :3]
        res['fits'][age] = pixel_fit(a, b, model, keep)
        if age == 1:
            best = (m, model)
    if best is not None:
        res['bilinear'] = pixel_fit(a, b, haze(scene, best[0], fix, mode, tint, split=False)[..., :3], keep)
        est = np.concatenate([scene_estimate(b, state_dimx(flat)), scene[..., 3:]], axis=-1)
        res['picture'] = pixel_fit(a, b, to_picture(haze(est, best[0], fix, mode, tint)[..., :3], state_dimx(hz)), keep)
        if png:
            from PIL import Image
            for name, img in (('haze', a), ('flat', b), ('model', best[1]),
                              ('game_change', np.clip(128 + (a - b) * 2, 0, 255)),
                              ('model_change', np.clip(128 + (best[1] - b) * 2, 0, 255))):
                Image.fromarray(np.clip(img, 0, 255).astype(np.uint8)).save('%s_%s.png' % (png, name))
    return res


def connect(timeout: float = 120.0):
    from pine_dump import Pine
    from swing_capture import read
    t0 = time.time()
    while time.time() - t0 < timeout:             # the emulator's VM boots: PINE fails its first reads
        pine = None
        try:
            pine = Pine(None)
            read(pine, VSYNC, 4)
            return pine
        except Exception:                          # noqa: BLE001
            if pine:
                pine.close()
            time.sleep(1.0)
    raise RuntimeError('no PINE')


def counter(pine, addr: int) -> int:
    from swing_capture import read
    return struct.unpack('<I', read(pine, addr, 4))[0]


def wait_counter(pine, addr: int, done, timeout: float) -> int:
    t0 = time.time()
    while time.time() - t0 < timeout:
        c = counter(pine, addr)
        if done(c):
            return c
        time.sleep(0.004)
    raise TimeoutError('the frame count at 0x%x never got there' % addr)


def wait_scene(pine, scene: int, timeout: float) -> int:
    """Wait until the scene word (legend_capture.SCENE) turns to `scene` from another; -> the scene before it."""
    from swing_capture import read
    t0, last = time.time(), None
    while time.time() - t0 < timeout:
        s = struct.unpack('<i', read(pine, SCENE_WORD, 4))[0]
        if s == scene and last is not None and last != scene:
            return last
        last = s
        time.sleep(0.02)
    raise TimeoutError('no scene 0x%x' % scene)


def save(pine, slot: int, out: str) -> str:
    from state_capture import slot_path, wait_saved
    src = slot_path(slot)
    since = time.time() - 1.0
    pine.save_state(slot)
    if not wait_saved(src, since):
        raise RuntimeError('state not written')
    shutil.copyfile(src, out)
    return out


def pair(force: int | None, layout: int, slot: int, out: str, frames: int, ticks: int, slot_base: int,
         timeout: float, arefs: tuple[int, ...] = (), base_from: str | None = None) -> dict[str, Any]:
    """Force the next attract bout onto stage id `force` (tools/stage_capture.py force_stage), save a start state `frames`
    fighter ticks in, then load it twice and save `ticks` ticks later: once as it runs (<out>_glow.p2s), once with pass 5's FIX
    patched to 0 in the packet right after the load (<out>_flat.p2s: the scene without the glow; FUN_00172000 built the packet
    once, FUN_00174900 queues it every frame).  `force` None: the title's stage instead (no force: the next title scene,
    `frames` and `ticks` in vsyncs, `clock`), and a third run saves <out>_prev.p2s a vsync before the glow state: the stage
    nodes of the frame the glow state's picture shows (a save state's picture is the frame before its own; the title's camera
    stands still, so `light_packets.picture_nodes` cannot tell the two frames' packets apart), for render_state.gd's mask.
    `arefs`: also <out>_aref<k>.p2s for each k, the glow's frame with the copy's alpha test at AREF k (`find_copy_test`'s
    field patched; 0 passes every pixel: the glow of the whole scene, whatever alpha it holds), so the pixels a k cuts and
    the next one keeps hold alphas between them.  `base_from`: an earlier pair's <out>_base.p2s
    put in the emulator's slot `slot_base` (its file kept as <slot file>.bak) instead of a new start, so the runs repeat that
    pair's frame."""
    from pine_dump import LOAD_STATE
    from stage_capture import force_stage
    from state_capture import ee_read, members
    a4dir = 'work/dvd/ex/a4'
    mix = mix_params(filter_record(a4dir, slot))
    title = force is None
    at = clock(title)
    pine = connect()
    try:
        if base_from:
            from state_capture import slot_path
            slot_file = slot_path(slot_base)
            if os.path.exists(slot_file):
                shutil.copyfile(slot_file, slot_file + '.bak')
            shutil.copyfile(base_from, slot_file)
            base, picked = shutil.copyfile(base_from, out + '_base.p2s'), None
            # a first load puts the emulator past the base's count: each run's load then drops it (the boot's own count
            # may lie below the base's)
            pine.call(bytes([LOAD_STATE, slot_base]))
            wait_counter(pine, at, lambda x: x >= state_counter(base, title) + LOAD_SETTLE, timeout)
        else:
            if title:
                picked = wait_scene(pine, SCENE_TITLE, timeout)
                log.info('title scene after scene %d', picked)
            else:
                picked = force_stage(pine, 'B03', force, timeout, layout)
                log.info('forced stage %d layout %d over %s', force, layout, picked)
            c = counter(pine, at)
            wait_counter(pine, at, lambda x: x >= c + frames, timeout)
            base = save(pine, slot_base, out + '_base.p2s')
        ee = members(base)['eeMemory.bin']
        c0 = state_counter(base, title)
        packets = find_packets(ee, *mix)
        if not packets:
            raise RuntimeError('no filter packet in the start state')
        res: dict[str, Any] = dict(force=force, layout=layout, picked=picked, start=c0, packets=[hex(p) for p in packets])
        aref = filter_record(a4dir, slot)['cfg'][1]
        tests = [t for t in (find_copy_test(ee, p, aref) for p in packets) if t is not None] if arefs else []
        if arefs and not tests:
            raise RuntimeError('no copy TEST_2 with AREF %d before the filter packet' % aref)
        res['tests'] = [hex(t) for t in tests]
        # the title also saves the vsync before the glow state's (`prev`), in a run of its own: a save is written while the
        # emulator runs on
        runs = (('glow', False, 0), ('flat', True, 0)) + ((('prev', False, -1),) if title else ()) \
            + tuple(('aref%d' % k, False, 0) for k in arefs)
        for name, patch, off in runs:
            target = c0 + ticks if name == 'glow' else res['glow'] + off
            for attempt in range(ATTEMPTS):
                before = counter(pine, at)
                pine.call(bytes([LOAD_STATE, slot_base]))
                # the load restores EE RAM while PINE reads it: the counter drops before the packet's page is back
                low = wait_counter(pine, at, lambda x: x < before, 30.0)
                wait_counter(pine, at, lambda x: x >= low + LOAD_SETTLE, 30.0)
                if patch:
                    for p in packets:
                        pine.write32(p + 4, 0)
                if name.startswith('aref'):
                    for t in tests:
                        v = struct.unpack_from('<I', ee, t)[0]
                        pine.write32(t, v & ~TEST_AREF | int(name[4:]) << 4)
                wait_counter(pine, at, lambda x: x >= target, 30.0)
                path = save(pine, slot_base + 1, '%s_%s.p2s' % (out, name))
                res[name] = state_counter(path, title)
                res[name + '_attempts'] = attempt + 1
                if name == 'glow' or res[name] == res['glow'] + off:
                    break
                target += res['glow'] + off - res[name]    # the save lands a frame after the wait or not: aim the other way
        res['fix'] = {n: struct.unpack('<I', ee_read(members('%s_%s.p2s' % (out, n))['eeMemory.bin'], packets[0] + 4, 4))[0]
                      for n in ('glow', 'flat')}
        return res
    finally:
        pine.close()


def main() -> int:
    logging.basicConfig(level=logging.INFO, format='%(message)s')
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('pair')
    c.add_argument('--force', type=int, help='the attract bout\'s stage id (else --title)')
    c.add_argument('--title', action='store_true', help='the title\'s stage (a4/0778), counted in vsyncs')
    c.add_argument('--layout', type=int, default=0)
    c.add_argument('--stage', type=int, required=True)
    c.add_argument('--out', required=True)
    c.add_argument('--frames', type=int, default=600)
    c.add_argument('--ticks', type=int, default=30)
    c.add_argument('--slot', type=int, default=1)
    c.add_argument('--timeout', type=float, default=900.0)
    c.add_argument('--aref', type=int, action='append', default=[],
                   help='also <out>_aref<k>.p2s: the copy\'s alpha test patched to AREF k (repeatable; 0 passes all)')
    c.add_argument('--from-base', help='an earlier pair\'s <out>_base.p2s to start from (put in the emulator\'s slot)')
    g = sub.add_parser('grid')
    g.add_argument('--force', type=int, required=True, help='the attract bout\'s stage id (a haze stage: 17 = a4/0310)')
    g.add_argument('--layout', type=int, default=0)
    g.add_argument('--stage', type=int, required=True)
    g.add_argument('--out', required=True)
    g.add_argument('--frames', type=int, default=240)
    g.add_argument('--timeout', type=float, default=900.0)
    h = sub.add_parser('check-grid')
    h.add_argument('capture')
    k = sub.add_parser('compare')
    k.add_argument('glow')
    k.add_argument('flat')
    k.add_argument('--stage', type=int, required=True)
    k.add_argument('--a4-dir', default='work/dvd/ex/a4')
    k.add_argument('--png')
    k.add_argument('--exclude', action='append', default=[], help='x0,y0,x1,y1 (repeatable; default ATTRACT_2D, none with --title)')
    k.add_argument('--mask', help='the port\'s glowmask picture (remake/tests/render_state.gd) as the scene\'s alpha')
    k.add_argument('--title', action='store_true', help='a title pair (vsync counters)')
    k.add_argument('--alpha', help='a save state whose scene buffer\'s alpha is the scene\'s (a title pair\'s _prev.p2s)')
    a = ap.parse_args()
    if a.cmd == 'pair':
        if (a.force is None) != a.title:
            ap.error('pair takes --force or --title (with --from-base too: the clock and the runs follow it)')
        print(json.dumps(pair(a.force, a.layout, a.stage, a.out, a.frames, a.ticks, a.slot, a.timeout, tuple(a.aref), a.from_base)))
    elif a.cmd == 'grid':
        print(json.dumps(grid_capture(a.force, a.layout, a.stage, a.out, a.frames, a.timeout)))
    elif a.cmd == 'check-grid':
        with open(a.capture) as fh:
            r = check_grid(json.load(fh))
        print(json.dumps(dict({k: v for k, v in r.items() if k != 'rows'},
                              off=[x for x in r['rows'] if not x['equal']])))
    else:
        print(json.dumps(compare(a.glow, a.flat, a.stage, a.a4_dir, a.png, exclude_boxes(a.exclude, a.title), a.mask, a.title,
                                 a.alpha), indent=1))
    return 0


if __name__ == '__main__':
    sys.exit(main())
