#!/usr/bin/env python3
"""The draw records of the game's effect tasks in a save state's EE memory and a reference rasterizer of them, for
tools/state_capture.py (docs/formats/stage-geometry.md 3.3; B03 addresses).

Every live task of the effect task pool (tools/sprite_capture.py: the manager's 0x200 tasks of 0x190 bytes) whose flags +0xc
& 0x1f give draw type 3 or 5 (FUN_00112028 / FUN_00110d30, world sprites) or 9 (FUN_00113388, triangles) is kept with its draw header (task +0x50:
u64 ALPHA_1, u16 count +0x8, PRIM bits +0xb, records +0xc, +0x10 the UV table (type 5) or the local matrix (type 9), +0x14
the texture set or descriptor, +0x18 its sprite, +0x1c 0 when +0x14 is a texture set and +0x18 its sprite, else +0x14 a texture descriptor of +0x18 qwords (1: drawn in
context 1, PRIM without CTXT; 2: context 2, the descriptor often the header's copy +0x30 with a palette, FUN_00119240), +0x1d
the matrix mode (type 9: 0 the view-projection, 1 the local matrix and it, 2 the local matrix and the projection: vertices in
view space), +0x1e shown), its records and what they point at:
* type 9 vertices (0x40 bytes): (s, t, -, ADC) with ADC != 0 drawing no triangle at that vertex, the position, the colour as
  floats (1 = 128, the context's +0x384); PRIM type = (+0xb | 4) & 7: 4 a strip, 5 a fan about vertex 0; a vertex behind the
  near plane or outside the guard band (its ftoi4 GS x or y not in 0 .. 4095) sets ADC on itself and the next two (a fan about one
  outside the band goes on about its 16 low bits' point; one behind the near plane gets no point of its own); the
  header's +0x20 / +0x24 are added to every vertex's s / t [C code].
* type 5 sprites (0x50 bytes): position + offset (+0x10), the colour (+0x4a & 6: 0 u8 RGBA with 255 = 1 (byte_colour), 2 a pointer, else
  floats), half sizes +0x30 / +0x34 x scales +0x40 / +0x44 in pixels per unit at depth w x the context's +0x380 / w, turned by
  +0x3c (turns, counter-clockwise on the screen), UV entry +0x48 of the table (4 corners of (u, v, q, -): top left, top right,
  bottom left, bottom right), shown +0x4c, mirrored by +0x4d (bit 0 u, bit 1 v: FUN_00110d30 takes the UV corners 0123 / 1032 / 2301 / 3210 for 0 .. 3 [C code]); the
  draw writes the projected w to +0x1c [C code].
The texture: the EFFECT pool's set (DAT_0041aacc -> a2/0000, `fx_0000.glb`'s sprite id = +0x18), one of its descriptors
(0x40 bytes each, table +0xc of the set; matched without TEX0's CBP, the palette = the CBP step, 4 blocks for the 8-bit formats:
FUN_00119240 adds palette x 4 when PSM is odd), or the glare's descriptors (0x42ef80 + 0x40 k = `fx_0006.glb`'s sprite k + 1,
WeaponTrail / WeaponGlare), or a descriptor of the stage file's texture pack (the stage's context-1 textures: the floor
dust's smoke sprites and their triangles; `stage_file`, ['stage', its offset in the model blob, 0], the pack
`load_stage_pack` decodes from the a4 file); others are drawn untextured.

`picture` rasterizes the records into the game's frame (640 x 448) through the effects' camera (the extract's `fx_camera`: the
render context's other camera buffer, tools/state_capture.py CAMERA; the fighters stand on the current one): every visible
sprite's saved w equals that camera's in all twelve states [C], so the records are the newest frame's, a frame after the
picture [L].  With `back` it draws the picture's frame from the game's own packets instead (`picture_strips`): the effects
build their GS packets for one of two ordering tables a frame each; the newest frame's table is linked, the picture's
already reset for the next frame with its packets still in memory: FUN_00113388's chunks and FUN_00110d30's sprites as the
GS took them, ftoi4 x / y, Z, ST and colour bytes [C: the eighteen states; the newest table's packets equal the records],
but for a chunk's vertices written over since: a triangle with a vertex FUN_00113388 does not write for a drawn one
(`drawn_vertex`) is not drawn [C code + states_nt1].
The picture's camera is the current buffer's view-projection (`picture_camera`, `picture_view`): its view word can already
hold the next frame's view [C].  The rewinds rebuild the type-9 draws a frame back from the records and are checked against
those packets (tools/test_draw_records.py): the shock wave's pieces (`rewind_piece`: the task's radius, frames left and
speed, EffectObjects `piece_step` undone, a piece born this frame left out), the sprite system's ribbons (`rewind_ribbon`:
a particle under 16 frames old still holds the position its moved head overwrote in ring[h + 15], under 15 with a jitter
(`lost_oldest`), a head the array's hold stopped its ring but for ring[0]; the strip rebuilt by
`ribbon_points` / `ribbon_sides` in the VU0's truncated single precision) and the weapon trails (`rewind_trail`: the
master's head a slot up, its point count and alpha before the step, the band `trail_band` or Tira's ribbon `trail_ribbon`
rebuilt from the sampler's rings; a frozen trail keeps its band); what the state leaves open is every frame before it
allows (`trail_candidates`: a trail at its full count while its time runs had one point less, as many or one more;
`ribbon_fit`: each particle's jittered head lay anywhere within the jitter's cube, the picture's strip tells where, and
the oldest point a particle lost; `held_fit`: the force a held head's ring[0] held), one of which is the picture's.  The GS's modulate (texel x colour, alpha texel x vertex alpha) and blend: ALPHA 0x48 adds Cs As, the others mix by As (their change counted as As x 255, the
destination unknown); with the fighters' depth (render_state.gd's depth pictures, `load_depth`) a pixel behind a fighter is
not drawn (the depth test, GS Z interpolated over the screen, the larger nearer; the effects write no depth).  The GS Z of a
vertex is the 24-bit field of its packed XYZF2 (`gs_z`); without +0x1f it is k z' / w, k a Z scale (triangles the header's
+0x28: 0.9, 1.0 or 1.02 in the twelve states; sprites their +0x38: 1.0, or 1.2 for the hit glow of effect 4, which sets them
in front of the fighters), with +0x1f set the projection's z' / w at w less a bias (the same words; sprites hold it in 0.08 ..
10000) [C: A10 FUN_00110d30 0x110e50 `vmulx.z vf3,vf3,vf5`, FUN_00113388 0x113724 `vmulz.z vf3,vf3,vf24` / 0x113828 ..
0x1138c8].
"""
import base64
import itertools
import json
import math
import os
import struct
import sys
from dataclasses import dataclass
from collections.abc import Sequence
from typing import Any

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from sprite_capture import (CHANNEL_BLOCK, CODE_SHIFT, COMMAND_EFFECTS, DATA_KINDS, DATA_SHIFT, MAX_PARTICLES, P_BORN,  # noqa: E402
                            P_CH, P_HALF, P_RING, P_VARIANT, PARTICLE, RING, TASK_SIZE, TASKS, addrs as sprite_addrs, effect_kind, effect_kinds,
                            kinds as sprite_kinds, live_effects, live_tasks, parse_array, particles as chain, pool_base)

FRAME = (640, 448)
XY_OFFSET = (2048 - FRAME[0] / 2, 2048 - FRAME[1] / 2)   # the GS's XYOFFSET
HEADER, HEADER_SIZE = 0x50, 0x70         # the draw header at task +0x50, with the palette copy of a descriptor at +0x30
H_ALPHA, H_COUNT, H_PRIM, H_RECORDS, H_TABLE, H_TEX, H_SPRITE, H_CLUT, H_MODE, H_SHOWN, H_COPY = (
    0x0, 0x8, 0xb, 0xc, 0x10, 0x14, 0x18, 0x1c, 0x1d, 0x1e, 0x30)
WORLD_SPRITES = (3, 5)                   # sc3_task_run's table 0x392628: FUN_00112028 / FUN_00110d30 world sprites ...
TYPES = (*WORLD_SPRITES, 9)              # ... and FUN_00113388's triangles.  Regression: without type 3 the hit's sparks
                                         # (FUN_00112028) were compared as the stage's and the fighters' pixels
FRAME_SETS = (0x39f290, 0x39f640, 0x39fa50)      # B03: the texture sets over the frame buffer (DAT_0039ba04, by the frame's size)
FRAME_COPY = ['frame', 0, 0]             # `texture` of a draw that takes the frame itself (commands 5010 / 5015's rings, which bend
                                         # the picture: state s0310_900): drawn here as white, for the pixels it moves
CLIPPED = 20                             # FUN_00113f40: FUN_00113388's triangles, those across the near plane cut (the motion commands'
                                         # domes and beams): `clipped` of `extract`, not drawn by `picture`
OTHER_SPRITES = (1, 2, 4, 6)             # the table's other sprites, not read here (the lens flare's 2 and sun's 6, the breath's 4)
TYPE_MASK = 0x1f
T_FLAGS, FREE = 0xc, 0xffff
VERTEX, SPRITE, UV_ENTRY, MATRIX = 0x40, 0x50, 0x40, 0x40
V_ADC, V_POS, V_COLOUR = 0xc, 0x10, 0x20
S_OFFSET, S_COLOUR, S_HALF, S_TURN, S_SCALE, S_UV, S_FLAGS, S_SHOWN, S_FLIP = 0x10, 0x20, 0x30, 0x3c, 0x40, 0x48, 0x4a, 0x4c, 0x4d
W_TOL = 1e-3                              # a saved w this much (relative) off its place belongs to another place (sprite_moved)
S_FLOAT_BITS, S_COLOUR_PTR = 6, 2
SET_TEXTURE = 0                          # +0x1c: +0x14 a texture set, +0x18 its sprite
FAN, STRIP = 5, 4
FX_SET = 0x41aacc                        # DAT_0041aacc [B03]: the EFFECT pool's texture set (a2/0000)
STAGE_FILE = 0x4196b8                    # B03 (A10 DAT_00419cb8): the stage file's model blob, header words absolute
MODEL_MAGIC, MODEL_HEAD = (0, b'\x09', 2, b'\x1c\x0b'), 0x50   # a4_parse.parse_header's magic; the 20 header words
W_PACK, W_FOOTER = 9, 13                 # its words: the texture pack, the footer (a4_parse.parse_header pack_start / footer)
STAMP = 32                               # bytes of the footer that name the file (tools/stage_capture.py MATCH)
SET_TABLE, DESC = 0xc, 0x40
TEX0_QWORD, CBP_SHIFT, CBP_BITS, PSM_SHIFT = 0x20, 37, 0x3fff, 20
CLUT8_STEP = 4                           # FUN_00119240: a palette of the 8-bit formats (odd PSM) is 4 blocks
MAX_SPRITES = 512
GLARE_DESC, GLARE_SPRITES = 0x42ef80, 2  # a2/0006's descriptors [B03] (WeaponGlare.PACK)
CTX_FOCAL = 0x380                        # the render context's sprite scale (pixels a unit at depth 1)
CTX_ASPECT = 0x388                       # its x / y factors of a sprite's corners (vf27.zw, FUN_0010fc48 / FUN_00110d30
                                         # 0x111104: 1.1 / 1.02667, so focal x them = the projection's 679.45 / 634.15)
COLOUR_ONE = 128.0                       # 1.0 of a colour or alpha (context +0x384)
# That word is 128 x the brightness word +0x410, which command 1029's ramp tasks (FUN_002136f0) write one after another, each for the
# tasks behind it: from +0x50 to +0x54 at +0x58, which each frame then moves by +0x5c, once the delay +0x60 has run out
RAMP_METHODS = 0x4b3200                  # a ramp task's +0x4c [B03]
RAMP_VTAB, RAMP_FROM, RAMP_TO, RAMP_AT, RAMP_STEP, RAMP_DELAY = 0x4c, 0x50, 0x54, 0x58, 0x5c, 0x60
COLOUR_MAX = 255.0 / COLOUR_ONE          # FUN_00110d30's cap of a float colour x 128 (vmini by 0x391f80 = 255 x 4)
ADD_ALPHA = 0x48                         # Cs As + Cd
# +0x1f set: the depth from w less a bias, else z' / w times a Z scale (both triangles' +0x28, sprites' +0x38)
H_BIASED, H_BIAS, S_BIAS = 0x1f, 0x28, 0x38
H_SORT, SORTED = 0xa, 1                  # FUN_00110d30's packet function 0x392490[+0xa & 3]: 1 = FUN_0010d868 (the depth sort)
SORT_KEY_MAX = 12.5                      # FUN_0010d868: a sorted sprite whose key (+0x38 / w) is above it is not drawn
H_UV = 0x20                              # FUN_00113388 adds header +0x20 / +0x24 to every vertex's s / t
DEPTH_FLOOR, DEPTH_CEILING = 0.08, 10000.0   # FUN_00110d30 holds a sprite's shifted depth in these (B03 0x4bcd60)
Z_MASK, FTOI4, INT_RANGE = 0xffffff, 16.0, 2.0 ** 31   # packed XYZF2: Z = bits 68 .. 91 of vftoi4's words (saturated)
DEPTH_RANGE = 32.0                       # render_state.gd's depth pictures: w at 0xffff
GUARD, KILL_NEXT = 4096, 2              # FUN_00113388: the ftoi4 x and y must fit 16 bits (0 .. 4095 in GS coordinates)
NEAR = 0.08                              # FUN_00110d30 draws a sprite whose w is above this; the triangles' near clip (FUN_00113388's
                                         # $f18 = 0x3da3d70a, B03 0x1134f0 .. 0x113538: a smaller w kills the vertex) [C code]
NEAR_FADE = 1.0                          # FUN_00110d30's unbiased loop: a float colour's alpha x w below this w (B03 0x110f60)
ASSETS = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'remake', 'assets')
PACKS = dict(fx=os.path.join(ASSETS, 'fx_0000.glb'), glare=os.path.join(ASSETS, 'fx_0006.glb'))   # `make import`
# the sprite system's particle channels (FighterSprites): alpha channel 6 of a particle's 8 (value, rate) pairs
CH_ALPHA = 6
CH_STRIDE, B_WRAP, B_BOUNCE = 16, 0x80, 0x84        # channel block: 8 x (bound 0, rate, bound 1, -), the wrap / bounce masks
F_HOLD = 0x400000                                    # array flags (FighterSprites.F_HOLD): the head may have stopped
# a shock wave piece's task (FUN_002ae2c8, remake/engine/effect_objects.gd `piece_step`, tests/test_effect_capture.gd): frames
# left, the local matrix the draw's +0x10 points at, the colour, radius, growth a frame, speed along the matrix's x, the life
W_LEFT, W_MATRIX, W_ALPHA, W_RADIUS, W_GROWTH, W_SPEED, W_TOTAL = 0x2c, 0x80, 0xcc, 0xd8, 0xdc, 0xe0, 0xe8
WAVE_PIECES = ('wave_up', 'wave_down')
FADE_VERTS = (0, 3, 4, 5, 6, 7)          # EffectObjects.FADE_VERTS: alpha x (1 - sin(left / total / 4 + 1/4 turn))
# the sprite system's ribbons (emitter FUN_00208c50, draw FUN_00208ef8: their own type-9 task, camera-frame vertices drawn
# through the projection, FighterSprites.ribbon_path / ribbon_strip / ribbon_vertices, docs formats/motion-commands.md 5):
# FUN_00215c00's weight tables, a pointer per k (k + 2 points of 4 weights from t = 0 to 1), A10 0x528c00
RIBBON_WEIGHTS, RIBBON_SEGS, NORM_MIN = 0x528c00, 15, 1e-7
F_STILL, F_JITTER, F_FOLLOW = 0x2000, 0x4000, 0x8000   # array flags (FighterSprites): no velocity, the old head's jitter,
                                                      # the head following a point
