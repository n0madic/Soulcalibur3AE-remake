#!/usr/bin/env python3
"""Tests for pad_script.py: the assembler against words of the B03 image, the stub run on a small interpreter, the scenario
parser and the region image.

    python3 -I tools/test_pad_script.py
"""
import json
import os
import struct
import sys
import tempfile
import unittest
from typing import Any

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import motion_capture as M  # noqa: E402
import pad_script as P  # noqa: E402

B = P.B03
FIGHTER = 0x3dd380
HISTORY = 0x452740
RETURN = 0x237a38


class Machine:
    """Just enough of the R5900 to run the stub: 32-bit words, branch delay slots, a sparse little-endian memory."""

    def __init__(self, mem):
        self.mem, self.r = mem, [0] * 32

    def load(self, a, n, signed=False):
        v = int.from_bytes(bytes(self.mem.get(a + i, 0) for i in range(n)), 'little', signed=signed)
        return v & 0xffffffff

    def store(self, a, v):
        for i in range(4):
            self.mem[a + i] = v >> 8 * i & 0xff

    def run(self, pc, stop, limit=8000):
        """Execute from pc until a jump leaves the region; -> the target (the delay slot ran)."""
        r, nxt = self.r, None
        for _ in range(limit):
            w = self.load(pc, 4)
            op, rs, rt, rd = w >> 26, w >> 21 & 31, w >> 16 & 31, w >> 11 & 31
            imm, simm = w & 0xffff, (w & 0xffff) - ((w & 0x8000) << 1)
            target = None
            if op == 0:
                fn = w & 63
                if fn == 0x00:
                    r[rd] = r[rt] << (w >> 6 & 31) & 0xffffffff
                elif fn == 0x21:
                    r[rd] = (r[rs] + r[rt]) & 0xffffffff
                elif fn == 0x2b:
                    r[rd] = int(r[rs] < r[rt])
                elif fn == 0x08:
                    target = r[rs]
                else:
                    raise AssertionError('special %#x' % fn)
            elif op in (2, 3):
                target = (pc + 4) & 0xf0000000 | (w & 0x3ffffff) << 2
                if op == 3:
                    r[31] = pc + 8
            elif op in (4, 5):
                if (r[rs] == r[rt]) == (op == 4):
                    target = pc + 4 + (simm << 2)
            elif op == 0x09:
                r[rt] = (r[rs] + simm) & 0xffffffff
            elif op == 0x0b:
                r[rt] = int(r[rs] < simm & 0xffffffff)
            elif op == 0x0c:
                r[rt] = r[rs] & imm
            elif op == 0x0d:
                r[rt] = r[rs] | imm
            elif op == 0x0e:
                r[rt] = r[rs] ^ imm
            elif op == 0x0f:
                r[rt] = imm << 16
            elif op == 0x20:
                r[rt] = self.load((r[rs] + simm) & 0xffffffff, 1, True)
            elif op == 0x23:
                r[rt] = self.load((r[rs] + simm) & 0xffffffff, 4)
            elif op == 0x25:
                r[rt] = self.load((r[rs] + simm) & 0xffffffff, 2)
            elif op == 0x2b:
                self.store((r[rs] + simm) & 0xffffffff, r[rt])
            else:
                raise AssertionError('op %#x at %#x' % (op, pc))
            r[0] = 0
            if nxt is not None:
                if nxt in stop:
                    return nxt
                pc, nxt = nxt, None
                continue
            pc, nxt = pc + 4, target
            if target is None:
                continue
            # the delay slot runs next, then the jump
        raise AssertionError('stub did not leave')


def memory(sc, slot=0, phase=2, timer=0, ctype=2):
    mem = {}
    for i, c in enumerate(P.image(sc)):
        if c:
            mem[B['region'] + i] = c
    put = lambda a, data: mem.update({a + i: c for i, c in enumerate(data)})  # noqa: E731
    put(FIGHTER + P.F_SLOT, bytes([slot]))
    put(FIGHTER + P.F_TYPE, struct.pack('<I', ctype))
    put(B['phase'], struct.pack('<ii', phase, timer))
    return mem


