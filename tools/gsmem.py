#!/usr/bin/env python3
"""Minimal PS2 GS local-memory emulator (4 MiB) for texture work.

Supports: PSMCT32 host->local writes, PSMCT32/PSMCT16/PSMT8/PSMT4 reads, CSM1 CLUT reads.
Address tables follow the GS manual / PCSX2. Verified by bijection self-test (python3 -I gsmem.py).
"""
import numpy as np

BLOCK32 = np.array([[0,1,4,5,16,17,20,21],[2,3,6,7,18,19,22,23],
                    [8,9,12,13,24,25,28,29],[10,11,14,15,26,27,30,31]])      # [by][bx] pages of 8x4 blocks
BLOCK16 = np.array([[0,2,8,10],[1,3,9,11],[4,6,12,14],[5,7,13,15],
                    [16,18,24,26],[17,19,25,27],[20,22,28,30],[21,23,29,31]])  # [by][bx] 4x8 blocks
BLOCK8 = BLOCK32
BLOCK4 = BLOCK16
COL32 = np.array([[0,1,4,5,8,9,12,13],[2,3,6,7,10,11,14,15],
                  [16,17,20,21,24,25,28,29],[18,19,22,23,26,27,30,31],
                  [32,33,36,37,40,41,44,45],[34,35,38,39,42,43,46,47],
                  [48,49,52,53,56,57,60,61],[50,51,54,55,58,59,62,63]])      # [y][x] 8x8 block -> word
COL16 = np.array([[2*COL32[y, x & 7] + (x >> 3) for x in range(16)] for y in range(8)])  # [y][x] 16x8 block -> halfword
F0 = [0,4,16,20,32,36,48,52]

def _col8(x, y):      # x 0..15, y 0..15 -> byte offset in 256-byte block
    c, r = y >> 2, y & 3
    rot = (r >> 1) ^ (c & 1)
    x8 = ((x & 7) + 4) & 7 if rot else (x & 7)
    return F0[x8] + 8*(r & 1) + (r >> 1) + 2*(x >> 3) + 64*c

def _col4(x, y):      # x 0..31, y 0..15 -> nibble offset in block
    c, r = y >> 2, y & 3
    rot = (r >> 1) ^ (c & 1)
    x8 = ((x & 7) + 4) & 7 if rot else (x & 7)
    return 2*F0[x8] + 16*(r & 1) + (r >> 1) + 2*(x >> 3) + 128*c

COL8 = np.array([[_col8(x, y) for x in range(16)] for y in range(16)])
COL4 = np.array([[_col4(x, y) for x in range(32)] for y in range(16)])

def _word_addr32(x, y, dbp, dbw):
    """x,y numpy int arrays -> word address (32-bit words) for PSMCT32."""
    page = (y >> 5) * dbw + (x >> 6)
    blk = BLOCK32[(y >> 3) & 3, (x >> 3) & 7]
    return dbp*64 + page*2048 + blk*64 + COL32[y & 7, x & 7]