F_JITTER_FINE = 0x10000                               # under F_FOLLOW without F_JITTER: the finer jitter
# FUN_0020d8d8's jitter of the old head (FighterSprites._jitter): + rand x 0.32 - 0.16 per axis (0.08 / 0.04 the fine one),
# so the head the frame before lay within this much of the state's ring[old] on each axis
JITTER_HALF, JITTER_FINE_HALF = 0.16, 0.04
# FUN_002071e0 (FighterSprites FORCE_LO / FORCE_SPAN): the class force x (0.4 r + 0.6), a draw of the generator each frame, so
# the force a held head's step wrote into ring[0] the frame before was this much of this frame's at least / at most
HELD_RATIO = (0.6, 1.0 / 0.6)
# what a picture vertex allows of a rebuilt one, in _drawn_xyz's steps (x / y in ftoi4's 1 / XY_FRACTION, Z in units): ftoi4
# truncates x / y into [0, 1) step, the GS Z within 1; the cells' centre on x / y half a step up
CELL_LO, CELL_HI, CELL_CENTRE = (0.0, 0.0, -1.0), (1.0, 1.0, 1.0), (0.5, 0.5, 0.0)
TRANS_ULPS = 1 << 14   # how far (float32 steps) picture_view looks from the float64 translation for the view-projection's
                       # own (found within 1 of it in the five states)
CH_LIFE = 0                                           # channel 0: the life, from bound 0 by its rate a frame
# the weapon trails (WeaponTrail, docs formats/motion-commands.md 3 "1000"): the master (FUN_00216368, update FUN_00216e58)
# and its draw task (+0xd0; world vertices, pairs (centre B, rim A)), the slot's sampler (FUN_00218c50, update FUN_00218f00)
# with its rings of 16 tips and bases (+0x94, the newest at +0x92 going down) [A10 addresses]
TRAIL_MASTER, TRAIL_SAMPLER, T_UPDATE = 0x216e58, 0x218f00, 0x14
M_TIME, M_ALPHA, M_FADE, M_HEAD, M_FLAGS, M_DRAW, M_FIGHTER = 0x54, 0x60, 0x64, 0x70, 0x7c, 0xd0, 0x50   # +0x70: head, points,
                                                                                                    # n, slot (u16 each)
S_FIGHTER, S_TRAIL_SLOT, S_RING_HEAD, S_RINGS, S_BASES = 0x50, 0x90, 0x92, 0x94, 0x100
TRAIL_NATURAL, TRAIL_FROZEN, TRAIL_HOLD = 1, 8, 0x10                  # master flags (WeaponTrail NATURAL / FROZEN / HOLD)
TRAIL_K, TRAIL_MIN = 8, 3                 # FUN_00215cc0(.., 8, ..): 9 points a segment; under 3 points nothing is built
NATURAL_K = 6                             # FUN_002160f0(.., 6, ..): 7 points a segment (WeaponTrail.NATURAL_STEPS)
TRAIL_POINTS_MAX = 14                     # the most points a trail takes (case 1000's a3, WeaponTrail.POINTS_MAX)
M_RIBBON_DRAW, R_WIDTH = 0xd4, 0xd8      # a ribbon trail's (modes 2 / 3) own draw task (camera-frame pairs (B, A)), its half
                                         # width at that task's +0xd8 [C state: FUN_002178f8's 0.08 on Tira's 7 draws]
RIBBON_LEAD = 0.099999994                # FUN_00217548: the leading points below this arc length widen the ribbon
# FUN_00113388's GS packets (A10 = B03 0x113388): a draw's vertices in chunks of at most CHUNK, every next chunk repeating the
# last two; each chunk: the texture's registers (FUN_001131e8: a DMA ref to the set's descriptor, or the header's copy in a
# DMA cnt), DMA cnt 3 [GIF A+D x 2: ALPHA_2 = header +0x0 (0x2a when 0), a filler UV], DMA next -> its slot of the ordering
# table [GIF PACKED, NREG 3, REGS ST / RGBAQ / XYZF2 (0x412), PRIM header +0xb | 0x54 (0x254 in context 2)], per vertex
# (s / w, t / w, 1 / w), the colour x 128 as bytes, ftoi4 x / y, Z << 4 and ADC at bit 15 of the fourth word [C code, the
# eighteen states].  The packets are built for one of two ordering tables of OT_SLOTS slots, a frame each: the newest frame's
# is linked, the other one, the picture's, already reset for the next, its packets still in memory [C: the eighteen states]
CHUNK = 0x9c
OT_SLOTS = 8192
DMA_CNT, DMA_NEXT, DMA_REF, DMA_REFS = 1, 2, 3, 4
CNT2, CNT3, AD_TAG, PACKED_REGS = 0x10000002, 0x10000003, (2, 0x10000000, 0xe), 0x412
R_ALPHA_2, R_UV, R_TEX1_2, R_TEX0_2, R_CLAMP_2 = 0x43, 0x03, 0x15, 0x07, 0x09
PK_VERTEX, PK_ST, PK_RGBA, PK_XYZ = 0x30, 0x00, 0x10, 0x20
CTXT = 0x200                             # PRIM's context bit: the effect set's and the glare's descriptors set context 2
ADC_BIT, XY_FRACTION = 0x8000, 16.0
# FUN_00113388's PACKED vertex for a vertex it draws [C code: B03 0x1134f0 .. 0x113538, the loops 0x1136f8 .. 0x1137c8 and
# (+0x1f) 0x113800 .. 0x1138e8]: ST = (s, t, 1) x Q with its fourth word zeroed (vsubw.w), Q = 1 / w of a w not below NEAR;
# the colour vftoi0 within [vf25, vf26] = [0, 255] (B03 0x391f80); ftoi4 x / y inside the guard band (the PPACH test of their
# high halves: below 0x10000); the fourth word of XYZF2 0 or ADC (vf24.w = vftoi0(1 + 32767)).  It writes a vertex it kills
# otherwise (behind NEAR: s / t unscaled, the colour as floats, the XYZF2 of the vertex before), but no triangle the GS draws
# holds one (it kills the next two too)
DRAWN_Q_MIN, DRAWN_Q_MAX = 2.0 ** -126, 1 / NEAR * (1 + 1e-6)   # a normal float; 1 / NEAR within the VU's rounding
DRAWN_RGBA_MAX, DRAWN_XY_MAX = int(COLOUR_MAX * COLOUR_ONE), int(GUARD * XY_FRACTION) - 1    # 0xff, 0xffff
PROLOGUE_MAX = 40                        # qwords searched back from the cnt 3 for the texture's inline registers
R_ALPHA_1, R_TEX1_1, R_TEX0_1, R_CLAMP_1 = 0x42, 0x14, 0x06, 0x08   # context 1's: the stage's descriptors (TEST_1 too)
# FUN_00110d30's packet of a sprite: the texture's registers (a DMA ref to its descriptor, or a DMA cnt of them), DMA next
# -> its slot (QWC SPRITE_QWC) [GIF PACKED, NLOOP 1, NREG 12, REGS SPRITE_REGS: NOP, NOP, A+D ALPHA_2 (the record's), RGBAQ,
# then ST / XYZF2 of the four corners, a strip; PRIM 0x54, 0x254 in context 2] [C: the eighteen states, every shown record's
# packet in the newest frame's table]
DISC_TAG = (0x3126c00000000001, 0x41e)      # a disc's: PRIM 5 Gouraud, blended, context 2; A+D ALPHA_2, the centre's RGBAQ, XYZ2
DISC_RIM = 13                               # then a tag's loops of RGBAQ, XYZ2: the rim, its first vertex once more at the end
LINE_TAG = (0x5164c00000008001, 0x4141e)  # a line's GIF tag: PRIM 1 Gouraud, blended, context 2; A+D ALPHA_2, 2 x (RGBAQ, XYZ2)
SPRITE_REGS, SPRITE_NREG, SPRITE_QWC, SPRITE_CORNERS = (0x42421eff, 0x4242), 12, 13, 4
SP_ALPHA, SP_RGBA, SP_FIRST = 3, 4, 5    # qwords from the packet's tag: its A+D, RGBAQ, first corner's ST
# FUN_00112028's (draw type 3, axis-aligned): NREG 6, A+D ALPHA_2, RGBAQ, then ST / XYZF2 of the top left and the bottom right
# corner, a GS sprite (PRIM 6) [C: state s0428_300, the nine sparks drawn within 1/16 pixel and one Z step]
RECT_REGS, RECT_NREG, RECT_QWC = (0x42421e, 0), 6, 7
RC_ALPHA, RC_RGBA, RC_FIRST = 1, 2, 3
# FUN_001167e0's (draw type 22, the sprite mirrored into four quarters: command 1018's flash), records as type 5's: a tag of PRIM's
# registers, two NOPs, A+D ALPHA_2 and RGBAQ, then this tag's 12 vertices ST / XYZF2, two strips of 6 with the ADC bit on the second's
# first two.  A vertex' place in half sizes from the sprite's (before its turn) and the UV corner it takes: 0 at the corners, 2 / 1 in
# the middle of the left and right / the top and bottom edges, 3 at the centre [C code; C states: work/captures/states_flash]
MIRRORED = 22
MIRROR_TAG = (0x200000000000800c, 0x42)
MR_DMA, MR_ALPHA, MR_RGBA = -6, -2, -1      # qwords from that tag: the packet's DMA tag, its A+D, RGBAQ
MIRROR_PLACES = ((-1, 0), (-1, -1), (0, 0), (0, -1), (1, 0), (1, -1), (-1, 1), (-1, 0), (0, 1), (0, 0), (1, 1), (1, 0))
MIRROR_UV = (2, 0, 3, 1, 2, 0, 0, 2, 1, 3, 0, 2)


def u32(b: bytes, o: int) -> int:
    return struct.unpack_from('<I', b, o)[0]


def f32(b: bytes | bytearray, o: int) -> float:
    return struct.unpack_from('<f', b, o)[0]


def b64(b: bytes) -> str:
    return base64.b64encode(b).decode()


