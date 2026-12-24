#!/usr/bin/env python3
"""The sound chip in a PCSX2x6 save state: the reverb's network, its volume and the voices' levels against the port's rules
(docs/05-rendering-audio-ui.md 5.1 "The voices").

    python3 -I tools/spu_state.py work/captures/states_stages/s0428_300.p2s ...

A state (`*.p2s`, a zip) holds the SPU2 as `SPU2.bin`: 2 MB of its memory, then the emulator's two cores, and the EE's memory as
`eeMemory.bin`, with the sound engine's 48 voices (B03 0x552578).  For each state it prints
* the reverb's place in its work area and how far the newest frames of its lines are off the network of engine/hall_reverb.gd (`network`):
  every line keeps its frames only as long as they are read, so the newest three of each are the ones whose sources still stand;
* the effect volume of core 0 against the volume table's (`effect_volume`, VoiceMix.effect_gain);
* the sounding voices whose left / right words equal the entry's level x the request's x the buses' at its pan (`voices`,
  VoiceMix.channels / surround_pan), the ones off only by a bus that moved in that frame, and the rest.
"""
from __future__ import annotations

import logging
import math
import struct
import sys
import zipfile
from typing import Any

import numpy as np

log = logging.getLogger('spu_state')

# SPU2.bin of PCSX2x6 v0.2.22
MEMORY = 0x10004                          # the chip's memory, 0x100000 words of 16 bits
CORE_SIZE = 0x1fc0
EFFECT_VOLUME = 0x2101e4                  # core 0: left, right (s32)
REGISTERS = 0x211af0                      # core 0's reverb registers: s16 input volumes, then `UNITS` / volumes
AREA = 0x211f60                           # core 0's work area: first and last word
# the preset "Hall" in frames (engine/hall_reverb.gd PRESET x 4)
APF = (0x694, 0x4e4)
SAME, DIFF = (0x56e8, 0x46ec), (0x3700, 0x2704)               # where the left / right lines are written ...
SAME_FROM, DIFF_FROM = (0x4700, 0x370c), (0x1704, 0x2708)     # ... and what feeds them back: its own side, the other one
COMBS = ((0x5308, 0x46f0, 0x2f10, 0x2800), (0x42f4, 0x3704, 0x1f04, 0x1b34))
APF_AT = ((0x1700, 0x9d0), (0x1068, 0x4e8))
V_IIR, V_WALL = 0x6000 / 0x8000, -0x4000 / 0x8000
V_COMBS = (0x5000 / 0x8000, 0x4c00 / 0x8000, -0x4800 / 0x8000, -0x4400 / 0x8000)
V_APF = (0x6000 / 0x8000, 0x5c00 / 0x8000)
SIZE = 0x56f0                             # the work area's frames
NEWEST = 3
# the EE's side (B03)
VOICES, VOICE_SIZE, LIVE = 0x552578, 0x6c, 0x4e4960
BUSES, BUS_SIZE = 0x550908, 0x20
OUTPUT_MODE = 0x556ef0                    # 2: surround
CURVE = 0x4af418                          # the volume table, from the top level down
SURROUND = 2
PAN_TOP = 16383


def read(path: str) -> tuple[bytes, bytes]:
    """(SPU2.bin, eeMemory.bin) of a state."""
    with zipfile.ZipFile(path) as z:
        return z.read('SPU2.bin'), z.read('eeMemory.bin')


def area(spu: bytes) -> np.ndarray:
    """Core 0's reverb work area, in words."""
    first, last = struct.unpack_from('<2I', spu, AREA)
    return np.frombuffer(spu, '<i2', last - first + 1, MEMORY + 2 * first).astype(float)


def network(words: np.ndarray) -> tuple[int, float]:
    """(place, off): the place of the newest frame in the work area and the largest difference of the NEWEST newest frames of all
    lines from the ones the network gives them, in words.  The inputs are not in the area: the two one-pole lines of a side,
    which take the same one, are compared by their difference."""
    n = len(words)
    at = np.arange(n)

    def line(where: int) -> np.ndarray:
        return words[(at + where) % n]
    worst = np.zeros(n)
    for back in range(NEWEST):
        for side in (0, 1):
            comb = sum(v * line(c - back) for v, c in zip(V_COMBS, COMBS[side]))
            one, two = (a - back for a in APF_AT[side])
            old1, old2 = line(one - APF[0]), line(two - APF[1])
            off = [line(one) - (comb - V_APF[0] * old1), line(two) - (line(one) * V_APF[0] + old1 - V_APF[1] * old2)]
            same, diff = SAME[side] - back, DIFF[side] - back
            off.append(line(same) - line(diff) - V_IIR * V_WALL * (line(SAME_FROM[side] - back) - line(DIFF_FROM[side] - back))
                       - (1 - V_IIR) * (line(same - 1) - line(diff - 1)))
            for o in off:
                worst = np.maximum(worst, np.abs(o))
    place = int(np.argmin(worst))
    return place, float(worst[place])