class GSMem:
    def __init__(self):
        self.w = np.zeros(1024*1024, dtype=np.uint32)   # 4 MiB as words

    def write32(self, dbp, dbw, dsax, dsay, rrw, rrh, data):
        n = rrw*rrh
        px = np.frombuffer(data[:n*4], dtype='<u4')
        if len(px) < n:
            px = np.concatenate([px, np.zeros(n-len(px), dtype='<u4')])
        ys, xs = np.divmod(np.arange(n), rrw)
        a = _word_addr32(xs+dsax, ys+dsay, dbp, max(dbw, 1))
        self.w[a % len(self.w)] = px

    def read32(self, dbp, dbw, w, h):
        ys, xs = np.mgrid[0:h, 0:w]
        a = _word_addr32(xs, ys, dbp, max(dbw, 1))
        return self.w[a % len(self.w)]

    def read16(self, dbp, dbw, w, h):
        """PSMCT16 (pages of 64 x 64, blocks of 16 x 8) -> (h, w) uint16: R bits 0..4, G 5..9, B 10..14, A bit 15."""
        ys, xs = np.mgrid[0:h, 0:w]
        page = (ys >> 6) * max(dbw, 1) + (xs >> 6)
        blk = BLOCK16[(ys >> 3) & 7, (xs >> 4) & 3]
        a = dbp*128 + page*4096 + blk*128 + COL16[ys & 7, xs & 15]               # halfword address
        h16 = self.w.view(np.uint16)
        return h16[a % len(h16)]

    @staticmethod
    def _addr8(xs, ys, tbp, tbw):
        page = (ys >> 6) * max(tbw >> 1, 1) + (xs >> 7)   # TBW counts 64-px units; T8 page is 128 px wide
        blk = BLOCK8[(ys >> 4) & 3, (xs >> 4) & 7]
        return tbp*256 + page*8192 + blk*256 + COL8[ys & 15, xs & 15]      # byte address

    @staticmethod
    def _addr4(xs, ys, tbp, tbw):
        page = (ys >> 7) * max(tbw >> 1, 1) + (xs >> 7)
        blk = BLOCK4[(ys >> 4) & 7, (xs >> 5) & 3]
        return tbp*512 + page*16384 + blk*512 + COL4[ys & 15, xs & 31]     # nibble address

    def read8(self, tbp, tbw, w, h):
        ys, xs = np.mgrid[0:h, 0:w]
        b = self.w.view(np.uint8)
        return b[self._addr8(xs, ys, tbp, tbw) % len(b)]

    def read4(self, tbp, tbw, w, h):
        ys, xs = np.mgrid[0:h, 0:w]
        na = self._addr4(xs, ys, tbp, tbw)
        b = self.w.view(np.uint8)
        v = b[(na >> 1) % len(b)]
        return np.where(na & 1, v >> 4, v & 15).astype(np.uint8)

    def write8(self, dbp, dbw, dsax, dsay, rrw, rrh, data):
        n = rrw*rrh
        px = np.frombuffer(data[:n], dtype=np.uint8)
        ys, xs = np.divmod(np.arange(len(px)), rrw)
        b = self.w.view(np.uint8)
        b[self._addr8(xs+dsax, ys+dsay, dbp, dbw) % len(b)] = px

    def write4(self, dbp, dbw, dsax, dsay, rrw, rrh, data):
        n = rrw*rrh
        raw = np.frombuffer(data[:(n+1)//2], dtype=np.uint8)
        px = np.empty(len(raw)*2, dtype=np.uint8); px[0::2] = raw & 15; px[1::2] = raw >> 4
        px = px[:n]
        ys, xs = np.divmod(np.arange(len(px)), rrw)
        na = self._addr4(xs+dsax, ys+dsay, dbp, dbw)
        b = self.w.view(np.uint8)
        bi = (na >> 1) % len(b)
        old = b[bi]
        lo = (na & 1) == 0
        # nibble writes may collide on a byte only for different pixels; apply sequentially per parity
        b[bi[lo]] = (b[bi[lo]] & 0xf0) | px[lo]
        b[bi[~lo]] = (b[bi[~lo]] & 0x0f) | (px[~lo] << 4)

    def write_hi(self, psm, dbp, dbw, dsax, dsay, rrw, rrh, data):
        """PSMT8H / PSMT4HL / PSMT4HH: indices live in the upper bits of 32-bit CT32 words."""
        n = rrw*rrh
        if psm == 0x1b:
            px = np.frombuffer(data[:n], dtype=np.uint8).astype(np.uint32); shift, mask = 24, 0xff
        else:
            raw = np.frombuffer(data[:(n+1)//2], dtype=np.uint8)
            px = np.empty(len(raw)*2, dtype=np.uint8); px[0::2] = raw & 15; px[1::2] = raw >> 4
            px = px[:n].astype(np.uint32); shift, mask = (24 if psm == 0x24 else 28), 0xf
        ys, xs = np.divmod(np.arange(len(px)), rrw)
        a = _word_addr32(xs+dsax, ys+dsay, dbp, max(dbw, 1)) % len(self.w)
        self.w[a] = (self.w[a] & np.uint32(~(mask << shift) & 0xffffffff)) | (px << shift)

    def write(self, psm, *args):
        if psm in (0x1b, 0x24, 0x2c): return self.write_hi(psm, *args)
        {0: self.write32, 0x13: self.write8, 0x14: self.write4}[psm](*args)

    def clut(self, cbp, ncolors, csa=0):
        """CSM1, PSMCT32 palette -> (ncolors,4) uint8 RGBA (alpha as GS 0..0x80).

        The CLUT is stored as a CT32 image (buffer width 1 = 64 px): 16x16 px for 256 entries, 8x2 px for 16.
        Entry i is the raster pixel (x = i % W, y = i // W) read through normal CT32 addressing; for 256-entry
        palettes the entry index has bits 3 and 4 swapped (CSM1 swizzle). Empirically verified (smoothness test,
        see docs/formats/root-a2.md); the older 'linear word' model produced colour noise."""
        if ncolors == 256:
            px = self.read32(cbp, 1, 16, 16).reshape(-1)
            i = np.arange(256)
            sw = (i & 0xe7) | ((i & 8) << 1) | ((i & 0x10) >> 1)
            return px[sw].view(np.uint8).reshape(-1, 4)
        px = self.read32(cbp, 1, 16, 16 if csa else 2)[:2, :8].reshape(-1) if csa == 0 else \
            self.read32(cbp, 1, 16, 16).reshape(-1)[csa*16:csa*16+16]
        return px.view(np.uint8).reshape(-1, 4)

def _selftest():
    s = set(BLOCK32.flatten()); assert s == set(range(32))
    assert set(BLOCK16.flatten()) == set(range(32))
    assert set(COL32.flatten()) == set(range(64))
    assert set(COL16.flatten()) == set(range(128))
    # PCSX2 columnTable16 rows 0 and 3
    assert list(COL16[0]) == [0,2,8,10,16,18,24,26,1,3,9,11,17,19,25,27]
    assert list(COL16[3]) == [36,38,44,46,52,54,60,62,37,39,45,47,53,55,61,63]
    assert set(COL8.flatten()) == set(range(256))
    assert set(COL4.flatten()) == set(range(512))
    # recalled reference rows (PCSX2 columnTable8 row 2/5 and columnTable4 row 2)
    assert list(COL8[2,:8]) == [33,37,49,53,1,5,17,21]
    assert list(COL8[4,:8]) == [96,100,112,116,64,68,80,84]
    assert list(COL4[0,:8]) == [0,8,32,40,64,72,96,104]
    assert list(COL4[2,:8]) == [65,73,97,105,1,9,33,41]
    print('gsmem self-test OK')

if __name__ == '__main__':
    _selftest()
