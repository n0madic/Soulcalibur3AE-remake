#!/usr/bin/env python3
"""Unit tests for tools/sprite_capture.py on synthetic task pools (the comparison with the port lives in
remake/tests/test_fighter_fx.gd, SC3_SPRITE_CAPTURE).

    python3 -I tools/test_sprite_capture.py
"""
import base64
import io
import os
import struct
import sys
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sprite_capture as C  # noqa: E402

BASE = 0x1000000
POOL = 0x600000
CH_A, CH_B, FORCE = 0x43ce60, 0x43cee8, 0x438e00


def task(update, data: bytes | bytearray = b''):
    t = bytearray(C.TASK_SIZE)
    struct.pack_into('<H', t, C.T_FLAGS, 0x380)
    struct.pack_into('<I', t, C.T_UPDATE, update)
    t[C.DATA:C.DATA + len(data)] = data
    return t


def array_data(first, count, group, flags=0x100c009, channels=CH_A):
    d = bytearray(0x40)
    struct.pack_into('<i', d, C.A_FIRST, first)
    struct.pack_into('<IIIII', d, C.A_POOL, POOL, count, 5, channels, FORCE)
    struct.pack_into('<I', d, C.A_FLAGS, flags)
    struct.pack_into('<I', d, C.A_GROUP, group)
    return d


def group_data(rate, life):
    d = bytearray(0x100)
    struct.pack_into('<f', d, C.G_RATE, rate)
    struct.pack_into('<2f', d, C.G_LIFE, *life)
    return d


def table():
    t = bytearray(C.CLASSES * C.CLASS_SIZE)
    for i, (ch, rate, life, flags) in {9: (CH_A, 3.0, (0.06, 0.04), 0x100c009), 0x18: (CH_A, 3.0, (0.12, 0.08), 0x100c009),
                                       0x1b: (CH_B, 2.0, (0.08, 0.32), 0x100c009)}.items():
        o = i * C.CLASS_SIZE
        struct.pack_into('<f', t, o + 0x08, rate)
        struct.pack_into('<2f', t, o + 0x30, *life)
        struct.pack_into('<II', t, o + 0x38, ch, FORCE)
        struct.pack_into('<I', t, o + 0x48, flags)
    return bytes(t)


def particle(nxt, slot, ring0, ch2):
    p = bytearray(C.PARTICLE)
    struct.pack_into('<iI', p, C.P_NEXT, nxt, 0)
    struct.pack_into('<I', p, C.P_SLOT, slot)
    struct.pack_into('<Hh', p, C.P_BORN, 1, -1)
    struct.pack_into('<f', p, C.P_CH + 8 * 2, ch2)
    for i in range(C.RING):
        struct.pack_into('<3f', p, C.P_RING + 16 * i, ring0 + i, 2.0, 3.0)
    struct.pack_into('<3f', p, C.P_VEL, 0.1, 0.2, 0.3)
    struct.pack_into('<2f', p, C.P_HALF, 0.08, 0.08)
    return p