def call(sc, **kw) -> dict[str, Any]:
    m = Machine(memory(sc, **kw))
    m.r[P.REGS['a0']], m.r[P.REGS['a1']], m.r[P.REGS['ra']] = HISTORY, FIGHTER, RETURN
    m.r[P.REGS['a2']] = 0xdead
    where = m.run(B['region'] + P.STUB, (B['dispatcher'], B['set_pad']))
    head = B['region'] + P.SLOT_HEAD + P.SLOT_SIZE * kw.get('slot', 0)
    return dict(where=where, a0=m.r[P.REGS['a0']], a1=m.r[P.REGS['a1']], a2=m.r[P.REGS['a2']], ra=m.r[P.REGS['ra']],
                calls=m.load(head + 4, 4), last=m.load(head + 8, 4))


def scenario(p1=(), p2=()) -> dict[str, Any]:
    return dict(name='t', tables=[P.table(p1), P.table(p2)])


class Assembler(unittest.TestCase):
    def test_known_words(self):
        """Words of the B03 image (the CPU input step's wrapper and dispatcher, docs/07 3.3)."""
        known = [(('lb', 'v0', 0x22c0, 'a0'), 0x808222c0), (('lw', 'v1', 0x2318, 'a1'), 0x8ca32318),
                 (('sll', 'v0', 'v0', 2), 0x00021080), (('addu', 'a0', 'a0', 'v0'), 0x00822021),
                 (('lui', 'at', 0x45), 0x3c010045), (('addiu', 'at', 'at', 0x2740), 0x24212740),
                 (('addiu', 'sp', 'sp', -16), 0x27bdfff0), (('jr', 'ra'), 0x03e00008), (('nop',), 0)]
        for (op, *args), word in known:
            self.assertEqual(P.encode(op, args), word, op)
        self.assertEqual(P.encode('jal', [B['dispatcher']], B['call']), 0x0c08de92)
        self.assertEqual(P.call_word(B['dispatcher']), 0x0c08de92)
        words, labels = P.assemble([('beq', 'v0', 'v1', 'x'), ('nop',), ('nop',), ('nop',), 'x:'], 0x237a6c)
        self.assertEqual(words[0], 0x10430003)                   # beq v0,v1 +3 at B03 0x237a6c
        self.assertEqual(labels['x'], 0x237a7c)

    def test_ranges(self):
        with self.assertRaises(P.PadScriptError):
            P.encode('addiu', ['t0', 't0', 0x10000])
        with self.assertRaises(P.PadScriptError):
            P.encode('j', [0x10000000], 0x237a30)

    def test_stub_fits(self):
        """The stub alone in its page: the stub's stores and the PINE writes of a scenario never touch compiled code."""
        words = P.stub_words()
        self.assertEqual(P.STUB % P.PAGE, 0)
        self.assertLessEqual(P.TABLES + 2 * P.TABLE_SIZE, P.STUB)
        self.assertLessEqual(P.STUB + 4 * len(words), P.SNAPS)
        self.assertEqual(P.SNAPS - P.STUB, P.PAGE)
        self.assertLessEqual(P.SNAP_LIST + 8 * (len(P.SNAP_RANGES) + 1), P.TABLES)
        self.assertLessEqual(P.SNAP_HEAD + P.SNAP_WORDS, P.SNAP_SIZE)