def texture(ee: bytes, h: int, fx_set: int, sf: dict[str, Any] | None = None) -> list[Any] | None:
    """[pack, sprite id, palette] a header at `h` draws with (pack 'fx': fx_0000.glb, 'glare': fx_0006.glb, 'stage': a
    descriptor of the stage file `sf`, stage_texture), FRAME_COPY for a frame buffer's set, None for another texture."""
    tex = u32(ee, h + H_TEX)
    if tex in FRAME_SETS:
        return FRAME_COPY
    if ee[h + H_CLUT] == SET_TEXTURE:
        return ['fx', ee[h + H_SPRITE], 0] if tex == fx_set else None
    if GLARE_DESC <= tex < GLARE_DESC + GLARE_SPRITES * DESC and (tex - GLARE_DESC) % DESC == 0:
        return ['glare', (tex - GLARE_DESC) // DESC + 1, 0]
    st = stage_texture(sf, tex)
    if st is not None:
        return st
    copy = ee[tex:tex + DESC]
    return _fx_sprite(ee, fx_set, struct.unpack_from('<Q', copy, TEX0_QWORD)[0],
                      lambda d: d[:TEX0_QWORD] == copy[:TEX0_QWORD] and d[TEX0_QWORD + 8:] == copy[TEX0_QWORD + 8:])


def stage_file(ee: bytes) -> dict[str, Any] | None:
    """The stage file's model blob in EE (STAGE_FILE): {base, pack, footer (offsets in the blob, a4_parse.parse_header's
    pack_start / footer), stamp (b64 of the footer's first STAMP bytes, which name the a4 file)}; None without one."""
    b = u32(ee, STAGE_FILE)
    if not 0 < b < len(ee) - MODEL_HEAD or ee[b:b + 1] != MODEL_MAGIC[1] or ee[b + 2:b + 4] != MODEL_MAGIC[3]:
        return None
    w = struct.unpack_from('<20I', ee, b)
    if not b < w[W_PACK] < w[W_FOOTER] <= len(ee) - STAMP:
        return None
    return dict(base=b, pack=w[W_PACK] - b, footer=w[W_FOOTER] - b, stamp=b64(ee[w[W_FOOTER]:w[W_FOOTER] + STAMP]))


def stage_texture(sf: dict[str, Any] | None, tex: int | None) -> list[Any] | None:
    """['stage', offset in the model blob, 0] of a descriptor at `tex` in the stage file's texture pack (`stage_file`): the
    descriptors the stage's effect objects of types 32..43 hand the floor dust (FighterFx, stage-geometry.md 3.1), drawn in
    context 1 as the game relocated them (TBP / CBP moved, the bytes otherwise the file's [C: the eighteen states]); None
    for another address."""
    if sf is None or tex is None or not sf['pack'] <= tex - sf['base'] < sf['footer']:
        return None
    return ['stage', tex - sf['base'], 0]


def _fx_sprite(ee: bytes, fx_set: int, tex0: int, same: Any) -> list[Any] | None:
    """['fx', k, palette] of the effect set's descriptor k whose TEX0 is `tex0` but for its CBP (the palette: the CBP step, 4
    blocks for the 8-bit formats, FUN_00119240) and whose bytes `same` accepts."""
    keep = ~(CBP_BITS << CBP_SHIFT) & (1 << 64) - 1
    table = u32(ee, fx_set + SET_TABLE)
    for k in range(1, MAX_SPRITES):
        blk = u32(ee, table + 4 * k) & ~0xf
        if blk == 0 or blk + DESC > len(ee):
            break
        d = ee[blk:blk + DESC]
        t = struct.unpack_from('<Q', d, TEX0_QWORD)[0]
        if same(d) and t & keep == tex0 & keep:
            step = CLUT8_STEP if (t >> PSM_SHIFT) & 1 else 1
            return ['fx', k, (((tex0 >> CBP_SHIFT) & CBP_BITS) - ((t >> CBP_SHIFT) & CBP_BITS)) // step]
    return None


def packet_texture(ee: bytes, fx_set: int, regs: dict[int, int]) -> list[Any] | None:
    """[pack, sprite id, palette] of a context-2 draw's registers TEX1_2 / TEX0_2 / CLAMP_2 (a descriptor's qwords 1 .. 3): the
    glare's descriptors, else the effect set's (its TEX0 but for the palette's CBP); None for another texture."""
    tex1, tex0, clamp = regs.get(R_TEX1_2), regs.get(R_TEX0_2), regs.get(R_CLAMP_2)
    if tex0 is None:
        return None
    qw = lambda d, j: struct.unpack_from('<Q', d, 16 * j)[0]   # noqa: E731
    for k in range(GLARE_SPRITES):
        d = ee[GLARE_DESC + DESC * k:GLARE_DESC + DESC * (k + 1)]
        if (qw(d, 1), qw(d, 2), qw(d, 3)) == (tex1, tex0, clamp):
            return ['glare', k + 1, 0]
    return _fx_sprite(ee, fx_set, tex0, lambda d: (qw(d, 1), qw(d, 3)) == (tex1, clamp))


def emitter_arrays(ee: bytes, base: int, build: str = 'B03') -> dict[int, dict[str, Any]]:
    """{emitter task: its particle array (sprite_capture.parse_array)} of the sprite system's live arrays in the task pool."""
    out = {}
    for _, kind, rec in live_tasks(ee[base:base + TASKS * TASK_SIZE], base, sprite_kinds(build)):
        if kind == 'array':
            a = parse_array(rec)
            if a['pool'] and 0 < a['count'] <= MAX_PARTICLES:
                out[a['emitter']] = a
    return out


def ribbon_of(ee: bytes, task: int, verts: int, arrays: dict[int, dict[str, Any]], build: str = 'B03') -> dict[str, Any] | None:
    """The particles behind a type-9 task's `verts` vertices when it is a ribbon emitter's draw (by its update function, a quad
    emitter's 34 vertices are as many as a ribbon's of k 0; FUN_00208ef8: a strip of 15 (k + 1) + 2 pairs a particle after its
    first frame): its array's head and flags, channel block, the B-spline table k
    with its weights (RIBBON_WEIGHTS) and the chain's particles."""
    a = arrays.get(task)
    if a is None or sprite_kinds(build).get(u32(ee, task + T_UPDATE)) != 'ribbon':
        return None
    parts = [b for _, b in chain(ee[a['pool']:a['pool'] + a['count'] * PARTICLE], a['first'])]
    drawn = sum(1 for b in parts if not struct.unpack_from('<H', b, P_BORN)[0])
    if not drawn or verts % (2 * drawn):
        return None
    pairs = verts // (2 * drawn)
    k = (pairs - 2) // RIBBON_SEGS - 1
    if k < 0 or RIBBON_SEGS * (k + 1) + 2 != pairs:
        return None
    table = u32(ee, RIBBON_WEIGHTS + DATA_SHIFT[build] + 4 * k)
    return dict(head=a['head'], flags=a['flags'], block=b64(ee[a['channels']:a['channels'] + CHANNEL_BLOCK]), k=k,
                weights=list(struct.unpack_from('<%df' % (4 * (k + 2)), ee, table)), records=[b64(b) for b in parts])


BURST_SPIKES, BURST_DIRS, E_POOL, SLOT_INDEX = 16, 0x100, 0x80, 0xc   # spikes a particle, bytes of its directions behind the records;
                                                                     # the emitter's data +0x80 pool size, a particle's slot


def burst_of(ee: bytes, task: int, verts: int, arrays: dict[int, dict[str, Any]], build: str = 'B03') -> list[str] | None:
    """The particles behind a type-9 task's `verts` vertices when it is a burst emitter's draw (FUN_00208498: 16 triangles each), in
    their order: [the particle's bytes to its variant, its ring's head point (12), its 16 directions with their widths (0x100)]."""
    a = arrays.get(task)
    if a is None or sprite_kinds(build).get(u32(ee, task + T_UPDATE)) != 'burst':
        return None
    parts = [b for _, b in chain(ee[a['pool']:a['pool'] + a['count'] * PARTICLE], a['first'])]
    if verts != 3 * BURST_SPIKES * len(parts):
        return None
    dirs = u32(ee, task + HEADER + H_RECORDS) + u32(ee, task + HEADER + E_POOL) * 3 * BURST_SPIKES * VERTEX
    out = []
    for b in parts:
        at = dirs + u32(b, SLOT_INDEX) * BURST_DIRS
        out.append(b64(b[:P_VARIANT] + b[P_RING + 16 * a['head']:P_RING + 16 * a['head'] + 12] + ee[at:at + BURST_DIRS]))
    return out


def ring_point(ee: bytes, at: int) -> list[float]:
    """A ring's point; 0 for one no sampler wrote yet: what lay there may read as NaN, which JSON (and Godot's parser) has not."""
    p = struct.unpack_from('<3f', ee, at)
    return list(p) if all(map(math.isfinite, p)) else [0.0, 0.0, 0.0]


def trail_of(ee: bytes, base: int, task: int, build: str = 'B03') -> dict[str, Any] | None:
    """The weapon trail behind a type-9 task when it is a trail master's draw task (+0xd0, the band; +0xd4, a ribbon of modes
    2 / 3 with its half width at the task's +0xd8): the master's time, alpha, fade, head, points, n and flags, its slot
    sampler's head and rings and FUN_00215c00's weights for k = TRAIL_K."""
    master = sampler = None
    for i in range(TASKS):
        t = base + i * TASK_SIZE
        if struct.unpack_from('<H', ee, t + T_FLAGS)[0] == FREE:
            continue
        up = u32(ee, t + T_UPDATE) - CODE_SHIFT[build]
        if up == TRAIL_MASTER and task in (u32(ee, t + M_DRAW), u32(ee, t + M_RIBBON_DRAW)):
            master = t
        elif up == TRAIL_SAMPLER:
            sampler = sampler or []
            sampler.append(t)
    if master is None or not sampler:
        return None
    head, points, n, slot = struct.unpack_from('<4H', ee, master + M_HEAD)
    fighter = u32(ee, master + M_FIGHTER)
    mine = [t for t in sampler if u32(ee, t + S_FIGHTER) == fighter and struct.unpack_from('<H', ee, t + S_TRAIL_SLOT)[0] == slot]
    if len(mine) != 1:
        return None
    sm = mine[0]
    rings = u32(ee, sm + S_RINGS)
    vec = lambda o: [ring_point(ee, rings + o + 16 * k) for k in range(RING)]   # noqa: E731
    table = u32(ee, RIBBON_WEIGHTS + DATA_SHIFT[build] + 4 * TRAIL_K)
    ribbon = u32(ee, master + M_RIBBON_DRAW) == task
    return dict(ribbon=ribbon, width=f32(ee, task + R_WIDTH) if ribbon else 0.0, time=f32(ee, master + M_TIME), alpha=f32(ee, master + M_ALPHA), fade=f32(ee, master + M_FADE), head=head,
                points=points, n=n, flags=u32(ee, master + M_FLAGS), sampler_head=struct.unpack_from('<H', ee, sm + S_RING_HEAD)[0],
                tips=vec(0), bases=vec(S_BASES), weights=list(struct.unpack_from('<%df' % (4 * (TRAIL_K + 2)), ee, table)))


def _ordering_tables(q: np.ndarray) -> list[tuple[int, int]]:
    """(start, end) of every run of OT_SLOTS DMA next tags of no data (an ordering table's slots), `q` the memory's qwords."""
    slot = (q[:, 0] == DMA_NEXT << 28) & (q[:, 2] == 0) & (q[:, 3] == 0)
    idx = np.nonzero(slot)[0]
    if not len(idx):
        return []
    br = np.nonzero(np.diff(idx) != 1)[0]
    starts, ends = np.concatenate([[idx[0]], idx[br + 1]]), np.concatenate([idx[br], [idx[-1]]])
    return [(int(s) * 16, int(e) * 16 + 16) for s, e in zip(starts, ends) if e - s + 1 == OT_SLOTS]


def _table_of(ee: bytes, a: int, tables: list[tuple[int, int]]) -> int | None:
    """The ordering table a DMA chain from `a` reaches (through the packets inserted in the same slot before it)."""
    for _ in range(4 * OT_SLOTS):
        for k, (lo, hi) in enumerate(tables):
            if lo <= a < hi:
                return k
        if not 0 <= a <= len(ee) - 16:
            return None
        tag, addr = struct.unpack_from('<II', ee, a)
        ident = tag >> 28 & 7
        if ident == DMA_CNT:
            a += 16 * ((tag & 0xffff) + 1)
        elif ident == DMA_NEXT:
            a = addr & ~0xf
        elif ident in (DMA_REF, DMA_REFS):
            a += 16
        else:
            return None
    return None


def _chain(ee: bytes, table: tuple[int, int]) -> dict[int, int]:
    """The DMA tags hung into a linked ordering table's slots, address -> slot: the packets of its frame, without those of older
    frames that the packet buffer still holds past the frame's own (they point into the table too)."""
    lo, hi = table
    out: dict[int, int] = {}
    for i, a in enumerate(np.frombuffer(ee, '<u4', (hi - lo) // 4, lo).reshape(-1, 4)[:-1, 1]):
        a = int(a)
        if a == lo + 16 * (i + 1):
            continue
        while not lo <= a < hi and a not in out and 0 <= a <= len(ee) - 16:
            out[a] = i
            tag, addr = struct.unpack_from('<II', ee, a)
            ident = tag >> 28 & 7
            if ident == DMA_CNT:
                a += 16 * ((tag & 0xffff) + 1)
            elif ident == DMA_NEXT:
                a = addr & ~0xf
            elif ident in (DMA_REF, DMA_REFS):
                a += 16
            else:
                break
    return out


def _linked(ee: bytes, table: tuple[int, int]) -> int:
    """How many slots of an ordering table hold packets (a reset slot points at the next one)."""
    lo, hi = table
    w = np.frombuffer(ee, '<u4', (hi - lo) // 4, lo).reshape(-1, 4)
    return int(np.count_nonzero(w[:-1, 1] != np.arange(lo + 16, hi, 16)))


SECTION2_PRIM = 0x5c                                           # a section-2 triangle's: Gouraud, textured, blended (FUN_0010b370)
DEPTH_KEY, TABLE_SIZE = 0.12, 0x1fea - 2                       # FUN_0010db58's slot min(0.12 k, 1) x DAT_004e4d34


def section2_triangles(ee: bytes, table: tuple[int, int]) -> list[tuple[int, int, int]]:
    """(slot, the slot FUN_0010db58 gives it, address) of every section-2 triangle (formats/model.md 2.2 "Section 2") linked in an
    ordering table, in the order it draws them: a packet of 10 quad words, the GIF tag and three vertices of ST Q / RGBAQ / XYZF2.
    Packets are allocated downwards, so within a slot a rising address is the last linked first."""
    lo, hi = table
    out = []
    for s in range(OT_SLOTS):
        at = u32(ee, lo + 16 * s + 4) & ~0xf
        for _ in range(4 * OT_SLOTS):
            if lo <= at < hi or not 0 <= at <= len(ee) - 16 * 11:
                break
            tag, addr = struct.unpack_from('<II', ee, at)
            ident = tag >> 28 & 7
            if ident == DMA_REF:
                at += 16
                continue
            if ident != DMA_NEXT:
                break
            if tag & 0xffff == 10 and u32(ee, at + 20) >> 15 & 0x7ff == SECTION2_PRIM:
                q = [struct.unpack_from('<2f', ee, at + 32 + 48 * k + 8) for k in range(3)]
                key = sum(v[q[0][0] == 1.0] for v in q) / 3        # Q = 1 / w, or the word after it where Q is 1
                out.append((s, int(min(DEPTH_KEY * key, 1.0) * TABLE_SIZE), at))
            at = addr & ~0xf
    return out


def _ad_registers(ee: bytes, p: int, end: int, regs: dict[int, int]) -> None:
    """The A+D writes of the GIF packets in ee[p:end] into `regs` (register -> value)."""
    while p < end:
        t0, t1, r0, _ = struct.unpack_from('<4I', ee, p)
        if t1 >> 28 != 1 or r0 & 0xf != AD_TAG[2] or t1 >> 26 & 3:
            return
        n = t0 & 0x7fff
        for k in range(n):
            regs[ee[p + 16 * (k + 1) + 8]] = struct.unpack_from('<Q', ee, p + 16 * (k + 1))[0]
        p += 16 * (n + 1)


def _texture_registers(ee: bytes, q: np.ndarray, at: int, end: int) -> tuple[dict[int, int], int | None]:
    """(the A+D registers of a packet's texture prologue, the descriptor's address), its DMA tag at qword `at`: a ref to
    a descriptor (its address), or a DMA cnt of the registers ending at qword `end` (searched back from `at`; None)."""
    regs: dict[int, int] = {}
    tag = int(q[at, 0])
    if tag >> 28 & 7 == DMA_REF:
        src = int(q[at, 1]) & ~0xf
        _ad_registers(ee, src, src + 16 * (tag & 0xffff), regs)
        return regs, src
    for m in range(at, max(at - PROLOGUE_MAX, 0), -1):
        t = int(q[m, 0])
        if t >> 28 & 7 == DMA_CNT and t & 0xffff == end - m - 1:
            _ad_registers(ee, 16 * (m + 1), 16 * end, regs)
            break
    return regs, None


def _packet_look(ee: bytes, fx_set: int, prim: int, prologue: tuple[dict[int, int], int | None], alpha: int,
                 sf: dict[str, Any] | None) -> tuple[int, list[Any] | None]:
    """(ALPHA, texture) a packet draws with (`prologue`: _texture_registers): context 2 the packet's ALPHA_2 and
    packet_texture; context 1 its descriptor's ALPHA_1 and the stage file's descriptor it refers to (stage_texture)."""
    regs, src = prologue
    if prim & CTXT:
        return alpha, packet_texture(ee, fx_set, regs)
    return regs.get(R_ALPHA_1, alpha), stage_texture(sf, src)


def picture_strips(ee: bytes, fx_set: int, newest: bool = False) -> list[dict[str, Any]] | None:
    """The effects' packets of the picture's frame, every one built for the reset ordering table (`newest`: the linked one's,
    the records' frame): FUN_00113388's chunks, FUN_00110d30's and FUN_00112028's sprites (`sprite`), [{prim, alpha, texture (_packet_look),
    verts (PK_VERTEX bytes a vertex: a chunk's PACKED qwords, a sprite's corners with its colour), `torn` (_torn), `slot` (in the
    linked table)}]; None without the two tables, one with fewer linked slots (the reset one) than the other."""
    q = np.frombuffer(ee[:len(ee) // 16 * 16], '<u4').reshape(-1, 4)
    tables = _ordering_tables(q)
    if len(tables) != 2:
        return None
    links = [_linked(ee, t) for t in tables]
    if links[0] == links[1]:            # the reset one holds at most the next frame's first packet [the eighteen states: 1]
        return None
    picture = links.index(max(links) if newest else min(links))
    sf = stage_file(ee)
    if newest:
        sent = _chain(ee, tables[picture])
        mine = lambda k: 16 * (k - 1) in sent                                        # noqa: E731
        look = lambda k, tag: dict(_torn(tag), slot=sent[16 * (k - 1)])              # noqa: E731
    else:                                       # the reset table sends nothing any more: the packets that point into it
        mine = lambda k: _table_of(ee, int(q[k - 1, 1]) & ~0xf, tables) == picture   # noqa: E731
        look = lambda k, tag: _torn(tag)                                             # noqa: E731
    i = np.nonzero((q[:, 2] == PACKED_REGS) & (q[:, 3] == 0) & (q[:, 1] >> 26 == 0xc))[0]   # NREG 3, PACKED
    i = i[i >= 6]
    n = q[i, 0] & 0x7fff
    ok = ((q[i - 1, 0] >> 28 & 7) == DMA_NEXT) & ((q[i - 1, 0] & 0xffff) == 1 + 3 * n) & (q[i - 2, 2] == R_UV) \
        & (q[i - 3, 2] == R_ALPHA_2) & (q[i - 4, 0] == AD_TAG[0]) & (q[i - 4, 1] == AD_TAG[1]) & (q[i - 4, 2] == AD_TAG[2]) \
        & (q[i - 5, 0] == CNT3)
    out = []
    for k in (int(k) for k in i[ok]):
        if not mine(k):
            continue
        prim = int(q[k, 1] >> 15) & 0x7ff
        prologue = _texture_registers(ee, q, k - 6, k - 5)
        alpha, tex = _packet_look(ee, fx_set, prim, prologue, struct.unpack_from('<Q', ee, 16 * (k - 3))[0], sf)
        out.append(dict(prim=prim, alpha=alpha, texture=tex,
                        verts=b64(ee[16 * (k + 1):16 * (k + 1) + PK_VERTEX * int(q[k, 0] & 0x7fff)]), **look(k, prologue)))
    i = np.nonzero((q[:, 2] == SPRITE_REGS[0]) & (q[:, 3] == SPRITE_REGS[1]) & (q[:, 1] >> 28 == SPRITE_NREG)
                   & (q[:, 1] >> 26 & 3 == 0) & (q[:, 0] & 0x7fff == 1))[0]
    i = i[(i >= 2) & (i + SPRITE_QWC < len(q))]
    i = i[((q[i - 1, 0] >> 28 & 7) == DMA_NEXT) & ((q[i - 1, 0] & 0xffff) == SPRITE_QWC)]
    i = i[q[i + SP_ALPHA, 2] & 0xff == R_ALPHA_2]   # the A+D slot ALPHA_2's: a packet the next frame's wrote into is not
    for k in (int(k) for k in i):                   # (states/476: a descriptor's GIF tag there and chunk tags past it)
        if not mine(k):
            continue
        prim = int(q[k, 1] >> 15) & 0x7ff
        prologue = _texture_registers(ee, q, k - 2, k - 1)
        alpha, tex = _packet_look(ee, fx_set, prim, prologue, struct.unpack_from('<Q', ee, 16 * (k + SP_ALPHA))[0], sf)
        qw = lambda j: ee[16 * (k + j):16 * (k + j + 1)]   # noqa: E731
        corners = b''.join(qw(SP_FIRST + 2 * c) + qw(SP_RGBA) + qw(SP_FIRST + 2 * c + 1) for c in range(SPRITE_CORNERS))
        out.append(dict(prim=prim, alpha=alpha, texture=tex, verts=b64(corners), sprite=True, **look(k, prologue)))
    i = np.nonzero((q[:, 2] == RECT_REGS[0]) & (q[:, 3] == RECT_REGS[1]) & (q[:, 1] >> 28 == RECT_NREG)
                   & (q[:, 1] >> 26 & 3 == 0) & (q[:, 0] & 0x7fff == 1))[0]
    i = i[(i >= 2) & (i + RECT_QWC < len(q))]
    i = i[((q[i - 1, 0] >> 28 & 7) == DMA_NEXT) & ((q[i - 1, 0] & 0xffff) == RECT_QWC) & (q[i + RC_ALPHA, 2] & 0xff == R_ALPHA_2)]
    i = i[q[i + RC_FIRST + 1, 2] == q[i + RC_FIRST + 3, 2]]     # one Z: a later packet's tags lie over the end of an old one's
    for k in (int(k) for k in i):
        if not mine(k):
            continue
        prim = int(q[k, 1] >> 15) & 0x7ff
        prologue = _texture_registers(ee, q, k - 2, k - 1)
        alpha, tex = _packet_look(ee, fx_set, prim, prologue, struct.unpack_from('<Q', ee, 16 * (k + RC_ALPHA))[0], sf)
        out.append(dict(prim=prim, alpha=alpha, texture=tex, verts=b64(_rect_corners(q[k + RC_RGBA], q[k + RC_FIRST:k + RECT_QWC])),
                        sprite=True, **look(k, prologue)))
    return out


def newest_clipped(ee: bytes, fx_set: int) -> list[dict[str, Any]]:
    """FUN_00113f40's packets (draw type CLIPPED) in the linked ordering table, the records' frame: [{slot, prim, alpha, texture,
    triangles (those the GS draws)}], each task's strip or fan and the triangles it cuts, a fan each."""
    q = np.frombuffer(ee[:len(ee) // 16 * 16], '<u4').reshape(-1, 4)
    tables = _ordering_tables(q)
    if not tables:
        return []
    sent = _chain(ee, max(tables, key=lambda t: _linked(ee, t)))
    i = np.nonzero((q[:, 2] == PACKED_REGS) & (q[:, 3] == 0) & (q[:, 1] >> 26 == 0xc))[0]   # NREG 3, PACKED
    i = i[i >= 5]
    out = []
    for k in (int(k) for k in i[(q[i - 4, 0] == CNT2) & (q[i - 2, 2] == R_ALPHA_2)]):
        if 16 * (k - 1) not in sent:
            continue
        prim, n = int(q[k, 1] >> 15) & 0x7ff, int(q[k, 0] & 0x7fff)
        alpha, tex = _packet_look(ee, fx_set, prim, _texture_registers(ee, q, k - 5, k - 4),
                                  struct.unpack_from('<Q', ee, 16 * (k - 2))[0], None)
        kicks = sum(not int(q[k + 3 * v + 3, 3]) & ADC_BIT for v in range(2, n))
        out.append(dict(slot=sent[16 * (k - 1)], prim=prim, alpha=alpha, texture=tex, triangles=kicks))
    return out


def newest_discs(ee: bytes) -> list[dict[str, Any]]:
    """The untextured discs (FUN_00123a98, command 6027's tear on the floor) in the linked ordering table, the records' frame:
    [{slot, alpha, points: [[frame x, y, [r, g, b, a]] of the centre and the rim's DISC_RIM vertices]}]."""
    return _untextured(ee, DISC_TAG, [2, *range(5, 5 + 2 * DISC_RIM, 2)], 'points')


def newest_lines(ee: bytes) -> list[dict[str, Any]]:
    """The untextured lines (FUN_00121d50, command 6002's drops) in the linked ordering table, the records' frame: [{slot, alpha,
    ends: [[frame x, y, [r, g, b, a]] of both ends]}]."""
    return _untextured(ee, LINE_TAG, [2, 4], 'ends')


def mirrored_draws(ee: bytes, build: str = 'B03') -> list[dict[str, Any]]:
    """The type-22 tasks of the effect pool, each as `extract` has a type-5 task (without its texture)."""
    base = pool_base(u32(ee, sprite_addrs(build)['manager']))
    out = []
    for t in range(base, base + TASKS * TASK_SIZE, TASK_SIZE):
        fl = struct.unpack_from('<H', ee, t + T_FLAGS)[0]
        n, recs = struct.unpack_from('<H', ee, t + HEADER + H_COUNT)[0], u32(ee, t + HEADER + H_RECORDS)
        if fl != FREE and fl & TYPE_MASK == MIRRORED and n and recs:
            out.append(dict(task=t, type=MIRRORED, header=b64(ee[t + HEADER:t + HEADER + HEADER_SIZE]),
                            **_sprite_records(ee, recs, n, u32(ee, t + HEADER + H_TABLE))))
    return out


def brightness_words(ee: bytes, build: str = 'B03') -> list[float]:
    """The brightness words the records' frame drew its effects with: 1, and what each running ramp of 1029 wrote."""
    base = pool_base(u32(ee, sprite_addrs(build)['manager']))
    out = {1.0}
    for t in range(base, base + TASKS * TASK_SIZE, TASK_SIZE):
        if u32(ee, t + RAMP_VTAB) == RAMP_METHODS and f32(ee, t + RAMP_DELAY) <= 0:
            x, step = f32(ee, t + RAMP_AT), f32(ee, t + RAMP_STEP)
            for at in {x - step, x} if x >= 1 else {x - step} if x > 0 else set():      # at 1 it stays there
                out.add(f32(ee, t + RAMP_FROM) * (1 - at) + f32(ee, t + RAMP_TO) * at)
    return sorted(out)


def newest_mirrored(ee: bytes) -> list[dict[str, Any]]:
    """FUN_001167e0's packets in the linked ordering table, the records' frame: [{slot, alpha, colour (4 bytes), verts: [[frame x, y,
    GS Z, u, v, its triangle not drawn (ADC)] of the 12]}]."""
    q = np.frombuffer(ee[:len(ee) // 16 * 16], '<u4').reshape(-1, 4)
    tables = _ordering_tables(q)
    if not tables:
        return []
    sent = _chain(ee, max(tables, key=lambda t: _linked(ee, t)))
    out = []
    for k in (int(k) for k in np.nonzero((q == np.frombuffer(struct.pack('<2Q', *MIRROR_TAG), '<u4')).all(1))[0]):
        if 16 * (k + MR_DMA) not in sent or q[k + MR_ALPHA, 2] != R_ALPHA_2:
            continue
        verts = []
        for j in range(k + 1, k + 1 + 2 * len(MIRROR_PLACES), 2):
            s, t, w = struct.unpack_from('<3f', ee, 16 * j)
            x, y, z, adc = (int(v) for v in q[j + 1])
            verts.append([x / FTOI4 - XY_OFFSET[0], y / FTOI4 - XY_OFFSET[1], z >> 4 & Z_MASK, s / w, t / w, bool(adc & ADC_BIT)])
        out.append(dict(slot=sent[16 * (k + MR_DMA)], alpha=struct.unpack_from('<Q', ee, 16 * (k + MR_ALPHA))[0],
                        colour=[int(v) for v in q[k + MR_RGBA]], verts=verts))
    return out


def _sprite_records(ee: bytes, recs: int, n: int, tab: int) -> dict[str, Any]:
    """The `n` sprite records at `recs`, their part of the UV table `tab` and the colours they point at: `extract`'s fields."""
    rs = ee[recs:recs + n * SPRITE]
    last = max(struct.unpack_from('<H', rs, SPRITE * k + S_UV)[0] for k in range(n))
    out: dict[str, Any] = dict(records=b64(rs), table=b64(ee[tab:tab + (last + 1) * UV_ENTRY]))
    colours = {}
    for k in range(n):
        if rs[SPRITE * k + S_FLAGS] & S_FLOAT_BITS == S_COLOUR_PTR:
            p = u32(rs, SPRITE * k + S_COLOUR)
            colours[str(k)] = b64(ee[p:p + 16])
    if colours:
        out['colours'] = colours
    return out


def _untextured(ee: bytes, gif_tag: tuple[int, int], at: list[int], name: str) -> list[dict[str, Any]]:
    """The packets of the linked ordering table that start with `gif_tag`, their ALPHA_2 behind it and a colour and a vertex at each
    of the qwords `at`."""
    q = np.frombuffer(ee[:len(ee) // 16 * 16], '<u4').reshape(-1, 4)
    tables = _ordering_tables(q)
    if not tables:
        return []
    sent = _chain(ee, max(tables, key=lambda t: _linked(ee, t)))
    tag = np.frombuffer(struct.pack('<2Q', *gif_tag), '<u4')
    out = []
    for k in (int(k) for k in np.nonzero((q == tag).all(1))[0]):
        if 16 * (k - 1) not in sent:
            continue
        points = [[*(float(q[k + j + 1, c]) / FTOI4 - XY_OFFSET[c] for c in (0, 1)), [int(v) for v in q[k + j]]] for j in at]
        out.append({'slot': sent[16 * (k - 1)], 'alpha': int(q[k + 1, 0]), name: points})
    return out


def _rect_corners(rgba: np.ndarray, ends: np.ndarray) -> bytes:
    """A GS sprite's ST / XYZF2 qwords of its top left and bottom right vertex (`ends`, 4 x 4 words) as the four corners of
    FUN_00110d30's strip (top left, top right, bottom left, bottom right), each with the colour `rgba`."""
    st, xyz = ends[::2], ends[1::2]
    out = b''
    for y in (0, 1):
        for x in (0, 1):
            s, v = st[1].copy(), xyz[1].copy()       # the second vertex's q and Z are the sprite's
            s[0], s[1], v[0], v[1] = st[x][0], st[y][1], xyz[x][0], xyz[y][1]
            out += s.tobytes() + rgba.tobytes() + v.tobytes()
    return out


def _torn(prologue: tuple[dict[int, int], int | None]) -> dict[str, bool]:
    """{torn: True} for a packet whose texture prologue (_texture_registers) is gone: the next frame's packets wrote over
    the qwords before it (vertices where its DMA tag was, states/532 and states2/404: one context-1 chunk each), so its
    texture is unknown; {} otherwise."""
    return {} if prologue[0] else dict(torn=True)


def extract(ee: bytes, build: str = 'B03') -> dict[str, Any]:
    """The draw tasks (types 3 / 5 / 9) of the effect pool: [{task, type, header, records, table, texture}], a ribbon's, a
    weapon trail's, a burst's and a wave piece's with what rebuilds its vertices (`ribbon`, `trail`, `burst`, `piece`); `picture`: the effects'
    packets of the picture's frame (picture_strips); `others`: the pool's other sprite draw types (OTHER_SPRITES); `clipped`: the
    type-20 tasks as those of type 9; `commands`: the motion commands' own effect tasks (sprite_capture.COMMAND_EFFECTS) as a
    `capture_commands` frame has them; `lines`: newest_lines; `discs`: newest_discs; `packets`: newest_clipped;
    `sprites`: the sprites of picture_strips' newest table."""
    base = pool_base(u32(ee, sprite_addrs(build)['manager']))
    fx_set = u32(ee, FX_SET)
    sf = stage_file(ee)
    arrays = emitter_arrays(ee, base, build)
    effects = effect_kinds(build)
    out = []
    clipped = []
    others = set()
    for i in range(TASKS):
        t = base + i * TASK_SIZE
        fl = struct.unpack_from('<H', ee, t + T_FLAGS)[0]
        typ = fl & TYPE_MASK
        if fl != FREE and typ in OTHER_SPRITES:
            others.add(typ)
        if fl == FREE or typ not in (*TYPES, CLIPPED):
            continue
        h = t + HEADER
        n = struct.unpack_from('<H', ee, h + H_COUNT)[0]
        recs = u32(ee, h + H_RECORDS)
        if n == 0 or recs == 0 or (typ in (9, CLIPPED) and not ee[h + H_SHOWN]):
            continue
        rec: dict[str, Any] = dict(task=t, type=typ, header=b64(ee[h:h + HEADER_SIZE]), texture=texture(ee, h, fx_set, sf))
        tab = u32(ee, h + H_TABLE)
        if typ in (9, CLIPPED):
            rec['records'] = b64(ee[recs:recs + n * VERTEX])
            if ee[h + H_MODE] in (1, 2) and tab:
                rec['table'] = b64(ee[tab:tab + MATRIX])
            if typ == CLIPPED:
                clipped.append(rec)
                continue
            rb = ribbon_of(ee, t, n, arrays, build)
            if rb is not None:
                rec['ribbon'] = rb
            burst = burst_of(ee, t, n, arrays, build)
            if burst is not None:
                rec['burst'] = burst
            tr = trail_of(ee, base, t, build) if rb is None and ee[h + H_MODE] in (0, 2) else None
            if tr is not None:
                rec['trail'] = tr
            if effect_kind(ee[t:t + TASK_SIZE], effects) in WAVE_PIECES:
                rec['piece'] = {k: f32(ee, t + o) for k, o in (('left', W_LEFT), ('alpha', W_ALPHA), ('radius', W_RADIUS),
                                                               ('growth', W_GROWTH), ('speed', W_SPEED), ('total', W_TOTAL))}
        else:
            rec.update(_sprite_records(ee, recs, n, tab))
        out.append(rec)
    draws: dict[str, Any] = dict(fx_set=fx_set, tasks=out, others=sorted(others), clipped=clipped,
                                 commands=command_effects(ee, base, build), lines=newest_lines(ee), discs=newest_discs(ee),
                                 packets=newest_clipped(ee, fx_set),
                                 sprites=[s for s in picture_strips(ee, fx_set, newest=True) or [] if s.get('sprite')])
    if sf is not None:
        draws['stage_file'] = sf
    strips = picture_strips(ee, fx_set)
    if strips is not None:
        draws['picture'] = strips
    return draws


def command_effects(ee: bytes, base: int, build: str = 'B03') -> list[dict[str, Any]]:
    """[{addr, kind, bytes, data}] of the motion commands' effect tasks in EE memory, as `sprite_capture.capture_commands` reads them."""
    kinds = {a + DATA_SHIFT[build]: k for a, k in COMMAND_EFFECTS.items()}
    out = []
    for addr, kind, rec in live_effects(ee[base:base + TASKS * TASK_SIZE], base, (kinds, {})):
        data = [b64(ee[u32(rec, o):u32(rec, o) + size] if u32(rec, o) else b'') for o, size in DATA_KINDS.get(kind, ())]
        out.append(dict(addr=addr, kind=kind, bytes=b64(rec), data=data))
    return out


Pack = dict[int, list[np.ndarray]]


def load_pack(path: str) -> Pack:
    """{sprite id: [RGBA float array of palette 0, 1, ..]} of an effect set glb's `extras.sc3_fx_pack`."""
    with open(path, 'rb') as f:
        blob = f.read()
    n = u32(blob, 12)
    j = json.loads(blob[20:20 + n])
    pack = next(nd['extras']['sc3_fx_pack'] for nd in j['nodes'] if 'sc3_fx_pack' in nd.get('extras', {}))

    def img(s: str) -> np.ndarray:
        import io
        return np.asarray(Image.open(io.BytesIO(base64.b64decode(s))).convert('RGBA'), dtype=np.float32) / 255.0
    out = {int(k): [img(v)] for k, v in pack['sprites'].items()}
    for k, v in pack.get('palettes', {}).items():
        out[int(k)] = [img(s) for s in v]
    return out


def load_stage_pack(a4dir: str, sf: dict[str, Any] | None) -> Pack:
    """{offset in the model blob: [RGBA float array]} of every texture descriptor of the stage file `sf` (stage_file: the a4
    file whose footer at that offset holds its stamp), decoded from its texture pack as the fx packs are
    (a2_gstx.decode_texture); empty without `sf` or a matching file."""
    if sf is None:
        return {}
    key = (os.path.abspath(a4dir), sf['stamp'], sf['footer'], sf['pack'])
    if key not in _STAGE_PACKS:
        import a4_parse
        from stage_capture import stage_files
        stamp = base64.b64decode(sf['stamp'])
        _STAGE_PACKS[key] = {}
        for m, h in stage_files(a4dir).values():
            if h['footer'] == sf['footer'] and h['pack_start'] == sf['pack'] and m[h['footer']:h['footer'] + STAMP] == stamp:
                descs, _ = a4_parse.decode_textures(m, h)
                _STAGE_PACKS[key] = {h['pack_start'] + d['pos']: [d['rgba'].astype(np.float32) / 255.0]
                                     for d in descs if d['rgba'] is not None}
                break
    return _STAGE_PACKS[key]


_STAGE_PACKS: dict[tuple[Any, ...], Pack] = {}   # load_stage_pack's, per a4 folder and stage file


def load_packs(paths: dict[str, str] = PACKS) -> dict[str, Pack]:
    """`load_pack` of each of PACKS that exists (`make import` writes them)."""
    return {k: load_pack(p) for k, p in paths.items() if os.path.exists(p)}


def _rows(s: str) -> np.ndarray:
    return np.frombuffer(base64.b64decode(s), '<f4')[:16].reshape(4, 4).astype(np.float64)


def vu_product(m: np.ndarray, p: np.ndarray) -> np.ndarray:
    """m x p (rows) as the VU0 multiplies matrices: per row acc = m0 p0, then acc += mk pk, each product and sum truncated
    (_trunc); float32 [C: the render context's view-projection is its view x projection so, bit for bit, the 13 states
    whose view is the picture's]."""
    return np.array([_vu_row(m[i], p) for i in range(4)], np.float32)


def _vu_row(r: Sequence[float], p: np.ndarray) -> list[np.float32]:
    """One row of vu_product: r x p."""
    acc = [_trunc(float(r[0]) * float(p[0][j])) for j in range(4)]
    for k in range(1, 4):
        acc = [_trunc(float(acc[j]) + float(_trunc(float(r[k]) * float(p[k][j])))) for j in range(4)]
    return acc


def _ulp_step(x: float, d: int) -> float:
    """The float32 d steps (ulps) from x, across zero by the sign-magnitude order."""
    b = struct.unpack('<I', struct.pack('<f', x))[0]
    i = (b if b < 0x80000000 else -(b & 0x7fffffff)) + d
    return struct.unpack('<f', struct.pack('<I', (i if i >= 0 else 0x80000000 | -i) & 0xffffffff))[0]


def _translation_row(proj: np.ndarray, viewproj: np.ndarray) -> list[float] | None:
    """A view row 3 (tx, ty, tz, 1) whose vu_product row by `proj` is the view-projection's row 3 bit for bit, on the
    context's projection (rows (sx, 0, 0, 0), (0, sy, 0, 0), (cx, cy, a, 1), (0, 0, b, 0)): tz is the row's w, tx and ty the
    float32 nearest the float64 solve whose truncated product gives the row's x and y (a step of tx below the truncation of
    tz cx is lost, so a run of them gives the row: any of them is the row bit for bit); None when none within TRANS_ULPS."""
    row = [0.0, 0.0, float(viewproj[3][3]), 1.0]
    for col in (0, 1):
        want = viewproj[3][col].view('<u4')
        x0 = float(np.float32((float(viewproj[3][col]) - row[2] * float(proj[2][col])) / float(proj[col][col])))
        for d in sorted(range(-TRANS_ULPS, TRANS_ULPS + 1), key=abs):
            row[col] = _ulp_step(x0, d)
            if _vu_row(row, proj)[col].view('<u4') == want:
                break
        else:
            return None
    return row


def picture_view(view: bytes, proj: bytes, viewproj: bytes, rotations: Sequence[bytes] = ()) -> tuple[bytes, bool]:
    """(the view the render context's view-projection was made of, exact): its view when vu_product(view, proj) is the
    view-projection bit for bit; else the first of `rotations` (each camera buffer's +0x80 view, state_capture.CTX_ROT)
    whose rotation rows give the view-projection's rows 0 .. 2 bit for bit, with the translation row _translation_row
    finds, when the whole product is the view-projection bit for bit; else viewproj x proj^-1 in float32 (within about
    1e-6, not bit for bit), not exact.  The current buffer's view word can already hold the next frame's view while its
    view-projection, which the fighters' VU1 packets and the effects' packets carry, is still the picture's [C: states
    247 / 404 / 532 / 798 / 1211, every picture packet on viewproj]; one buffer's +0x80 view then keeps the picture's
    rotation rows bit for bit [C: buffer +0 in 247 / 532 / 798, +0x1c0 in 404 / 1211; in the other 16 states both
    buffers' +0x80 rotation rows equal the view's] but not its translation, which the view-projection fixes only up to a
    run of float32 steps (6 .. 413 a component); every one of them gives the same view-projection and the same strips
    [C: the 15 ribbons of the five states on every one tried, tools/test_draw_records.py]."""
    m = [np.frombuffer(b[:0x40], '<f4').reshape(4, 4) for b in (view, proj, viewproj)]
    if np.array_equal(vu_product(m[0], m[1]).view('<u4'), m[2].view('<u4')):
        return bytes(view[:0x40]), True
    for r in rotations:
        v = np.frombuffer(r[:0x40], '<f4').reshape(4, 4).copy()
        if not np.array_equal(vu_product(v, m[1])[:3].view('<u4'), m[2][:3].view('<u4')):
            continue
        row = _translation_row(m[1], m[2])
        if row is None:
            continue
        v[3] = row
        if np.array_equal(vu_product(v, m[1]).view('<u4'), m[2].view('<u4')):
            return v.astype('<f4').tobytes(), True
    x = m[2].astype(np.float64) @ np.linalg.inv(m[1].astype(np.float64))
    return x.astype('<f4').tobytes(), False


def picture_camera(data: dict[str, Any]) -> tuple[np.ndarray, np.ndarray]:
    """(view, view-projection) of the picture's frame (state_capture.extract's `picture_view`, picture_view)."""
    return _rows(data['picture_view']), _rows(data['viewproj'])


def _frame(h: np.ndarray) -> tuple[float, float, float, float] | None:
    """Frame pixel, w and z' / w of a clip-space row (x', y', z', w) of the context's projection."""
    if h[3] <= NEAR:
        return None
    return h[0] / h[3] - XY_OFFSET[0], h[1] / h[3] - XY_OFFSET[1], h[3], h[2] / h[3]


def gs_z(z: float) -> float:
    """The GS Z of a projected depth z (z' / w): the 24-bit field of a packed XYZF2, vftoi4 (truncated, x 16, saturated to
    32 bits) shifted down by 4, so a negative or too large z wraps."""
    i = int(min(max(z * FTOI4, -INT_RANGE), INT_RANGE - 1))
    return float((i >> 4) & Z_MASK)


def shifted_z(w: float, proj: np.ndarray) -> float:
    """The GS Z of a draw with +0x1f set: the projection's z' / w at the shifted depth w (proj rows 2 / 3, vf21.z / vf22.z)."""
    return gs_z(proj[2][2] + proj[3][2] / w if w else math.copysign(math.inf, proj[3][2]))


@dataclass
class Target:
    """The frame a picture draws into: `add` the added RGB (0..255) of the additive draws, `change` the most each pixel moves
    (8-bit levels), `depth` the fighters' GS Z per pixel (-inf where none; None: no depth test)."""
    add: np.ndarray
    change: np.ndarray
    depth: np.ndarray | None


def load_depth(path: str) -> np.ndarray:
    """The fighters' w per frame pixel of render_state.gd's <state>_depth_<age>.png (inf where no fighter)."""
    im = np.asarray(Image.open(path).convert('RGBA')).astype(np.float64)
    w = (im[..., 0] * 256 + im[..., 1]) / 0xffff * DEPTH_RANGE
    return np.where((im[..., 3] == 255) & (im[..., 2] == 255), w, np.inf)


def _raster(tg: Target, pts: list, uv: list | None, col: list, tex: np.ndarray | None, additive: bool,
            depths: list[float]) -> None:
    """One triangle into the frame, its pixels drawn where its GS Z (`depths` per vertex, interpolated over the screen) is not
    behind a fighter's (the effects' depth test against the fighters' depth, the larger Z nearer)."""
    p = np.array(pts, np.float64)
    x0, y0 = max(int(math.floor(p[:, 0].min())), 0), max(int(math.floor(p[:, 1].min())), 0)
    x1, y1 = min(int(math.ceil(p[:, 0].max())), FRAME[0] - 1), min(int(math.ceil(p[:, 1].max())), FRAME[1] - 1)
    if x0 > x1 or y0 > y1:
        return
    d = (p[1, 0] - p[0, 0]) * (p[2, 1] - p[0, 1]) - (p[2, 0] - p[0, 0]) * (p[1, 1] - p[0, 1])
    if abs(d) < 1e-9:
        return
    yy, xx = np.mgrid[y0:y1 + 1, x0:x1 + 1].astype(np.float64)
    xx += 0.5
    yy += 0.5
    w1 = ((xx - p[0, 0]) * (p[2, 1] - p[0, 1]) - (p[2, 0] - p[0, 0]) * (yy - p[0, 1])) / d
    w2 = ((p[1, 0] - p[0, 0]) * (yy - p[0, 1]) - (xx - p[0, 0]) * (p[1, 1] - p[0, 1])) / d
    w0 = 1 - w1 - w2
    inside = (w0 >= 0) & (w1 >= 0) & (w2 >= 0)
    sub = (slice(y0, y1 + 1), slice(x0, x1 + 1))
    if tg.depth is not None:
        inside &= w0 * depths[0] + w1 * depths[1] + w2 * depths[2] >= tg.depth[sub]
    if not inside.any():
        return
    c = np.array(col, np.float64)
    rgba = w0[..., None] * c[0] + w1[..., None] * c[1] + w2[..., None] * c[2]
    if tex is not None and uv is not None:
        t = np.array(uv, np.float64)
        u = w0 * t[0, 0] + w1 * t[1, 0] + w2 * t[2, 0]
        v = w0 * t[0, 1] + w1 * t[1, 1] + w2 * t[2, 1]
        th, tw = tex.shape[:2]
        tx = np.clip((u * tw).astype(int), 0, tw - 1)
        ty = np.clip((v * th).astype(int), 0, th - 1)
        rgba = rgba * tex[ty, tx]
    a = np.clip(rgba[..., 3], 0, None)
    rgb = np.clip(rgba[..., :3], 0, None) * 255.0
    if additive:
        added = rgb * a[..., None] * inside[..., None]
        tg.add[sub] += added
        tg.change[sub] += added.max(axis=2)
    else:
        tg.change[sub] += a * 255.0 * inside


def projected(rec: dict, header: bytes, vp: np.ndarray, proj: np.ndarray) -> list[tuple]:
    """FUN_00113388's vertices of a type-9 record: per vertex ((frame x, y, GS Z) or None behind the near plane, (s, t), the
    colour (1 = 128), ADC: no triangle ends there)."""
    vs = base64.b64decode(rec['records'])
    mode = header[H_MODE]
    m = vp if mode == 0 or 'table' not in rec else _rows(rec['table']) @ (vp if mode == 1 else proj)
    scale = f32(header, H_BIAS)        # +0x1f: the w bias, unclamped (WeaponGlare.NO_CLAMP); else the Z scale
    du, dv = struct.unpack_from('<2f', header, H_UV)
    pts = []
    kill = 0
    for k in range(len(vs) // VERTEX):
        o = VERTEX * k
        pos = np.array(struct.unpack_from('<4f', vs, o + V_POS), np.float64)
        pos[3] = 1.0
        q = _frame(pos @ m)
        # FUN_00113388's ADC: a vertex's own flag kills it; one behind NEAR or outside the guard band kills itself and the
        # next two (every triangle it is part of)
        if u32(vs, o + V_ADC) and kill < 1:
            kill = 1
        if q is None or not all(0 <= c + XY_OFFSET[i] < GUARD for i, c in enumerate(q[:2])):
            adc, kill = True, KILL_NEXT
            if q is not None:                        # the packet takes 16 bits of X and Y: a fan goes on about that point
                q = (*((c + XY_OFFSET[i]) % GUARD - XY_OFFSET[i] for i, c in enumerate(q[:2])), *q[2:])
        else:
            adc = kill != 0
            kill = max(kill - 1, 0)
        s, t = struct.unpack_from('<2f', vs, o)
        if q is not None:
            q = (*q[:2], shifted_z(q[2] - scale, proj) if header[H_BIASED] else gs_z(scale * q[3]))
        pts.append((q, (s + du, t + dv), np.array(struct.unpack_from('<4f', vs, o + V_COLOUR)), adc))
    return pts


def chunks(n: int) -> list[tuple[int, int]]:
    """FUN_00113388's chunks of a draw of `n` vertices: (first, end) of each, CHUNK new vertices after the last two of the
    chunk before."""
    return [(max(a - 2, 0), min(a + CHUNK, n)) for a in range(0, n, CHUNK)]


def _triangles(rec: dict, header: bytes, tex: np.ndarray | None, vp: np.ndarray, proj: np.ndarray, tg: Target) -> int:
    prim = (header[H_PRIM] | STRIP) & 7
    additive = struct.unpack_from('<Q', header, H_ALPHA)[0] == ADD_ALPHA
    pts = projected(rec, header, vp, proj)
    n = 0
    for k in range(2, len(pts)):
        if pts[k][3]:
            continue
        tri = [pts[0], pts[k - 1], pts[k]] if prim == FAN else [pts[k - 2], pts[k - 1], pts[k]]
        if any(t[0] is None for t in tri):
            continue
        _raster(tg, [t[0][:2] for t in tri], [t[1] for t in tri], [t[2] for t in tri], tex, additive, [t[0][2] for t in tri])
        n += 1
    return n


def strip_vertices(st: dict[str, Any]) -> list[tuple]:
    """A chunk of picture_strips as the GS takes it, in projected's shape: per vertex ((frame x, y, GS Z), (s / q, t / q),
    the colour bytes / 128, ADC)."""
    vs = base64.b64decode(st['verts'])
    pts = []
    for k in range(len(vs) // PK_VERTEX):
        o = PK_VERTEX * k
        s, t, q = struct.unpack_from('<3f', vs, o + PK_ST)
        x, y, z, f = struct.unpack_from('<4I', vs, o + PK_XYZ)
        rgba = np.array([c & 0xff for c in struct.unpack_from('<4I', vs, o + PK_RGBA)], np.float64) / COLOUR_ONE
        uv = (s / q, t / q) if q else (s, t)
        xyz = ((x & 0xffff) / XY_FRACTION - XY_OFFSET[0], (y & 0xffff) / XY_FRACTION - XY_OFFSET[1], float(z >> 4 & Z_MASK))
        pts.append((xyz, uv, rgba, bool(f & ADC_BIT)))
    return pts


def drawn_vertex(vs: bytes, k: int) -> bool:
    """Whether vertex k of a chunk's PACKED qwords (picture_strips' `verts`) is one FUN_00113388 writes for a vertex it draws
    (DRAWN_*).  A vertex of a triangle the GS draws that is not one was written over after the picture's frame took it (DMA
    and GIF tags, A+D writes inside the reset table's chunks [C: states_nt1]; the next frame's packets [L])."""
    o = PK_VERTEX * k
    s, t, q = struct.unpack_from('<3f', vs, o + PK_ST)
    rgba = struct.unpack_from('<4I', vs, o + PK_RGBA)
    x, y, _, f = struct.unpack_from('<4I', vs, o + PK_XYZ)
    return (u32(vs, o + PK_ST + 12) == 0 and math.isfinite(s) and math.isfinite(t) and DRAWN_Q_MIN <= q <= DRAWN_Q_MAX
            and max(rgba) <= DRAWN_RGBA_MAX and max(x, y) <= DRAWN_XY_MAX and f in (0, ADC_BIT))


def _packet_strip(st: dict[str, Any], tex: np.ndarray | None, tg: Target) -> tuple[int, int]:
    """One chunk of picture_strips into the frame (strip_vertices), a vertex with ADC set drawing no triangle: (triangles
    drawn, triangles lost).  A chunk's triangle with a vertex that is not FUN_00113388's for a drawn one (drawn_vertex) is
    lost: written over since, the triangle the GS drew is unknown.  FUN_00110d30's sprites are not checked (their packets
    are taken by their A+D slot, picture_strips)."""
    pts = strip_vertices(st)
    vs = base64.b64decode(st['verts'])
    drawn = [True] * len(pts) if st.get('sprite') else [drawn_vertex(vs, k) for k in range(len(pts))]
    fan = (st['prim'] & 7) == FAN
    additive = st['alpha'] == ADD_ALPHA
    n = lost = 0
    for k in range(2, len(pts)):
        if pts[k][3]:
            continue
        ks = (0, k - 1, k) if fan else (k - 2, k - 1, k)
        if not all(drawn[i] for i in ks):
            lost += 1
            continue
        tri = [pts[i] for i in ks]
        _raster(tg, [t[0][:2] for t in tri], [t[1] for t in tri], [t[2] for t in tri], tex, additive, [t[0][2] for t in tri])
        n += 1
    return n, lost


def channel_back(v: float, r: float, b0: float, b1: float, wrap: bool, bounce: bool, dt: float) -> float:
    """A particle channel's value a frame earlier: FighterSprites.channel_step undone (value - rate dt, wrapped or reflected
    back into its bounds with the rate it holds now); a channel clamped this frame (its rate zeroed at a bound) stays."""
    x = v - r * dt
    lo, hi = min(b0, b1), max(b0, b1)
    if bounce:
        if x < lo:
            x = 2 * lo - x
        if x > hi:
            x = 2 * hi - x
    elif wrap:
        if x > hi:
            x -= hi - lo
        elif x < lo:
            x += hi - lo
    return x


def byte_colour(rgba: bytes) -> np.ndarray:
    """The GS colour (1 = 128) of a sprite record's four colour bytes: (c + 1) x 128 >> 8, PADDUH 1 / PMULTH in FUN_00110d30 and
    FUN_00112028, the 128 the context's +0x390 (FUN_0012a2c8: the brightness word, at most 128) [C code + state]."""
    return ((np.frombuffer(rgba, np.uint8).astype(np.int64) + 1) * int(COLOUR_ONE) >> 8) / COLOUR_ONE


def sprite_quads(rec: dict, header: bytes, vp: np.ndarray, proj: np.ndarray,
                 focal: tuple[float, float, float]) -> list[tuple[int, list, list | None, np.ndarray, float]]:
    """FUN_00110d30's quads of a type-5 task's shown records (type 3's FUN_00112028: the same without the near fade): (record,
    frame corners top left, top right, bottom left, bottom right, their (u, v) or None, the colour (1 = 128), GS Z)."""
    rs = base64.b64decode(rec['records'])
    table = base64.b64decode(rec['table'])
    out = []
    for k in range(len(rs) // SPRITE):
        o = SPRITE * k
        if not rs[o + S_SHOWN]:
            continue
        c = np.array(struct.unpack_from('<4f', rs, o), np.float64) + np.array(struct.unpack_from('<4f', rs, o + S_OFFSET))
        c[3] = 1.0
        q = _frame(c @ vp)
        if q is None:
            continue
        bits = rs[o + S_FLAGS] & S_FLOAT_BITS
        if bits == 0:
            col = byte_colour(rs[o + S_COLOUR:o + S_COLOUR + 4])
        elif bits == S_COLOUR_PTR:
            col = np.array(struct.unpack('<4f', base64.b64decode(rec['colours'][str(k)])), np.float64)
        else:
            col = np.array(struct.unpack_from('<4f', rs, o + S_COLOUR), np.float64)
        if bits:                                         # a float colour is clamped to 0 .. 255 (vmax / vmini)
            col = np.clip(col, 0.0, COLOUR_MAX)
            if rec['type'] != 3 and not header[H_BIASED] and q[2] < NEAR_FADE:         # then the near fade (vmulx.w vf1,vf1,vf2)
                col[3] *= q[2]
        sx, sy, turn, cell = f32(rs, o + S_SCALE), f32(rs, o + S_SCALE + 4), f32(rs, o + S_TURN), struct.unpack_from('<H', rs, o + S_UV)[0]
        k_ = focal[0] / q[2]
        hw = f32(rs, o + S_HALF) * sx * k_
        hh = f32(rs, o + S_HALF + 4) * sy * k_
        # the turned offsets' screen x / y x the context's factors (0x111104 / 0x111108); the loop with +0x1f set has none
        ax, ay = (1.0, 1.0) if header[H_BIASED] else (focal[1], focal[2])
        a = turn * 2 * math.pi
        cs, sn = math.cos(a), math.sin(a)
        # corners 0 .. 3: top left, top right, bottom left, bottom right; a positive turn is counter-clockwise on the screen
        corners = [(q[0] + ax * (x * cs + y * sn), q[1] + ay * (-x * sn + y * cs)) for x, y in ((-hw, -hh), (hw, -hh), (-hw, hh), (hw, hh))]
        if not all(0 <= c + o < GUARD for p in corners for c, o in zip(p, XY_OFFSET)):
            continue                                     # a corner off the GS's coordinates: no packet
        e = cell * UV_ENTRY
        uvs = None
        if e + UV_ENTRY <= len(table):
            flip = rs[o + S_FLIP]
            uvs = [struct.unpack_from('<2f', table, e + 16 * (i ^ (flip & 1) ^ (flip & 2))) for i in range(4)]
        scale = f32(rs, o + S_BIAS)
        if not header[H_BIASED] and header[H_SORT] & 3 == SORTED and not 0.0 <= scale / q[2] <= SORT_KEY_MAX:
            continue
        depth = (shifted_z(min(max(q[2] - scale, DEPTH_FLOOR), DEPTH_CEILING), proj) if header[H_BIASED]
                 else gs_z(scale * q[3]))
        out.append((k, corners, uvs, col, depth))
    return out


def sprite_moved(rec: dict[str, Any], k: int, vp: np.ndarray) -> bool:
    """Whether record `k` was placed anew after the frame's draws: a draw writes each record's w into the offset's w (+0x1c), and this
    one's place has another."""
    rs = base64.b64decode(rec['records'])
    c = np.array(struct.unpack_from('<4f', rs, SPRITE * k), np.float64) + np.array(struct.unpack_from('<4f', rs, SPRITE * k + S_OFFSET))
    c[3] = 1.0
    w = float(c @ vp[:, 3])
    return abs(f32(rs, SPRITE * k + S_OFFSET + 12) - w) > W_TOL * abs(w)


def _sprites(rec: dict, header: bytes, tex: np.ndarray | None, vp: np.ndarray, proj: np.ndarray, focal: tuple[float, float, float],
             tg: Target) -> int:
    """Rasterize a world sprite task's sprites (sprite_quads)."""
    additive = struct.unpack_from('<Q', header, H_ALPHA)[0] == ADD_ALPHA
    quads = sprite_quads(rec, header, vp, proj, focal)
    for _, corners, uvs, col, depth in quads:
        for tri in ((0, 1, 2), (1, 3, 2)):
            _raster(tg, [corners[i] for i in tri], [uvs[i] for i in tri] if uvs else None, [col] * 3, tex, additive, [depth] * 3)
    return len(quads)


def rewind_piece(rec: dict[str, Any], dt: float) -> dict[str, Any] | None:
    """A shock wave piece's draw a frame earlier (`piece_step` undone, EffectObjects): the radius less its growth (the fan's x
    and z scale with it, its y are the tip's and the rim's), the frames left plus dt (the fading vertices' alpha), the matrix's
    translation back by the speed along its x row; None for a piece born this frame (its init and first update run in the
    frame the state saved), which the picture did not draw."""
    pc = rec['piece']
    left = pc['left'] + dt
    if left >= pc['total'] or pc['radius'] <= 0.0:
        return None
    k = (pc['radius'] - pc['growth']) / pc['radius']
    a = pc['alpha'] * (1.0 - math.sin(2.0 * math.pi * (left / pc['total'] * 0.25 + 0.25)))
    rs = bytearray(base64.b64decode(rec['records']))
    for v in range(len(rs) // VERTEX):
        o = v * VERTEX
        for axis in (0, 2):
            struct.pack_into('<f', rs, o + V_POS + 4 * axis, f32(rs, o + V_POS + 4 * axis) * k)
        if v in FADE_VERTS:
            struct.pack_into('<f', rs, o + V_COLOUR + 12, a)
    m = bytearray(base64.b64decode(rec['table']))
    for axis in range(3):
        struct.pack_into('<f', m, 0x30 + 4 * axis, f32(m, 0x30 + 4 * axis) - pc['speed'] * f32(m, 4 * axis) * dt)
    return dict(rec, records=b64(bytes(rs)), table=b64(bytes(m)))


def _trunc(x: float) -> np.float32:
    """A float rounded to single precision toward zero, as the VU0's FMAC rounds."""
    r = np.float32(x)
    if abs(float(r)) > abs(x):
        r = np.nextafter(r, np.float32(0))
    return r


def _madd(acc: list[np.float32], w: float | np.float32, p: list[float]) -> list[np.float32]:
    """acc + w p per axis, the product and the sum each truncated (VMADDA)."""
    return [_trunc(float(acc[a]) + float(_trunc(float(w) * float(p[a])))) for a in range(3)]


def bspline32(ctrl: list[list[float]], segs: int, weights: list[float]) -> list[list[np.float32]]:
    """FUN_00215cc0 in single precision truncated: `segs` uniform cubic B-spline segments of `ctrl` on FUN_00215c00's
    weights (4 a point, k + 2 points from t = 0 to 1: a segment takes k + 1 of them, the last k + 2), then the control point
    after the last segment as is."""
    w = [weights[4 * q:4 * q + 4] for q in range(len(weights) // 4)]
    per = len(w) - 1
    path = []
    for j in range(segs):
        for q in range(per + 1 if j == segs - 1 else per):
            acc = [_trunc(float(w[q][0]) * float(ctrl[j][a])) for a in range(3)]
            for i in (1, 2, 3):
                acc = _madd(acc, w[q][i], ctrl[j + i])
            path.append(acc)
    path.append([np.float32(x) for x in ctrl[segs + 2]])
    return path


def ribbon_points(ring: list[list[float]], head: int, weights: list[float], view: np.ndarray) -> list[list[np.float32]]:
    """FUN_00214c20 + FUN_00215cc0 + FUN_00214cb8 in single precision truncated (the VU0's rounding, which the tail's equal
    control points turn into the strip's directions): the B-spline (`weights`, 4 a point) of [h, h, h + 1 .. h + 15, h + 15]
    of the ring from `head`, then each point into the camera frame by the rows of `view`."""
    ctrl = [ring[head]] + [ring[(head + i) & (RING - 1)] for i in range(RING)] + [ring[(head + RING - 1) & (RING - 1)]]
    out = []
    for p in bspline32(ctrl, RIBBON_SEGS, weights):
        acc = [_trunc(float(p[0]) * float(view[0][a])) for a in range(3)]
        for i in (1, 2):
            acc = _madd(acc, p[i], view[i])
        out.append([_trunc(float(acc[a]) + float(view[3][a])) for a in range(3)])
    return out


def ribbon_sides(c: list[list[np.float32]], half: float) -> tuple[np.ndarray, np.ndarray]:
    """FUN_00214cb8's sides (+, -) of camera-frame points: each step turned a quarter turn about z ((x, y) -> (-y, x)),
    normalised unless shorter than NORM_MIN, scaled by the half size; an inner point the average of its two steps."""
    n = len(c)
    cs = np.array(c, np.float32)
    hi, lo = cs.copy(), cs.copy()
    for i in range(n - 1):
        d = [_trunc(float(c[i + 1][a]) - float(c[i][a])) for a in range(3)]
        d = [-d[1], d[0], d[2]]
        ln = math.sqrt(sum(float(x) * float(x) for x in d))
        if ln >= NORM_MIN:
            d = [_trunc(float(x) / ln) for x in d]
        dm = np.array([_trunc(float(x) * half) for x in d], np.float32)
        if i == 0:
            hi[0], lo[0] = cs[0] + dm, cs[0] - dm
        else:
            hi[i] = (hi[i] + (cs[i] + dm)) * np.float32(0.5)
            lo[i] = (lo[i] + (cs[i] - dm)) * np.float32(0.5)
        hi[i + 1], lo[i + 1] = cs[i + 1] + dm, cs[i + 1] - dm
    return hi, lo


def arc_length(p: np.ndarray) -> np.ndarray:
    """FUN_00216d70: the cumulative length along `p`, 0 .. 1."""
    s = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(p.astype(np.float64), axis=0), axis=1))])
    return s / s[-1] if s[-1] > 0 else s


def ribbon_strip(ring: list[list[float]], head: int, weights: list[float], view: np.ndarray,
                 half: float) -> tuple[np.ndarray, np.ndarray]:
    """A ribbon particle's strip in the camera frame of `view` (ribbon_points, ribbon_sides): (+ side, - side)."""
    return ribbon_sides(ribbon_points(ring, head, weights, view), half)


def held_head(flags: int, head: int) -> bool:
    """A ribbon array whose head the 0x400000 hold stopped: FUN_0020d8d8 sets 0x2000 and leaves the head at slot 1 when its
    next slot would be 0, then writes ring[0] = ring[1] + the force alone each frame (FighterSprites: F_HOLD).  The spawn
    can give 0x2000 too (FighterSprites RIBBON_FLAGS: no velocity), so on the frame such an array's head reached slot 1 it
    looks held while that step moved it (rewind_ribbon's `moved`) [L: no state shows it]."""
    return bool(flags & F_HOLD and head == 1 and flags & F_STILL)


def ribbon_ages(rec: dict[str, Any], dt: float) -> list[int | None] | None:
    """The frames each particle of a ribbon draw lived (channel 0 from its bound by its rate), by the index of
    rb['records']; None for one born this frame (it drew nothing then); None for all when a rate is 0 (the age unknown)."""
    rb = rec['ribbon']
    life0 = f32(base64.b64decode(rb['block']), CH_STRIDE * CH_LIFE)
    out: list[int | None] = []
    for r in rb['records']:
        b = base64.b64decode(r)
        if struct.unpack_from('<H', b, P_BORN)[0]:
            out.append(None)
            continue
        life, rate = struct.unpack_from('<2f', b, P_CH + 8 * CH_LIFE)
        if rate == 0:
            return None
        out.append(round((life - life0) / (rate * dt)))
    return out


def lost_oldest(rec: dict[str, Any], age: int) -> bool:
    """A particle of `age` frames whose ring no longer holds the frame before's oldest point (ring[head] then): the spawn
    fills the 16 slots and each step writes one, so the last copy of the spawn point is gone at 16 frames, and the
    jitter moved the oldest copy left (ring[head + age]) at its first step, so at 15 under a jitter too."""
    return age >= RING or (age == RING - 1 and bool(jitter_half(rec['ribbon']['flags'])))


def oldest_guess(rec: dict[str, Any], dt: float) -> list[Any] | None:
    """A start for each lost oldest point (lost_oldest) of a ribbon draw, by the index of rb['records'] (None where the
    state holds it): the jittered copy ring[head + 15] at 15 frames, the frame before's last segment carried on past it
    later; None when the ages are unknown."""
    ages = ribbon_ages(rec, dt)
    if ages is None:
        return None
    h = rec['ribbon']['head']
    out: list[Any] = []
    for r, age in zip(rec['ribbon']['records'], ages):
        if age is None or not lost_oldest(rec, age):
            out.append(None)
            continue
        b = base64.b64decode(r)
        last, before = (np.array(struct.unpack_from('<3f', b, P_RING + 16 * ((h + i) & (RING - 1)))) for i in (15, 14))
        out.append(tuple(float(x) for x in (last if age < RING else 2 * last - before)))
    return out


def rewind_ribbon(rec: dict[str, Any], view: np.ndarray, dt: float, shift: Any = None, tail: Any = None,
                  oldest: list[Any] | None = None, moved: bool = False) -> dict[str, Any] | None:
    """A ribbon draw's records a frame earlier through the picture's camera `view`: the array's head a slot up, the slot the
    head moved into holding the spawn point again (the spawn fills all 16 slots, so a particle under 16 frames old still
    holds it in ring[head + 15], under 15 with a jitter: lost_oldest), channel 6 stepped back (channel_back), the particles
    born last frame left out (they drew nothing then); None when the frame before cannot be had from the state: the head
    following a point or the old head's
    jitter (flags 0x4000, or 0x10000 under 0x8000: ring[old] moved by a draw of the generator) unless `shift` gives that draw,
    a particle 16 frames old or more (its oldest point overwritten; 15 under a jitter, lost_oldest) unless `oldest` gives
    that point (by the index of rb['records']), or of unknown age, or a head the array's 0x400000
    stopped (held_head) unless `tail` gives the force of the frame before: the head stood at slot 1 then too, so the ring and
    the head are the frame before's but for ring[0], which that step wrote as ring[1] + its own draw of the force (the
    state's ring[0] - ring[1] times `tail`, one ratio for every particle or a list of them by the index of rb['records'],
    within HELD_RATIO; held_fit), and a particle of any age keeps its points; `moved` takes a held-looking array as one
    whose 0x2000 came with the spawn, its head moved to slot 1 by this frame's step (held_head): the plain rewind.  A head
    following a point (0x8000) writes the new head alone (lerp(ring[old], the point)), so the frame before is the others'
    [C code: FUN_0020d8d8, FighterSprites._ring_step]; `shift`: the jitter this frame added to ring[old], one
    (x, y, z) for every particle or a list of them by the index of rb['records'] (each particle draws its own from the
    generator [C: 0102 / 198, three particles, three shifts within the cube, ribbon_fit]).  `drawn` of the result: the
    indices of rb['records'] whose strips it holds, in order."""
    rb = rec['ribbon']
    flags, h = rb['flags'], rb['head']
    held = held_head(flags, h) and not moved
    if (jitter_half(flags) and shift is None) or (held and tail is None):
        return None
    blk = base64.b64decode(rb['block'])
    wrap, bounce = u32(blk, B_WRAP), u32(blk, B_BOUNCE)
    ages = ribbon_ages(rec, dt)
    if ages is None:
        return None
    prev = h if held else (h + 1) & (RING - 1)
    vs = base64.b64decode(rec['records'])
    pairs = RIBBON_SEGS * (rb['k'] + 1) + 2
    out = bytearray()
    drawn = []
    k = 0
    for ri, (r, age) in enumerate(zip(rb['records'], ages)):
        if age is None:
            continue
        b = base64.b64decode(r)
        ch = struct.unpack_from('<16f', b, P_CH)
        mine = vs[k * VERTEX:(k + 2 * pairs) * VERTEX]
        k += 2 * pairs
        if age < 2:
            continue
        point = None                                # the frame before's oldest point when the ring lost it
        if not held and lost_oldest(rec, age):
            point = None if oldest is None else oldest[ri]
            if point is None:
                return None
        ring = [list(struct.unpack_from('<3f', b, P_RING + 16 * i)) for i in range(RING)]
        if held:
            ratio = tail[ri] if isinstance(tail, list) else tail
            last = (h + RING - 1) & (RING - 1)
            ring[last] = [float(np.float32(ring[h][a] + (ring[last][a] - ring[h][a]) * ratio)) for a in range(3)]
        else:
            ring[h] = [float(np.float32(x)) for x in point] if point is not None else ring[(h + RING - 1) & (RING - 1)]
        sh = shift[ri] if isinstance(shift, list) else shift
        if sh is not None:
            ring[prev] = [float(np.float32(ring[prev][a] - sh[a])) for a in range(3)]
        drawn.append(ri)
        hi, lo = ribbon_strip(ring, prev, rb['weights'], view, f32(b, P_HALF))
        b0, _, b1 = struct.unpack_from('<3f', blk, CH_STRIDE * CH_ALPHA)
        a_now = ch[2 * CH_ALPHA]
        a_then = channel_back(a_now, ch[2 * CH_ALPHA + 1], b0, b1, bool(wrap >> CH_ALPHA & 1), bool(bounce >> CH_ALPHA & 1), dt)
        fa = a_then / a_now if a_now else 0.0
        s = arc_length(lo)
        centre = struct.unpack_from('<2f', mine, 0)
        du_v = 2.0 * (centre[1] - f32(mine, VERTEX + 4))          # pair 0's - side: s = 0, v = the cell's top
        ws = bytearray(mine)
        for i in range(pairs):
            for side, pos in ((0, hi[i]), (1, lo[i])):
                o = (2 * i + side) * VERTEX
                struct.pack_into('<3f', ws, o + V_POS, *(float(x) for x in pos))
                struct.pack_into('<f', ws, o + V_COLOUR + 12, f32(mine, o + V_COLOUR + 12) * fa)
            t = 2.0 * math.pi * s[i]
            struct.pack_into('<2f', ws, (2 * i + 1) * VERTEX, centre[0] + du_v * 0.5 * math.sin(t),
                             centre[1] - du_v * 0.5 * math.cos(t))
        out += ws
    return dict(rec, records=b64(bytes(out)), drawn=drawn)


def jitter_half(flags: int) -> float:
    """The half range of the old head's jitter of a ribbon array's flags (0: none)."""
    if flags & F_JITTER:
        return JITTER_HALF
    return JITTER_FINE_HALF if flags & F_FOLLOW and flags & F_JITTER_FINE else 0.0


def ribbon_candidates(rec: dict[str, Any], view: np.ndarray, dt: float) -> list[dict[str, Any]] | None:
    """The frame before of a ribbon draw that the state allows (rewind_ribbon), as a list of one; None when it cannot be
    had, a jittered head among them: each particle's old head moved by its own draw of the generator anywhere in the cube,
    which the picture's strip alone tells (ribbon_fit), and a held head: ring[0] holds the frame before's draw of the force
    (held_fit); for a held-looking array this gives the plain step only (`moved`: its 0x2000 from the spawn, held_head)."""
    rb = rec['ribbon']
    out = rewind_ribbon(rec, view, dt, moved=held_head(rb['flags'], rb['head']))
    return None if out is None else [out]


FIT_STEPS, FIT_STOP, FIT_PROBE, FIT_HALVINGS = 40, 1e-7, 1e-3, 20   # ribbon_fit's Gauss-Newton: steps, the stop (x the half
#   range), the probe (x the half range), the halvings of a step that does not lower the residual
FIT_START = 0.5                                     # the half corners it also starts from (x the half range)


def _drawn_xyz(pts: list[tuple], strip: list[tuple], mode: str = '') -> np.ndarray:
    """projected's frame x / y and GS Z less the strip's at every vertex drawn in both, in their steps (x / y in ftoi4's
    1 / XY_FRACTION, Z in units); `mode` 'centre': x / y less half a step (ftoi4 truncates them: the centre of the
    strip's cell, CELL_CENTRE), 'cell': only how far each lies outside what the strip's value allows (CELL_LO .. CELL_HI)."""
    d = np.array([d for (q, _, _, adc), (x, _, _, padc) in zip(pts, strip) if not adc and not padc and q is not None
                  for d in ((q[0] - x[0]) * XY_FRACTION, (q[1] - x[1]) * XY_FRACTION, q[2] - x[2])], np.float64)
    if mode == 'centre':
        return d - np.tile(CELL_CENTRE, len(d) // 3)
    if mode == 'cell':
        lo, hi = np.tile(CELL_LO, len(d) // 3), np.tile(CELL_HI, len(d) // 3)
        return np.minimum(d - lo, 0.0) + np.maximum(d - hi, 0.0)
    return d


def _descend(resid: Any, x: np.ndarray, probe: float, stop: float) -> tuple[np.ndarray, float]:
    """Gauss-Newton with backtracking on `resid` (parameters -> residual vector) from `x`: differences of `probe` (forward,
    backward where the forward one draws other vertices: a vertex the guard band or the ADC kills), a step that leaves the
    residual larger halved, until a step under `stop` or no difference keeps the vertices; (the parameters, the largest
    residual)."""
    r0 = resid(x)
    for _ in range(FIT_STEPS):
        if not len(r0):
            break
        jac = np.zeros((len(r0), len(x)))
        for a in range(len(x)):
            e = np.zeros(len(x))
            e[a] = probe
            r1 = resid(x + e)
            if len(r1) == len(r0):
                jac[:, a] = (r1 - r0) / probe
                continue
            r1 = resid(x - e)
            if len(r1) != len(r0):
                return x, float(np.abs(r0).max())
            jac[:, a] = (r0 - r1) / probe
        step = np.linalg.lstsq(jac, -r0, rcond=None)[0]
        for _ in range(FIT_HALVINGS):
            r1 = resid(x + step)
            if len(r1) == len(r0) and float(r1 @ r1) <= float(r0 @ r0):
                break
            step = step / 2
        else:
            break
        x, r0 = x + step, r1
        if np.abs(step).max() < stop:
            break
    return x, float(np.abs(r0).max()) if len(r0) else 0.0


def _fit_cells(resid: Any, starts: list[np.ndarray], probe: float, stop: float) -> np.ndarray:
    """The parameters `resid(x, mode)` (_drawn_xyz's modes) fits best: the least squares descents (_descend) on the
    truncated values and on the cells' centres ('centre') from each start, the one of least residual of each, both then
    descended on how far their vertices lie outside the strip's truncation cells ('cell'), the one left least outside.
    The plain least squares centre each vertex on its truncated value, so a vertex can end over a step off where the
    cells hold a solution [C: 0102 / 750, the tail of a lost oldest point 1.26 steps off, inside every cell from the
    centres' start (0, 0, 0); the descent on the centres from the plain fit stalls short of it]."""
    best = [min((_descend(lambda v: resid(v, mode), st, probe, stop) for st in starts), key=lambda r: r[1])[0]
            for mode in ('', 'centre')]
    return min((_descend(lambda v: resid(v, 'cell'), y, probe, stop) for y in best), key=lambda r: r[1])[0]


def ribbon_fit(rec: dict[str, Any], view: np.ndarray, dt: float, header: bytes, vp: np.ndarray, proj: np.ndarray,
               strip: list[tuple]) -> dict[str, Any] | None:
    """The frame before of a jittered ribbon (rewind_ribbon) the picture's strip shows (`strip`: strip_vertices of its chunk
    through `vp` / `proj`, the state's particles first): each drawn particle's jitter fitted alone on its own vertices'
    frame x / y and GS Z in their steps (the depth tells the shift along the view; Gauss-Newton with backtracking from the
    cube's centre and its half corners; its strip moves with ring[old] alone), and with it the oldest point the state lost
    (lost_oldest: from oldest_guess; within the cube of its jittered copy at 15 frames), `shifts` and `oldest` (by the
    index of rb['records']) in the result; None when the rewind cannot be had or a fitted shift leaves the cube.
    [C: 0102 / 750, five particles 4 .. 17 frames old, three of them lost theirs]"""
    j = jitter_half(rec['ribbon']['flags'])
    olds, ages = oldest_guess(rec, dt), ribbon_ages(rec, dt)
    if not j or olds is None or ages is None:
        return None
    base = rewind_ribbon(rec, view, dt, (0.0, 0.0, 0.0), oldest=olds)
    if base is None:
        return None
    shifts: list[Any] = [(0.0, 0.0, 0.0)] * len(rec['ribbon']['records'])
    block = 2 * (RIBBON_SEGS * (rec['ribbon']['k'] + 1) + 2)
    cube = [np.array(c, np.float64) * j * FIT_START for c in itertools.product((-1, 1), repeat=3)]
    for p, ri in enumerate(base['drawn']):
        at = p * block
        old0 = olds[ri]

        def resid(x: np.ndarray, mode: str = '', ri: int = ri, at: int = at, old0: Any = old0) -> np.ndarray:
            o = olds[:ri] + [tuple(x[3:]) if old0 is not None else None] + olds[ri + 1:]
            c = rewind_ribbon(rec, view, dt, shifts[:ri] + [tuple(x[:3])] + shifts[ri + 1:], oldest=o)
            assert c is not None                     # the base's rewind with a shift and every lost point given
            return _drawn_xyz(projected(c, header, vp, proj)[at:at + block], strip[at:at + block], mode)

        # from the centre and the eight half corners (the strip is not linear in the head: a start can stop in a local
        # minimum), the least residual, then into the strip's truncation cells (_fit_cells)
        tail = [] if old0 is None else list(old0)
        starts = [np.array([0.0, 0.0, 0.0] + tail)] + [np.concatenate([c, tail]) for c in cube]
        x = _fit_cells(resid, starts, j * FIT_PROBE, j * FIT_STOP)
        age = ages[ri]                              # known where an oldest point is guessed (oldest_guess)
        if np.abs(x[:3]).max() > j or (old0 is not None and age is not None and age < RING
                                       and np.abs(x[3:] - old0).max() > j):
            return None
        shifts[ri] = tuple(float(v) for v in x[:3])
        if old0 is not None:
            olds[ri] = tuple(float(v) for v in x[3:])
    out = rewind_ribbon(rec, view, dt, shifts, oldest=olds)
    return None if out is None else dict(out, shifts=shifts, oldest=olds)


def held_fit(rec: dict[str, Any], view: np.ndarray, dt: float, header: bytes, vp: np.ndarray, proj: np.ndarray,
             strip: list[tuple]) -> dict[str, Any] | None:
    """The frame before of a held ribbon (held_head; rewind_ribbon's `tail`) the picture's strip shows (`strip` as
    ribbon_fit's): each drawn particle's ratio of the frame before's force to this frame's in ring[0] fitted alone on its
    own vertices (only the strip's tail moves with it) from 1 and HELD_RATIO's ends, `tails` (by the index of
    rb['records']) in the result; None when the head is not held, also jittered (ring[1] moved each frame too), or a
    fitted ratio leaves HELD_RATIO.  [C: 0102 / 759, two ribbons held at slot 1 34 frames on: the strip from slot 1
    equals the picture's to its last segments]"""
    rb = rec['ribbon']
    base = rewind_ribbon(rec, view, dt, tail=1.0)
    if base is None or not held_head(rb['flags'], rb['head']) or jitter_half(rb['flags']):
        return None
    lo, hi = HELD_RATIO
    tails: list[Any] = [1.0] * len(rb['records'])
    block = 2 * (RIBBON_SEGS * (rb['k'] + 1) + 2)
    for p, ri in enumerate(base['drawn']):
        at = p * block

        def resid(t: np.ndarray, mode: str = '', ri: int = ri, at: int = at) -> np.ndarray:
            c = rewind_ribbon(rec, view, dt, tail=tails[:ri] + [float(t[0])] + tails[ri + 1:])
            assert c is not None                     # the base's rewind with every tail given
            return _drawn_xyz(projected(c, header, vp, proj)[at:at + block], strip[at:at + block], mode)

        t = _fit_cells(resid, [np.array([st]) for st in (1.0, lo, hi)], (hi - lo) * FIT_PROBE, (hi - lo) * FIT_STOP)
        if not lo - (hi - lo) * FIT_PROBE <= t[0] <= hi + (hi - lo) * FIT_PROBE:
            return None
        tails[ri] = float(t[0])
    out = rewind_ribbon(rec, view, dt, tail=tails)
    return None if out is None else dict(out, tails=tails)


def natural_spline(pts: Any, steps: int = NATURAL_K) -> np.ndarray:
    """FUN_00215e68 / FUN_002160f0 (WeaponTrail.natural_spline): the natural cubic spline through `pts` (unit spacing), steps + 1 points a
    segment and the last point."""
    p = np.array(pts, np.float64)
    c = len(p)
    d, r = np.zeros(c), np.zeros((c, 3))
    if c >= 3:
        d[1], r[1] = 4.0, (p[2] - p[1]) - (p[1] - p[0])
        for i in range(1, c - 2):
            r[i + 1] = ((p[i + 2] - p[i + 1]) - (p[i + 1] - p[i])) - r[i] / d[i]
            d[i + 1] = 4.0 - 1.0 / d[i]
        for i in range(c - 2, 0, -1):
            r[i] = (r[i] - r[i + 1]) / d[i]
    out = []
    for i in range(c - 1):
        for q in range(steps + 1):
            t = q / (steps + 1)
            out.append(p[i] + ((p[i + 1] - p[i]) - (2.0 * r[i] + r[i + 1])) * t + r[i] * (3.0 * t * t) + (r[i + 1] - r[i]) * t ** 3)
    return np.array(out + [p[-1]])


def trail_band(tr: dict[str, Any], head: int, n: int) -> tuple[np.ndarray, np.ndarray]:
    """FUN_00219020 / FUN_002190e0 + FUN_00215cc0 (WeaponTrail.build) in single precision truncated: (centre
    B, rim A) of `n` points from ring slot `head`: rim A the tips [h, h, h + 1 .. h + n - 1, h + n - 1], centre B the same of
    lerp(tip, base, 1 - (k / (n + 1))^3).  A natural trail (flags 1, command 1024): `natural_spline` through the tips h .. h + n - 1 and
    through lerp(tip, base, 1 - (k / (n - 1))^3)."""
    natural = bool(tr.get('flags', 0) & TRAIL_NATURAL)
    m = n if natural else n + 2
    tips, mids = [], []
    for k in range(m):
        r = (head + (k if natural else min(max(k - 1, 0), n - 1))) & (RING - 1)
        t = k / (m - 1)
        f = _trunc(1.0 - float(_trunc(float(_trunc(t * t)) * t)))
        tip, bs = tr['tips'][r], tr['bases'][r]
        tips.append(tip)
        mids.append([_trunc(float(tip[a]) + float(_trunc(float(_trunc(bs[a] - tip[a])) * float(f)))) for a in range(3)])
    if natural:
        return natural_spline(mids), natural_spline(tips)
    return (np.array(bspline32(mids, n - 1, tr['weights']), np.float64),
            np.array(bspline32(tips, n - 1, tr['weights']), np.float64))


def trail_ribbon(tr: dict[str, Any], head: int, n: int, view: np.ndarray,
                 curve: Sequence[Any] | None = None) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """FUN_00216970's curve + FUN_00217548 (WeaponTrail.build / ribbon_sides, modes 2 / 3) in single precision truncated:
    (side B, side A, the curve) in the camera frame of `view`'s rows: the tips' B-spline as trail_band's rim, each point
    into the camera frame, the half width ramping from 0 by w / k over the k leading points whose arc length is below
    RIBBON_LEAD, then down by w / (c - k - 1); each step turned a quarter turn about z ((x, y) -> (-y, x)), normalised unless
    shorter than NORM_MIN, times the width; an inner point the average of its two steps' sides; B = p + e, A = p - e.
    `curve`: the world points in place of the tips' B-spline (trail_curve)."""
    if curve is None:
        tips = [tr['tips'][(head + min(max(k - 1, 0), n - 1)) & (RING - 1)] for k in range(n + 2)]
        curve = bspline32(tips, n - 1, tr['weights'])
    p = []
    for q in curve:
        acc = [_trunc(float(q[0]) * float(view[0][a])) for a in range(3)]
        for i in (1, 2):
            acc = _madd(acc, q[i], view[i])
        p.append([_trunc(float(acc[a]) + float(view[3][a])) for a in range(3)])
    c = len(p)
    s = arc_length(np.array(p, np.float64))
    lead = int(np.count_nonzero(s < RIBBON_LEAD))
    w = float(np.float32(tr['width']))
    up, down = w / max(lead, 1), w / max(c - lead - 1, 1)
    cs = np.array(p, np.float32)
    a, b = cs.copy(), cs.copy()
    cur = 0.0
    for i in range(c - 1):
        d = [_trunc(float(p[i + 1][k]) - float(p[i][k])) for k in range(3)]
        d = [-d[1], d[0], d[2]]
        ln = math.sqrt(sum(float(x) * float(x) for x in d))
        if ln >= NORM_MIN:
            d = [_trunc(float(x) / ln) for x in d]
        e = np.array([_trunc(float(x) * cur) for x in d], np.float32)
        cur += up if i < lead else -down
        if i == 0:
            a[0], b[0] = cs[0] - e, cs[0] + e
        else:
            a[i] = (a[i] + (cs[i] - e)) * np.float32(0.5)
            b[i] = (b[i] + (cs[i] + e)) * np.float32(0.5)
        e = np.array([_trunc(float(x) * cur) for x in d], np.float32)
        a[i + 1], b[i + 1] = cs[i + 1] - e, cs[i + 1] + e
    return b.astype(np.float64), a.astype(np.float64), cs.astype(np.float64)


def trail_start(tr: dict[str, Any], dt: float) -> float:
    """The time a trail's last step began with: the step took dt off, but not off a held trail's (flags 0x10, the eye ribbons)."""
    return tr['time'] + (0.0 if tr['flags'] & TRAIL_HOLD else dt)


def trail_kept(tr: dict[str, Any], dt: float) -> bool:
    """A frozen trail (flags 8) whose time had run out when this frame's step began (time + dt <= 0): the master keeps
    its band and head while the sampler goes on (FUN_00216e58), so its band is not the rings' (a ribbon is rebuilt all
    the same, rewind_trail)."""
    return bool(tr['flags'] & TRAIL_FROZEN) and trail_start(tr, dt) <= 0


def trail_overwritten(tr: dict[str, Any], dt: float) -> bool:
    """A frozen trail whose sampler has gone on for so long that its ring no longer holds all of the trail's points."""
    return trail_kept(tr, dt) and round(-tr['time'] / dt) > RING - tr['n']


def trail_curve(rec: dict[str, Any], view: np.ndarray) -> np.ndarray:
    """The curve of a ribbon's record in the world: half way between the sides, out of the camera frame of `view`'s rows
    (the record's own, the newest's)."""
    vs = base64.b64decode(rec['records'])
    p = np.array([struct.unpack_from('<3f', vs, o + V_POS) for o in range(0, len(vs), VERTEX)], np.float64).reshape(-1, 2, 3).mean(1)
    return (p - view[3, :3]) @ np.linalg.inv(view[:3, :3])


def rewind_trail(rec: dict[str, Any], dt: float, view: np.ndarray | None = None,
                 n_then: int | None = None, now: np.ndarray | None = None) -> dict[str, Any] | None:
    """A weapon trail's draw a frame earlier (FUN_00216e58 undone): the master's head a ring slot up (the sampler's ring of 16
    still holds every point the frame before drew), its point count before this frame's step (one toward the points while
    the time was above 0, else 2 more) and the alpha it drew with (the fade taken off again when the time had run out), the
    band rebuilt (trail_band) with the colours of the record's head and tail pairs; an empty draw when that count was under
    3.  A frozen trail (flags 8) whose time had run out already keeps its band and its head while the sampler goes on: only
    its alpha is undone.  A ribbon (modes 2 / 3, trail_ribbon) is rebuilt every frame in the camera of `view`'s rows (the
    picture's), its frozen curve too.  None when the frame before cannot be had: a natural-spline ribbon (flags 1, no state), a
    point count already at the points while the time ran (one less, the same or one more: the master counts no updates
    and n carries over a restart) unless `n_then` picks one (trail_candidates), none left, a running trail whose
    sampler's head is not the master's, or a ribbon without `view`.  A frozen ribbon whose ring is written over
    (trail_overwritten) takes its curve from the record, made in the camera of `now`'s rows (None without them)."""
    tr = rec['trail']
    n: int = tr['n']
    flags, head = tr['flags'], tr['head']
    start = trail_start(tr, dt)
    kept = trail_kept(tr, dt)
    if flags & TRAIL_NATURAL and tr.get('ribbon') or (not kept and tr['sampler_head'] != head):
        return None
    vs = base64.b64decode(rec['records'])
    shown = tr['alpha'] - tr['fade'] if tr['time'] <= 0 else tr['alpha']
    then_shown = shown - tr['fade'] if start <= 0 else shown
    if kept:                                        # no rebuild: the same band, the alpha before
        n_then, head_then = n, head
    elif start > 0:
        if n != tr['points']:
            n_then = n - 1 if n < tr['points'] else n + 1
        elif n_then is None:
            return None
        head_then = (head + 1) & (RING - 1)
    else:
        if n < 1:
            return None
        n_then, head_then = n + 2, (head + 1) & (RING - 1)
    if n_then < TRAIL_MIN or len(vs) < 4 * VERTEX:
        return dict(rec, records='')
    fa = then_shown / shown if shown else 0.0
    if kept and not tr.get('ribbon'):
        out = bytearray(vs)
        for v in range(len(vs) // VERTEX):
            struct.pack_into('<f', out, v * VERTEX + V_COLOUR + 12, f32(vs, v * VERTEX + V_COLOUR + 12) * fa)
        return dict(rec, records=b64(bytes(out)))
    if tr.get('ribbon'):
        if view is None:
            return None
        gone = trail_overwritten(tr, dt)
        if gone and now is None:
            return None
        centre, rim, curve = trail_ribbon(tr, head_then, n_then, view, trail_curve(rec, now) if gone and now is not None else None)
    else:
        centre, rim = trail_band(tr, head_then, n_then)
        curve = rim
    c = len(rim)
    ends = [[np.array(struct.unpack_from('<4f', vs, (2 * p + side) * VERTEX + V_COLOUR)) for side in (0, 1)]
            for p in (0, len(vs) // VERTEX // 2 - 1)]
    mid_uv = struct.unpack_from('<2f', vs, 0)
    du = 2.0 * (mid_uv[1] - f32(vs, VERTEX + 4))      # pair 0's rim: s = 0, v = the cell's top
    s = arc_length(curve)
    out = bytearray()
    for i in range(c):
        f = i / max(c - 1, 1)
        for side, p in ((0, centre[i]), (1, rim[i])):
            v = bytearray(vs[side * VERTEX:(side + 1) * VERTEX])
            if i:
                struct.pack_into('<I', v, V_ADC, 0)
            struct.pack_into('<3f', v, V_POS, *p)
            col = ends[0][side] + (ends[1][side] - ends[0][side]) * f
            struct.pack_into('<4f', v, V_COLOUR, *col[:3], col[3] * fa)
            if side:
                t = 2.0 * math.pi * s[i]
                struct.pack_into('<2f', v, 0, mid_uv[0] + du * 0.5 * math.sin(t), mid_uv[1] - du * 0.5 * math.cos(t))
            out += v
    return dict(rec, records=b64(bytes(out)))


def trail_candidates(rec: dict[str, Any], dt: float, view: np.ndarray | None = None,
                     now: np.ndarray | None = None) -> list[dict[str, Any]] | None:
    """Every frame before of a weapon trail's draw that the state allows (rewind_trail): one, or for a trail at its full count
    while its time ran the bands of one point less, as many and one more (up to TRAIL_POINTS_MAX); None when none can be
    had."""
    tr = rec['trail']
    kept = trail_kept(tr, dt)
    if not kept and trail_start(tr, dt) > 0 and tr['n'] == tr['points']:
        ns = [k for k in (tr['points'] - 1, tr['points'], tr['points'] + 1) if 0 <= k <= TRAIL_POINTS_MAX]
        out = [rewind_trail(rec, dt, view, k) for k in ns]
    else:
        out = [rewind_trail(rec, dt, view, now=now)]
    got = [o for o in out if o is not None]
    return got if len(got) == len(out) else None


def _texture(packs: dict[str, Pack], t: list[Any] | None) -> np.ndarray | None:
    """The image of a [pack, sprite id, palette] (palette 0 when the sprite has fewer), None when the pack lacks it."""
    if t is None or t[1] not in packs.get(t[0], {}):
        return None
    pal = packs[t[0]][t[1]]
    return pal[t[2]] if 0 <= t[2] < len(pal) else pal[0]


def picture(data: dict[str, Any], packs: dict[str, Pack], depth: np.ndarray | None = None,
            back: bool = False) -> tuple[np.ndarray, np.ndarray, dict[str, int]]:
    """(the added RGB of the additive draws, the most each pixel moves (8-bit levels), counts) of a state's `draws` in its
    frame (FRAME), through the effects' camera (`fx_camera`); `packs` the effect sets' sprites (load_packs), a missing one
    untextured; `depth` the fighters' w (load_depth): the effects behind them are not drawn; `back`: the picture's frame,
    its own packets (`picture`, picture_strips) in place of the records, `lost` counting the triangles written over since
    (_packet_strip)."""
    cam = data.get('fx_camera') or data
    view, proj = _rows(cam['view']), _rows(cam['proj'])
    if depth is not None:   # the fighters' Z through the same projection's depth terms (the effects' and theirs are one)
        depth = np.where(np.isinf(depth), -np.inf, proj[2][2] + proj[3][2] / np.maximum(depth, NEAR))
    tg = Target(np.zeros((FRAME[1], FRAME[0], 3), np.float64), np.zeros((FRAME[1], FRAME[0]), np.float64), depth)
    vp = view @ proj
    ctx = base64.b64decode(data['ctx'])
    focal = (f32(ctx, CTX_FOCAL), f32(ctx, CTX_ASPECT), f32(ctx, CTX_ASPECT + 4))
    counts = dict(triangles=0, sprites=0, untextured=0, torn=0, packets=0, lost=0)
    draws = data.get('draws', {})
    if back:
        if draws.get('tasks') and 'picture' not in draws:
            raise ValueError('the picture frame\'s packets are missing (draw_records.picture_strips)')
        for st in draws.get('picture', []):
            tex = _texture(packs, st['texture'])
            counts['untextured'] += tex is None and st['texture'] != FRAME_COPY
            counts['torn'] += bool(st.get('torn'))
            n, lost = _packet_strip(st, tex, tg)
            counts['triangles'] += n
            counts['lost'] += lost
            counts['sprites'] += bool(st.get('sprite') and n)
            counts['packets'] += 1
        return tg.add, tg.change, counts
    for rec in draws.get('tasks', []):
        header = base64.b64decode(rec['header'])
        tex = _texture(packs, rec.get('texture'))
        counts['untextured'] += tex is None and rec.get('texture') != FRAME_COPY
        if rec['type'] == 9:
            counts['triangles'] += _triangles(rec, header, tex, vp, proj, tg)
        else:
            counts['sprites'] += _sprites(rec, header, tex, vp, proj, focal, tg)
    return tg.add, tg.change, counts