class PoolTests(unittest.TestCase):
    def pool(self):
        kind_of = C.kinds('B03')
        upd = {k: a for a, k in kind_of.items()}
        p = bytearray(C.TASKS * C.TASK_SIZE)
        for i in range(C.TASKS):
            struct.pack_into('<H', p, i * C.TASK_SIZE + C.T_FLAGS, 0xffff)
        group_addr = BASE + 4 * C.TASK_SIZE
        recs = {3: task(0x20d8d8 - 0x4e8, array_data(C.PARTICLE, 2, group_addr + C.DATA)),   # FUN_0020d8d8 in B03
                4: task(upd['group'], group_data(3.0, (0.06, 0.04))), 5: task(0x123456)}
        for i, r in recs.items():
            p[i * C.TASK_SIZE:(i + 1) * C.TASK_SIZE] = r
        return bytes(p), kind_of

    def test_b03_addresses(self):
        self.assertEqual(C.addrs('B03')['manager'], 0x39840c)
        self.assertEqual(C.addrs('B03')['classes'], 0x43dc70)
        self.assertEqual(C.addrs('B03')['aura'], 0x528500)
        self.assertEqual(C.kinds('B03')[0x20d3f0], 'array')            # FUN_0020d8d8 - 0x4e8
        self.assertEqual(C.kinds('B03')[0x208888], 'ribbon')           # 0x208d70 - 0x4e8
        self.assertEqual(C.pool_base(0x3d0001), 0x3d01b0)

    def test_live_tasks_by_update_function(self):
        p, kind_of = self.pool()
        t = C.live_tasks(p, BASE, kind_of)
        self.assertEqual([(a - BASE) // C.TASK_SIZE for a, _, _ in t], [3, 4])
        self.assertEqual([k for _, k, _ in t], ['array', 'group'])

    def test_particle_chain_and_fields(self):
        pool = particle(-1, 0, 10.0, 0.25) + particle(0, 1, 20.0, 0.5)
        ps = C.particles(bytes(pool), C.PARTICLE)
        self.assertEqual([o for o, _ in ps], [C.PARTICLE, 0])
        q = C.parse_particle(ps[0][1])
        self.assertEqual((q['slot'], q['born'], q['bone']), (1, 1, -1))
        self.assertEqual(q['ring'][3], [23.0, 2.0, 3.0])
        self.assertEqual(q['ch'][4], 0.5)
        self.assertAlmostEqual(q['vel'][1], 0.2, places=6)
        self.assertEqual(C.particles(bytes(pool), -1), [])
        loop = particle(0, 0, 0.0, 0.0)                                   # a chain pointing at itself ends
        self.assertEqual(len(C.particles(bytes(loop), 0)), 1)

    def test_class_by_blocks_and_group(self):
        t = table()
        self.assertEqual(C.class_of(t, CH_A, FORCE, 0x100c009), [9, 0x18])
        self.assertEqual(C.class_of(t, CH_A, FORCE, 0x100c009, bytes(group_data(3.0, (0.12, 0.08)))), [0x18])
        self.assertEqual(C.class_of(t, CH_B, FORCE, 0x100c009 | 0x40000), [0x1b])   # the call's own flags may add
        self.assertEqual(C.class_of(t, CH_B, FORCE, 0x1), [])

    def test_frame_arrays(self):
        p, kind_of = self.pool()
        tasks = C.live_tasks(p, BASE, kind_of)
        pool = particle(-1, 0, 10.0, 0.25) + particle(0, 1, 20.0, 0.5)
        cap = dict(classes=base64.b64encode(table()).decode())
        fr = dict(tasks=[dict(addr=a, kind=k, bytes=base64.b64encode(r).decode()) for a, k, r in tasks],
                  pools={'%x' % tasks[0][0]: base64.b64encode(bytes(pool)).decode()})
        arr = C.frame_arrays(cap, fr)
        a, ps, cs = arr[tasks[0][0]]
        self.assertEqual((a['count'], a['head'], cs), (2, 5, [9]))
        self.assertEqual([q['offset'] for q in ps], [C.PARTICLE, 0])

    def test_effects_by_vtable(self):
        by_vtable, by_update = C.effect_kinds('B03')
        self.assertNotIn(0x4b1190, by_vtable)                          # the tasks' shared base vtable
        self.assertEqual(by_update[0x204c48], 'light')                 # FUN_00204860's update FUN_00204c48 (B03)
        self.assertEqual(by_vtable[0x4b6138], 'wave_up')
        self.assertEqual(by_vtable[0x4b5dc8], 'mesh_piece')
        p = bytearray(C.TASKS * C.TASK_SIZE)
        for i in range(C.TASKS):
            struct.pack_into('<H', p, i * C.TASK_SIZE + C.T_FLAGS, 0xffff)
        for i, vt, up in ((2, 0x4b1190, 0x204c48), (4, 0x4b1190, 0x1f8c48), (7, 0x4b6048, 0), (9, 0x123456, 0)):
            o = i * C.TASK_SIZE
            struct.pack_into('<H', p, o + C.T_FLAGS, 0)
            struct.pack_into('<I', p, o + C.T_VTABLE, vt)
            struct.pack_into('<I', p, o + C.T_UPDATE, up)
        t = C.live_effects(bytes(p), BASE, (by_vtable, by_update))
        self.assertEqual([((a - BASE) // C.TASK_SIZE, k) for a, k, _ in t], [(2, 'light'), (7, 'wave_down')])

    def test_command_effects(self):
        self.assertEqual(set(C.DATA_KINDS) - {*C.COMMAND_EFFECTS.values(), *C.COMMAND_UPDATES.values()}, set())
        self.assertEqual(len(set(C.COMMAND_EFFECTS.values())), len(C.COMMAND_EFFECTS))          # a name a class

    def test_the_kinds_a_capture_keeps(self):
        vtables, updates = C.command_kinds('')
        self.assertEqual(set(vtables.values()), set(C.COMMAND_EFFECTS.values()))
        self.assertEqual(updates, C.COMMAND_UPDATES)
        self.assertEqual(C.command_kinds('tear, stain'), ({0x4b5fb8: 'tear', 0x4b6438: 'stain'}, {}))       # B03's vtables
        self.assertEqual(C.command_kinds('impact'), ({}, {0x27f588: 'impact'}))
        self.assertRaises(ValueError, C.command_kinds, 'tear,tears')

    def test_calls_of_no_pack(self):
        self.assertEqual(C.parse_calls('5007,0,0x3c00,-16384;5009,1,0x4000'), [(5007, 0, 0x3c00, -16384), (5009, 1, 0x4000)])
        self.assertEqual(C.parse_calls(''), [])

    def test_forced_calls_of_a_capture(self):
        # the forcer runs inside the capture's loop, before the frame's first read
        class Stepped(Exception):
            pass

        class Fake:
            def step(self, pine):
                raise Stepped

        order = []

        def manager(*_):
            order.append('manager')
            return 0x786c00

        def read(_pine, at, size):
            order.append(at)
            return bytes(size)

        with mock.patch.object(C, 'read', read), mock.patch.object(C, 'wait_manager', manager):
            self.assertRaises(Stepped, C.capture, None, 'B03', 1, 5.0, forcer=Fake())
        # regression: the class table read before the game was loaded was all zeros
        self.assertEqual(order[:2], ['manager', C.addrs('B03')['classes']])
        for argv in (['--force', 'a5'], ['--force', 'a5', '--calls', '1018', '--pads', 'f:n']):
            with mock.patch.object(sys, 'stderr', io.StringIO()):
                self.assertRaises(SystemExit, C.main, ['x', 'capture', '--out', 'o.json'] + argv)

    def test_a_booting_game_has_no_pool_yet(self):
        # regression: a capture started with the emulator read the manager as 0 and took 400 s of no frames at 0x1a0
        reads = iter([bytes(4), bytes(4), struct.pack('<I', 0x786c00)])
        with mock.patch.object(C, 'read', lambda *_: next(reads)), mock.patch.object(C.time, 'sleep'):
            self.assertEqual(C.wait_manager(None, 0x4659a8, 5.0), 0x786c00)
        with mock.patch.object(C, 'read', lambda *_: bytes(4)), mock.patch.object(C.time, 'sleep'):
            self.assertRaises(TimeoutError, C.wait_manager, None, 0x4659a8, -1.0)

    def test_one_state(self):
        t = task(0)
        struct.pack_into('<I', t, C.T_SERIAL, 5)
        struct.pack_into('<I', t, C.PIECE_DATA, 0x100)
        moved = bytearray(t)
        struct.pack_into('<f', moved, 0xc0, 1.0)
        self.assertTrue(C.one_state(t, moved, moved, [C.PIECE_DATA]))                         # stepped before the second read
        self.assertFalse(C.one_state(t, t, moved, [C.PIECE_DATA]))                            # stepped around its data
        for o, v in ((C.T_SERIAL, 6), (C.T_VTABLE, 7), (C.PIECE_DATA, 0x200)):                  # another task or its data elsewhere
            other = bytearray(t)
            struct.pack_into('<I', other, o, v)
            self.assertFalse(C.one_state(t, other, other, [C.PIECE_DATA]))

    def test_command_tasks(self):
        def read(serial, torn=False):
            t = task(0)
            struct.pack_into('<I', t, C.T_SERIAL, serial)
            return dict(addr=0x10, kind='star', bytes=base64.b64encode(t).decode(), torn=torn, data=[])
        cap = dict(frames=[dict(effects=[read(1)]), dict(effects=[read(1, True)]), dict(effects=[read(1), read(2)])])
        runs = C.command_tasks(cap)
        self.assertEqual({k: [i for i, _, _ in r] for k, r in runs.items()}, {(0x10, 1): [0, 2], (0x10, 2): [2]})

    def test_the_held_pad_is_written_before_every_batch(self):
        log = []

        class Fake:
            def pad(self, bits):
                log.append(('pad', bits))

            def call(self, payload):
                log.append(('call', payload))
                return b'reply'

        f = Fake()
        held = C.HeldPad(f, f, 0x320)
        self.assertEqual([held.call(b'a'), held.call(b'b')], [b'reply', b'reply'])
        self.assertEqual(log, [('pad', 0x320), ('call', b'a'), ('pad', 0x320), ('call', b'b')])

    def test_the_held_aura_level_is_written_before_every_batch(self):
        log = []

        class Fake:
            def call(self, payload):
                log.append(payload)
                return b'reply'

        held = C.HeldAura(Fake(), 0x1000, [5, 6])
        self.assertEqual(held.call(b'a'), b'reply')
        held.t0 -= C.AURA_HOLD
        held.call(b'b')
        write = [bytes([5]) + (0x1000 + 0x259a).to_bytes(4, 'little') + v.to_bytes(2, 'little') for v in (5, 6)]   # PINE's 16-bit write
        self.assertEqual(log, [write[0], b'a', write[1], b'b'])

    def test_the_attract_sound_is_written_before_every_batch(self):
        # regression: written once, the game's next unpacking of its settings put it back and no voice command ran
        log = []

        class Fake:
            def call(self, payload):
                log.append(payload)
                return b'reply'

        loud = C.Loud(Fake())
        self.assertEqual([loud.call(b'a'), loud.call(b'b')], [b'reply', b'reply'])
        write = bytes([4]) + (0x55b763).to_bytes(4, 'little') + b'\x01'                                            # PINE's 8-bit write
        self.assertEqual(log, [write, b'a', write, b'b'])

    def test_a_motion_channels_head(self):
        b = bytearray(C.CHANNEL_HEAD)
        struct.pack_into('<HHf', b, 0, 7, 0x2328, 1.0)
        struct.pack_into('<2f', b, 8, 61.0, 0.5)
        struct.pack_into('<f', b, 0x10, 90.0)
        self.assertEqual(C.channel_head(bytes(b)), [0x2328, 61.0, 90.0])

    def test_the_chain_of_hit_shapes(self):
        after = {0x100: 0x400, 0x400: 0x250, 0x250: 0}
        with mock.patch.object(C, 'read', lambda _pine, at, size: struct.pack('<I', after[at - C.SHAPE_NEXT])):
            self.assertEqual(C.shape_chain(None, 0x100), [0x100, 0x400, 0x250])
            self.assertEqual(C.shape_chain(None, 0), [])
            after[0x250] = 0x100                                                                     # a list being built
            self.assertEqual(len(C.shape_chain(None, 0x100)), C.SHAPE_CAP)

    def test_the_debris_kinds_hold_their_piece(self):
        # regression: looked for by their update functions, which the method tables hold and the tasks do not: none was found
        self.assertEqual(C.command_kinds('debris_air,debris_floor,debris_mark'),
                         ({0x4b2100: 'debris_air', 0x4b20d0: 'debris_floor', 0x4b20a0: 'debris_mark'}, {}))
        self.assertEqual([C.DATA_KINDS[k][0][0] for k in ('debris_air', 'debris_floor', 'debris_mark')], [0x58, 0x58, 0x70])


if __name__ == '__main__':
    unittest.main()