class Stub(unittest.TestCase):
    def test_scripted(self):
        sc = scenario(['3 5', '1 6A', '2 2B+K'])
        r = call(sc, timer=3)
        self.assertEqual((r['where'], r['a2'], r['calls'], r['last']), (B['set_pad'], 0x0600, 1, 3))
        self.assertEqual((r['a0'], r['a1'], r['ra']), (HISTORY, FIGHTER, RETURN))
        self.assertEqual(call(sc, timer=5)['a2'], 0x1000 | 0x0100 | 0x0020)

    def test_falls_back_to_the_ai(self):
        sc = scenario(['2 5', '1 AI'])
        for kw in (dict(timer=3), dict(timer=-1), dict(phase=1), dict(timer=2), dict(ctype=4), dict(ctype=0x41), dict(slot=1)):
            r = call(sc, **kw)
            self.assertEqual(r['where'], B['dispatcher'], kw)
            self.assertEqual((r['a0'], r['a1'], r['ra']), (HISTORY, FIGHTER, RETURN), kw)
            self.assertEqual(r['calls'], 1, kw)

    def test_ai_types(self):
        sc = scenario(['1 G'])
        for ctype, scripted in ((2, True), (0x2d, False), (0x2e, True), (0x40, True), (0x41, False), (3, False)):
            self.assertEqual(call(sc, ctype=ctype)['where'] == B['set_pad'], scripted, hex(ctype))

    def test_slots(self):
        sc = scenario([], ['1 4'])
        self.assertEqual(call(sc, slot=0)['where'], B['dispatcher'])
        r = call(sc, slot=1)
        self.assertEqual((r['where'], r['a2']), (B['set_pad'], 0x0800))


class Snapshot(unittest.TestCase):
    """The generators' states on the way to the AI's dispatcher."""
    COUNTER = 0x1236

    def run_stub(self, slot, sc=None, **kw):
        mem = memory(sc or scenario(['1 AI']), slot=slot, **kw)
        put = lambda a, data: mem.update({a + i: c for i, c in enumerate(data)})  # noqa: E731
        put(FIGHTER + P.F_COUNTER, struct.pack('<I', self.COUNTER))
        want = b''
        for lo, hi in P.SNAP_RANGES:
            data = bytes((lo + 7 * i) % 251 for i in range(hi - lo))
            put(lo, data)
            want += data
        m = Machine(mem)
        m.r[P.REGS['a0']], m.r[P.REGS['a1']], m.r[P.REGS['ra']] = HISTORY, FIGHTER, RETURN
        kept = [m.r[P.REGS[n]] for n in ('a0', 'a1', 'ra', 'sp', 's0', 'gp')]
        where = m.run(B['region'] + P.STUB, (B['dispatcher'], B['set_pad']))
        self.assertEqual([m.r[P.REGS[n]] for n in ('a0', 'a1', 'ra', 'sp', 's0', 'gp')], kept)
        at = P.snapshot_at(slot, self.COUNTER)
        return where, bytes(m.mem.get(at + i, 0) for i in range(P.SNAP_SIZE)), want

    def test_each_slots_states_at_its_call(self):
        for slot in (0, 1):
            where, block, want = self.run_stub(slot)
            self.assertEqual(where, B['dispatcher'])
            self.assertEqual(P.snapshot(block, self.COUNTER), want)
            self.assertIsNone(P.snapshot(block, self.COUNTER + P.SNAP_RING))      # the ring's next round

    def test_a_scripted_frame_leaves_none(self):
        where, block, _ = self.run_stub(0, scenario(['1 6A']))
        self.assertEqual(where, B['set_pad'])
        self.assertFalse(any(block))

    def test_a_snapshot_read_while_it_is_written_is_none(self):
        _, block, _ = self.run_stub(0)
        self.assertIsNone(P.snapshot(block[:4] + struct.pack('<I', self.COUNTER - 4) + block[8:], self.COUNTER))

    def test_the_ring_stays_in_the_free_region(self):
        spots = sorted(P.snapshot_at(k, n) for k in (0, 1) for n in range(P.SNAP_RING))
        self.assertEqual(spots, [B['region'] + P.SNAPS + i * P.SNAP_SIZE for i in range(2 * P.SNAP_RING)])
        self.assertEqual(spots[-1] + P.SNAP_SIZE, B['region'] + P.REGION_SIZE)