def effect_volume(spu: bytes, ee: bytes) -> tuple[int, int]:
    """(register, wanted): core 0's effect volume and the volume table's for the bus 1's level (FUN_00358788)."""
    level = struct.unpack_from('<f', ee, BUSES + BUS_SIZE + 4)[0]
    byte = ee[CURVE + 255 - int(level * 255)]
    return struct.unpack_from('<i', spu, EFFECT_VOLUME)[0], int(sine(64) * 0x7fff * (byte / 255) / PAN_TOP)


def sine(i: int) -> int:
    """FUN_003580c0's table."""
    return int(PAN_TOP * math.sin(math.pi / 2 * (i if i < 64 else i - 1) / 126))


def wrap(pan: int) -> int:
    """FUN_00358b80."""
    p = int(math.fmod(pan, 255))
    return p - 254 if p > 127 else p + 254 if p < -127 else p


def surround(p: int) -> int:
    """FUN_00358870 on a wrapped pan."""
    if -14 <= p < 42:
        x0, x1, y0, y1 = -14, 42, -41, 0
    elif 42 <= p < 86:
        x0, x1, y0, y1 = 42, 85, 0, 127
    elif -113 <= p < -13:
        x0, x1, y0, y1 = -113, -14, -86, -41
    else:
        x0, x1, y0, y1 = 85, 141, 127, 168
        p += 254 if p < 0 else 0
    y = int(((y1 - y0) * p + x1 * y0 - x0 * y1) / (x1 - x0))
    return y - 254 if y > 127 else y


def voices(ee: bytes) -> list[dict[str, Any]]:
    """The sounding voices: `got` their left / right words, `want` the rules', `direct` the entry's pan bit."""
    def u(fmt: str, at: int) -> Any:
        return struct.unpack_from('<' + fmt, ee, at)[0]

    def bus(b: int) -> float:
        gain = 1.0
        while b >= 0:
            gain *= u('f', BUSES + b * BUS_SIZE + 4)
            b = u('h', u('I', BUSES + b * BUS_SIZE) + 4)
        return gain
    out = []
    live, mode = u('Q', LIVE), u('h', OUTPUT_MODE)
    for v in range(48):
        a = VOICES + v * VOICE_SIZE
        if not live >> v & 1 or ee[a + 1] == 0:
            continue
        send = ee[a + 7] / 127 if u('h', a + 0x24) != -1 else 1.0
        gain = u('f', a + 0x18) * u('f', a + 0x58) * u('f', a + 0xc) * send * bus(ee[a + 5])
        direct = ee[a + 0xa] != 0
        pan = wrap(u('h', a + 0x2c))
        if mode == SURROUND and not direct:
            pan = surround(pan)
        left, right = sine(127 - abs(pan)) * (-1 if pan < 0 else 1), sine(abs(pan))
        if u('i', a + 0x3c):
            left, right = -left, -right
        out.append(dict(voice=v, group=ee[a + 3], bus=ee[a + 5], direct=direct, pan=u('h', a + 0x2c),
                        got=(u('h', a + 0x40), u('h', a + 0x42)), want=(int(left * gain), int(right * gain))))
    return out


def verdict(v: dict[str, Any], near: int = 2, moved: float = 0.05) -> str:
    """'equal', 'moved' (both channels off by the same share: a bus that moved in the frame) or 'off'."""
    (gl, gr), (wl, wr) = v['got'], v['want']
    if abs(gl - wl) <= near and abs(gr - wr) <= near:
        return 'equal'
    share = math.hypot(gl, gr) / max(math.hypot(wl, wr), 1.0)
    if abs(share - 1) < moved and abs(gl - wl * share) <= near and abs(gr - wr * share) <= near:
        return 'moved'
    return 'off'


def main(paths: list[str]) -> int:
    if not paths:
        print(__doc__)
        return 2
    logging.basicConfig(level=logging.INFO, format='%(message)s')
    bad = 0
    for p in paths:
        spu, ee = read(p)
        place, off = network(area(spu))
        got, want = effect_volume(spu, ee)
        kinds = [verdict(v) for v in voices(ee)]
        bad += off > 4 or got != want or 'off' in kinds
        log.info('%s: reverb at %#x, %.1f off; effect volume %#x (%#x); voices: %s', p, place, off, got, want,
                 ', '.join('%d %s' % (kinds.count(k), k) for k in ('equal', 'moved', 'off')))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