class Pads(unittest.TestCase):
    """The second stub: the pad words sc3_fighter_read_pad leaves, kept in every tick."""
    COUNTER, SP, BACK = 0x123f, 0x1fbf000, 0x1d77f0
    WORDS = struct.pack('<4I', 0x400, 0x200, 0x10, 0x40)

    def run_stub(self, slot):
        mem = memory(scenario(), slot=slot)
        mem.update({FIGHTER + P.F_COUNTER + i: c for i, c in enumerate(struct.pack('<I', self.COUNTER))})
        m = Machine(mem)
        m.r[P.REGS['a0']], m.r[P.REGS['a1']], m.r[P.REGS['ra']], m.r[P.REGS['sp']] = FIGHTER, 0, self.BACK, self.SP
        self.assertEqual(m.run(B['region'] + P.PAD_STUB, (B['read_pad'],)), B['read_pad'])
        self.assertEqual((m.r[P.REGS['a0']], m.r[P.REGS['a1']]), (FIGHTER, 0))
        self.assertEqual(m.r[P.REGS['sp']] % 16, 0)
        m.mem.update({FIGHTER + P.F_HOLD + i: c for i, c in enumerate(self.WORDS)})    # what the call does, and its temporaries
        for n in ('a0', 'a1', 't0', 't1', 't2', 't3'):
            m.r[P.REGS[n]] = 0xdead
        self.assertEqual(m.run(m.r[P.REGS['ra']], (self.BACK,)), self.BACK)
        self.assertEqual(m.r[P.REGS['sp']], self.SP)
        return m.mem

    def test_each_slots_words_of_the_tick(self):
        for slot in (0, 1):
            mem, tick = self.run_stub(slot), self.COUNTER + 1
            block = lambda t: bytes(mem.get(P.pads_at(slot, t) + i, 0) for i in range(P.PAD_SIZE))  # noqa: E731, B023
            self.assertEqual(P.pad_record(block(tick), tick), self.WORDS)
            self.assertIsNone(P.pad_record(block(tick + P.SNAP_RING), tick + P.SNAP_RING))
            self.assertIsNone(P.pad_record(block(tick - 1), tick - 1))

    def test_the_records_and_the_stub_keep_to_their_places(self):
        spots = sorted(P.pads_at(k, n) for k in (0, 1) for n in range(P.SNAP_RING))
        self.assertEqual(spots[0], B['region'] + P.TABLES + 2 * P.TABLE_SIZE)
        self.assertEqual(len(set(spots)), 2 * P.SNAP_RING)
        self.assertLessEqual(spots[-1] + P.PAD_SIZE, B['region'] + P.STUB)
        self.assertLessEqual(P.STUB + 4 * len(P.stub_words()), P.PAD_STUB)
        self.assertLessEqual(P.PAD_STUB + 4 * len(P.assemble(P.pad_source(), 0)[0]), P.SNAPS)
        self.assertLessEqual(4 + 4 * P.PAD_WORDS + 4, P.PAD_SIZE)

    def test_the_calls_are_the_images(self):
        """Words of the B03 image: the wrapper's call of the dispatcher and the first task's of sc3_fighter_read_pad."""
        self.assertEqual([(at, word) for at, word, _ in P.calls()], [(0x237a30, 0x0c08de92), (0x1d77e8, 0x0c076018)])


class Scenarios(unittest.TestCase):
    def test_pad_words(self):
        cases = {'5': 0, '': 0, '6A': 0x0600, '2B+K': 0x1120, '7': 0x2800, 'G': 0x0040, 'a+b': 0x0300, 'AI': P.AI_PAD,
                 '0x0240': 0x0240, '3 K': 0x1420}
        for text, word in cases.items():
            self.assertEqual(P.pad_word(text), word, text)
        for bad in ('6X', '0xffff', 'A6'):
            with self.assertRaises(P.PadScriptError):
                P.pad_word(bad)

    def test_table(self):
        self.assertEqual(P.table(['2 5', '1 6A', '0 B']), [0, 0, 0x0600])
        with self.assertRaises(P.PadScriptError):
            P.table(['%d 5' % (P.MAX_FRAMES + 1)])
        with self.assertRaises(P.PadScriptError):
            P.table(['x 5'])

    def test_load(self):
        doc = dict(scenarios=dict(a=dict(p1=['2 6A'], stage=1, fighters=[5, 7]), b=dict(p2=[]), c=dict(p1=['1 5'], fighters=[5, 7])))
        with tempfile.TemporaryDirectory() as d:
            path = os.path.join(d, 's.json')
            with open(path, 'w') as f:
                json.dump(doc, f)
            sc = P.load_scenario(path + ':a')
            self.assertEqual(sc['tables'], [[0x0600, 0x0600], []])
            self.assertIn('P2: the AI', P.describe(sc))
            for bad in ('b', 'c', 'missing'):
                with self.assertRaises(P.PadScriptError):
                    P.load_scenario(path + ':' + bad)
        with self.assertRaises(P.PadScriptError):
            P.load_scenario('noname')

    def test_place(self):
        """`place` is validated at load and written as the position, target, body point and followed point of each fighter."""
        doc = dict(scenarios=dict(ok=dict(p1=['1 5'], stage=2, place=dict(p1=[3.0, -1.0], p2=[6.5, -1.0])),
                                  short=dict(p1=['1 5'], place=dict(p1=[3.0, -1.0])),
                                  three=dict(p1=['1 5'], place=dict(p1=[3.0, -1.0], p2=[1.0, 2.0, 3.0])),
                                  listed=dict(p1=['1 5'], place=[[3.0, -1.0], [6.5, -1.0]]),
                                  text=dict(p1=['1 5'], place=dict(p1=[3.0, 'x'], p2=[6.5, -1.0])),
                                  flag=dict(p1=['1 5'], place=dict(p1=[3.0, True], p2=[6.5, -1.0]))))
        with tempfile.TemporaryDirectory() as d:
            path = os.path.join(d, 's.json')
            with open(path, 'w') as f:
                json.dump(doc, f)
            sc = P.load_scenario(path + ':ok')
            self.assertIn('place: {', P.describe(sc))
            for bad in ('short', 'three', 'listed', 'text', 'flag'):
                with self.assertRaises(P.PadScriptError):
                    P.load_scenario(path + ':' + bad)
        writes = {}

        class Pine:
            def call(self, data):
                for i in range(0, len(data), 9):                 # WRITE32: opcode, address, word
                    _, addr, word = struct.unpack_from('<BII', data, i)
                    writes[addr] = word

        height = struct.pack('<f', 0.25)
        orig, P.read = P.read, lambda pine, addr, n: height       # the fighters stand 0.25 m over the origin
        try:
            P.place_fighters(Pine(), sc)
        finally:
            P.read = orig
        for f, (x, z) in zip(B['fighters'], ((3.0, -1.0), (6.5, -1.0))):
            for base, dy in ((P.F_POS, 0.0), (P.F_TARGET, 0.0), (P.F_BODY, 0.0), (P.F_FOLLOW, 1.2)):
                got = [struct.unpack('<f', struct.pack('<I', writes[f + base + 4 * k]))[0] for k in range(3)]
                self.assertEqual(got, [struct.unpack('<f', struct.pack('<f', v))[0] for v in (x, 0.25 + dy, z)])
            self.assertEqual((writes[f + P.F_PUSH], writes[f + P.F_PUSH + 4]), (0, 0))
        writes.clear()
        P.place_fighters(Pine(), dict(sc, place=None))
        self.assertEqual(writes, {})

    def test_poke(self):
        """`poke` is validated at load and written once, as one byte, at its fight frame."""
        poke = dict(side=1, offset=0x23a3, value=1, frame=120)
        doc = dict(scenarios=dict(ok=dict(p2=['1 5'], poke=poke), side=dict(p2=['1 5'], poke=dict(poke, side=2)),
                                  byte=dict(p2=['1 5'], poke=dict(poke, value=256)), part=dict(p2=['1 5'], poke=dict(side=1))))
        with tempfile.TemporaryDirectory() as d:
            path = os.path.join(d, 's.json')
            with open(path, 'w') as f:
                json.dump(doc, f)
            sc = P.load_scenario(path + ':ok')
            self.assertIn('poke: {', P.describe(sc))
            for bad in ('side', 'byte', 'part'):
                with self.assertRaises(P.PadScriptError):
                    P.load_scenario(path + ':' + bad)
        sent = []

        class Pine:
            def call(self, data):
                sent.append(data)

        self.assertFalse(P.poke(Pine(), sc, P.INTRO_PHASE, 200))
        self.assertFalse(P.poke(Pine(), sc, P.FIGHT_PHASE, 119))
        self.assertTrue(P.poke(Pine(), sc, P.FIGHT_PHASE, 121))
        self.assertFalse(P.poke(Pine(), sc, P.FIGHT_PHASE, 122))
        self.assertEqual(sent, [bytes([P.WRITE8]) + struct.pack('<IB', B['fighters'][1] + 0x23a3, 1)])
        self.assertEqual(sc['poked'], 121)

    def test_force_fighters_early(self):
        """The fighters are written in the frame the title asks for scene 8 (before its battle load reads them), not before."""
        sc = dict(fighters=[1, 0x27], costumes=[0, 1])
        states = [(0x24, 0x24), (6, 6), (6, 6), (6, 8), (8, 8)]
        sent = []

        class Pine:
            def call(self, data):
                sent.append((len(states), data))

        def fake(pine, addr, n):
            self.assertEqual((addr, n), (B['scene'], 8))
            return struct.pack('<ii', *states.pop(0))

        orig, P.read = P.read, fake
        try:
            self.assertTrue(P.force_fighters_early(Pine(), sc, 5.0, poll=0))
        finally:
            P.read = orig
        self.assertEqual(states, [(8, 8)])                               # it stopped at the pick
        self.assertTrue(sent and all(k == 1 for k, _ in sent))           # every write after reading (6, 8)
        self.assertIn(bytes([P.WRITE16]) + struct.pack('<IH', B['fighters'][1] + P.F_ID, 0x27), [d for _, d in sent])

    def test_forced_loaded(self):
        """The loaded resource ids against the forced fighters (the resource word keeps Night Terror's id 0x27)."""
        self.assertTrue(P.forced_loaded(dict(fighters=[1, 0x27]), [1, 0x27]))      # nt_ring_vm2: the id, not Nightmare's 0x11
        self.assertFalse(P.forced_loaded(dict(fighters=[1, 0x27]), [1, 0x11]))
        self.assertFalse(P.forced_loaded(dict(fighters=[1, 0x27]), [0x24, 0x22]))     # nt_ring_vm1: Zasalamel, Setsuka
        self.assertTrue(P.forced_loaded(dict(), [5, 9]))

    def test_boot_word(self):
        """While the emulator's VM starts PINE fails its reads: the boot wait reads that as code not loaded yet."""
        replies = [RuntimeError('PINE reply failure'), struct.pack('<I', 0x0c08de92)]

        def fake(pine, addr, n):
            r = replies.pop(0)
            if isinstance(r, Exception):
                raise r
            return r

        orig, P.read = P.read, fake
        try:
            self.assertEqual(P.boot_word(None), 0)
            self.assertEqual(P.boot_word(None), 0x0c08de92)
        finally:
            P.read = orig

    def test_image(self):
        sc = scenario(['2 6A'], ['1 G'])
        img = P.image(sc)
        self.assertEqual(len(img), P.REGION_SIZE)
        self.assertGreaterEqual(B['region'], 0xac000)                     # the free block (docs/03 1.5)
        self.assertLessEqual(B['region'] + P.REGION_SIZE, 0x100000)
        self.assertEqual(img[:4], P.MAGIC)
        self.assertEqual(struct.unpack_from('<4I', img, P.SLOT_HEAD), (2, 0, 0, B['region'] + P.TABLES))
        self.assertEqual(struct.unpack_from('<4I', img, P.SLOT_HEAD + P.SLOT_SIZE), (1, 0, 0, B['region'] + P.TABLES + P.TABLE_SIZE))
        self.assertEqual(struct.unpack_from('<2H', img, P.TABLES), (0x0600, 0x0600))
        self.assertEqual(struct.unpack_from('<H', img, P.TABLES + P.TABLE_SIZE)[0], 0x0040)
        bare = P.image()
        self.assertEqual(bare[P.STUB:], img[P.STUB:])
        self.assertFalse(any(bare[P.SLOT_HEAD:P.SNAP_LIST]))
        self.assertFalse(any(bare[P.TABLES:P.STUB]))
        self.assertFalse(any(bare[P.SNAPS:]))


class Summary(unittest.TestCase):
    def test_pad_summary(self):
        """Frames outside the fight phase or the script do not count; the timer - 1 column catches a late timer."""
        franges, granges = [(0x22c0, 0x22e0)], [(0x419c80, 0x419d40)]
        s = -0x600

        def frame(ph, tm, hold) -> dict[str, Any]:
            f = bytearray(0x20)
            struct.pack_into('<I', f, P.F_HOLD - 0x22c0, hold)
            g = bytearray(0xc0)
            struct.pack_into('<ii', g, B['phase'] - s - 0x419c80, ph, tm)
            return dict(p1=M.pack(bytes(f)), p2=M.pack(bytes(0x20)), g=M.pack(bytes(g)))

        t = P.table(['1 5', '1 6A', '1 G'])
        frames = [frame(1, 0, 0x0600), frame(2, 0, 0), frame(2, 1, 0x0600), frame(2, 2, 0x0600), frame(2, 3, 0x40)]
        one = lambda name, fr: dict(data_shift=s, fighter_ranges=franges, global_ranges=granges, unstable=1, missed=0,  # noqa: E731
                                    tables=[[{}, {}]], frames=[dict(f, set=0) for f in fr],
                                    pads=[dict(scenario=name, sets=[0, 0], tables=[t, []])])
        cap = M.merge([one('a', frames), one('b', frames[2:])])
        self.assertEqual(M.pad_summary(cap), ['a P1: 3 scripted frames captured, hold = table[timer] 2, = table[timer - 1] 1',
                                              'b P1: 2 scripted frames captured, hold = table[timer] 1, = table[timer - 1] 1'])
        self.assertEqual([fr['set'] for fr in cap['frames']], [0] * 5 + [1] * 3)
        self.assertEqual((len(cap['tables']), cap['unstable'], cap['pads'][1]['sets']), (2, 2, [1, 1]))
        self.assertEqual(M.gword(M.unpack(cap['frames'][2]['g']), granges, B['timer'] - s), 1)

    def test_pad_summary_without_the_timer(self):
        """Regression: a capture holding the phase word but not the timer's failed on `0 <= None` (a TypeError); its fight
        frames are no scripted frames."""
        s = -0x600
        at = B['phase'] - s
        self.assertNotEqual(B['timer'] - s, at)
        frame = dict(p1=M.pack(bytes(0x20)), p2=M.pack(bytes(0x20)), g=M.pack(struct.pack('<i', P.FIGHT_PHASE)), set=0)
        cap = dict(data_shift=s, fighter_ranges=[(0x22c0, 0x22e0)], global_ranges=[(at, at + 4)], frames=[frame],
                   pads=[dict(scenario='a', sets=[0, 0], tables=[P.table(['1 5']), []])])
        self.assertEqual(M.pad_summary(cap), ['a P1: 0 scripted frames captured, hold = table[timer] 0, = table[timer - 1] 0'])


if __name__ == '__main__':
    unittest.main()
