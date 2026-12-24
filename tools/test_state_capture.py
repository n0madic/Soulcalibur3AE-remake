#!/usr/bin/env python3
"""Unit tests for tools/state_capture.py (synthetic data, no emulator), and with SC3_STATE_RENDER the port's pictures of saved
game states against the game's (remake/tests/render_state.gd; docs/formats/motion-commands.md 5 "The strong hit's light").

    python3 -I tools/test_state_capture.py
    SC3_STATE_RENDER=<abs paths of extracted state json files, comma-separated> python3 -I tools/test_state_capture.py
"""
import base64
import json
import os
import struct
import sys
import types
import unittest
from unittest import mock

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import state_capture as S  # noqa: E402
from test_glow_capture import warp_packet  # noqa: E402

# the comparison with the game's pictures, measured on the 58 states of 2026-12-22 (formats/motion-commands.md 5 "Results"); the
# picture itself has 5 bits a channel and the PS2's dithering, so 2 .. 3 levels of a median are its own
MEDIAN_TOL = 5.0                         # a fighter's median difference per channel (3 at most, 4 on 199 pixels of s0130_300)
FIT_TOL = 8.0                            # a fighter's mean difference at its placement, its mean colour taken off (6.0 at most)
SCENE_MEDIAN_TOL = 4.0                   # the stage's (3 at most)
RED_MEDIAN_TOL = 3.0                     # the reddened pixels' median difference, per channel (1 at most)
LIT_SHARE_TOL = 0.05                     # the median share of the port's added red the game shows, about 1 (1.00 .. 1.02)
MIN_RED = 200                            # reddened pixels outside the overlays for the redness to be compared
# 891's P2, whose light slot 2 holds the strong light and a fresh effect light of the same group (a second hit two frames
# earlier), is compared since the port's frame buffer holds the GS's values (remake/engine/gamma_frame.gd, docs/05 3.5): in
# Godot's linear blends the game showed 1.13 of the red the port added, -10 on R under the faint quad of that hit's glow
# (formats/motion-commands.md 5 "The strong hit's light")

def light(kind: int, hue: float) -> str:
    b = bytearray(0xf0)
    b[S.KIND] = kind
    struct.pack_into('<f', b, S.HUE, hue)
    return base64.b64encode(bytes(b)).decode()


class SlotPath(unittest.TestCase):
    def test_the_emulators_folder_from_the_environment(self):
        with mock.patch.dict(os.environ, {'SC3_SSTATES': '/states'}):
            self.assertEqual(S.slot_path(3), '/states/NM00031 (00000000).03.p2s')
        with mock.patch.dict(os.environ, {'SC3_SSTATES': ''}):
            self.assertEqual(S.slot_path(1), os.path.join(os.path.expanduser(S.STATE_DIR), 'NM00031 (00000000).01.p2s'))
            self.assertNotIn('~', S.slot_path(1))


class ForcedCapture(unittest.TestCase):
    def test_forces_the_fighters_before_the_stage(self):
        # pad_script.force_fighters_early: the ids go in at the title's pick, before the battle load the stage is forced at
        calls = []
        saved = (S.force_fighters_early, S.force_stage, S.read, S.lights)
        S.force_fighters_early = lambda pine, sc, timeout: calls.append(('fighters', sc['fighters'])) or True
        S.force_stage = lambda pine, build, stage, timeout, layout=0: calls.append(('stage', stage)) or 0
        S.read = lambda pine, addr, n: bytes(n)            # one frame (counter 0) in a bout, then none
        S.lights = lambda pine, lists, channels: (None, {})
        try:
            import tempfile
            with tempfile.TemporaryDirectory() as d:
                got = S.capture(None, 'B03', 1, [2], 1, d, 0.05, force=20, fighters=[0x23, 0x23])
                self.assertTrue(os.path.exists(os.path.join(d, 'index.json')))
        finally:
            S.force_fighters_early, S.force_stage, S.read, S.lights = saved
        self.assertEqual(got, [])
        self.assertEqual(calls[:2], [('fighters', [0x23, 0x23]), ('stage', 20)])
        with self.assertRaises(ValueError):
            S.capture(None, 'A10', 1, [2], 1, '.', 0.0, fighters=[1, 2])


class StrongLights(unittest.TestCase):
    def test_finds_the_strong_hits_light_on_the_fighters_channels(self):
        chans = {0: [dict(light=0x10, light_bytes=light(8, S.STRONG_HUE))],
                 1: [dict(light=0x20, light_bytes=light(8, S.STRONG_HUE)), dict(light=0x30, light_bytes=light(8, 0.5))],
                 2: [dict(light=0x40, light_bytes=light(6, S.STRONG_HUE)), dict(light=0x20, light_bytes=light(8, S.STRONG_HUE))]}
        self.assertEqual(S.strong_lights(chans), {0x20})   # channel 0 is the stage's, kind 6 no effect light


class Camera(unittest.TestCase):
    def test_the_effects_take_the_other_camera_buffer(self):
        # regression: the effects were projected with the buffer the context points at (the fighters'), which this frame's
        # update has already moved on in eight of the twelve states; the effects' sprites keep the other buffer's w
        ctx = 0x393bd0
        self.assertEqual(S.picture_buffer(0x393c10, ctx), 0x393dd0)   # view A -> B
        self.assertEqual(S.picture_buffer(0x393e50, ctx), 0x393c90)   # projection B -> A
        self.assertEqual(S.picture_buffer(0x393bd0, ctx), 0x393d90)   # view-projection A -> B


class StageNodes(unittest.TestCase):
    def test_reads_every_nodes_world_weight_and_arrays(self):
        # regression: the nodes came from stage_capture.layout, whose nodes are the rigid drawn ones; a skinned node's weight
        # word (0102's node_0124, 0 in states 198 / 370) was missing, read as 1, and that node covered half the picture
        base, footer = 0x1000, 0x300
        m = bytearray(0x400)
        m[footer:footer + 32] = bytes(range(32))
        struct.pack_into('<3I', m, 0xc0, 0x140, 0x140, 0x180)          # a skinned node's array header: first, start, end
        ee = bytearray(0x2000)
        struct.pack_into('<16f', ee, base + 0x40, *range(16))
        struct.pack_into('<2f', ee, base + 0x80, 1.0, 0.0)
        struct.pack_into('<I', ee, base + 0xc0, base + 0x180)            # its current element: the second buffer
        ee[base + 0x100:base + 0x1c0] = bytes(range(0xc0))
        nodes = [dict(world=0x40, weight=0x80), dict(world=None, weight=0x84, skin=dict(array=0xc0, palette=[0]))]
        # a spring array: three buffers of one element, the state's frame in the first, so the picture's in the third
        nodes.append(dict(world=None, weight=None, skin=dict(array=0xd0, palette=[0])))
        struct.pack_into('<I', ee, base + 0xd0, base + 0x200)
        self.enterContext(mock.patch.object(S, 'SPRING_WIND', 0x40))
        struct.pack_into('<3f', ee, 0x40, 1.0, 2.0, 3.0)
        ee[base + 0x1c0:base + 0x2c0] = bytes(range(0x100))
        springs = [dict(array=0xd0, buffers=[0x200, 0x240, 0x280], model=types.SimpleNamespace(bones=[None]))]
        saved = (S.draw_records.stage_file, S.stage_files, S.stage_layout, S.a4_parse.node_streams, S._stage_bytes,
                 S.a4_parse.parse_stage, S.model_anims.stage_anims, dict(S._STAGE_FILES), S.a4_parse.spring_sets)
        try:
            S._STAGE_FILES.clear()
            S.draw_records.stage_file = lambda e: dict(base=base, pack=0x200, footer=footer, stamp=base64.b64encode(m[footer:footer + 32]).decode())
            S.stage_files = lambda a4dir: {102: (bytes(m), dict(footer=footer))}
            S.stage_layout = lambda mm, h: dict(arrays={})
            S.a4_parse.node_streams = lambda mm, h: (None, None, nodes)
            S.a4_parse.spring_sets = lambda mm, h: springs
            S._stage_bytes = lambda a4dir, slot: b'file %d' % slot
            S.a4_parse.parse_stage = lambda data, deep=True: dict(draws=[data])
            S.model_anims.stage_anims = lambda ee, b, mm, h, draws: dict(uv=draws, books=[b])
            got = S.stage_nodes(bytes(ee), 'a4')
        finally:
            (S.draw_records.stage_file, S.stage_files, S.stage_layout, S.a4_parse.node_streams, S._stage_bytes,
             S.a4_parse.parse_stage, S.model_anims.stage_anims) = saved[:7]
            S._STAGE_FILES.clear()
            S._STAGE_FILES.update(saved[7])
            S.a4_parse.spring_sets = saved[8]
        assert got is not None
        self.assertEqual((got['slot'], got['base']), (102, base))
        self.assertEqual(list(got['world']), ['64'])
        self.assertEqual(struct.unpack('<16f', base64.b64decode(got['world']['64'])), tuple(float(i) for i in range(16)))
        self.assertEqual(got['weight'], {'128': 1.0, '132': 0.0})
        self.assertEqual(got['arrays'], {'192': 0x180, '208': 0x200})
        self.assertEqual(got['mem'], {'256': base64.b64encode(bytes(range(0xc0))).decode(),
                                      '448': base64.b64encode(bytes(range(0x100))).decode()})
        self.assertEqual((got['previous'], got['wind']), ({'208': 0x280}, [1.0, 2.0, 3.0]))
        self.assertEqual(got['anims'], dict(uv=[b'file 102'], books=[base]))      # the file's draws, the state's floats


class Fit(unittest.TestCase):
    def test_recovers_scale_and_offset(self):
        rng = np.random.default_rng(1)
        tex = rng.integers(0, 255, (S.FRAME[1], S.FRAME[0], 3)).astype(np.uint8)
        tex = np.asarray(Image.fromarray(tex).resize((80, 56)).resize(S.FRAME, Image.Resampling.BICUBIC))   # smooth detail
        a = np.zeros((S.FRAME[1], S.FRAME[0]), np.uint8)
        a[100:380, 200:460] = 255
        port = Image.fromarray(np.dstack([tex, a]), 'RGBA')
        s, o = (0.995, 0.955), (321.5, 240.5)
        rgb, _ = S.place(Image.fromarray(np.dstack([tex, np.full_like(a, 255)]), 'RGBA'), (640, 480), s, o)
        got_s, got_o, best = S.fit(rgb, port)
        self.assertAlmostEqual(got_s[0], s[0], delta=0.003)
        self.assertAlmostEqual(got_s[1], s[1], delta=0.003)
        self.assertAlmostEqual(got_o[0], o[0], delta=1.0)
        self.assertAlmostEqual(got_o[1], o[1], delta=1.0)
        self.assertLess(best, 2.0)

    def test_measure_at_a_given_placement(self):
        # a fighter too small to place the frame on its own (fewer than FIT_PIXELS pixels) is measured on the given placement
        game = np.zeros((480, 640, 3), np.float32)
        a = np.zeros((S.FRAME[1], S.FRAME[0]), np.uint8)
        a[200:212, 300:312] = 255
        port = Image.fromarray(np.dstack([np.full(a.shape + (3,), 40, np.uint8), a]), 'RGBA')
        excl = np.zeros((480, 640), bool)
        self.assertEqual(S.measure(game, port, None, [], excl)['fit'], 1e9)
        r = S.measure(game, port, None, [], excl, at=S.FIT_START)
        self.assertEqual(r['placed'], 'given')
        self.assertEqual((r['scale'], r['offset']), ([round(x, 4) for x in S.FIT_START[0]], list(S.FIT_START[1])))
        self.assertGreater(r['pixels'], 0)
        self.assertLess(r['pixels'], S.FIT_PIXELS)
        self.assertEqual(r['median_abs'], [float(S.SHOWN[40])] * 3)              # as the display copy shows it

    def test_measures_the_stage_where_no_fighter_is(self):
        # the scene picture's pixels under a trace of a fighter (or its shadow) in the port picture are left out
        rng = np.random.default_rng(2)
        tex = rng.integers(0, 200, (S.FRAME[1] // 8, S.FRAME[0] // 8, 3)).astype(np.uint8)
        rgb = np.asarray(Image.fromarray(tex).resize(S.FRAME, Image.Resampling.BICUBIC)).copy()
        scene = Image.fromarray(np.dstack([rgb, np.full(rgb.shape[:2], 255, np.uint8)]), 'RGBA')
        a = np.zeros(rgb.shape[:2], np.uint8)
        a[100:200, 100:300] = 1
        port = Image.fromarray(np.dstack([np.zeros_like(rgb), a]), 'RGBA')
        kept = np.asarray(S.scene_only(scene, port))
        self.assertEqual(int((kept[..., 3] == 0).sum()), 100 * 200)
        self.assertFalse(kept[150, 200, 3])
        self.assertTrue((kept[..., 3][a == 0] == 255).all())
        game, _ = S.place(Image.fromarray(np.where(a[..., None] > 0, 0, rgb).astype(np.uint8)).convert('RGBA'), (640, 480), *S.FIT_START)
        r = S.measure_scene(game, scene, port, np.zeros((480, 640), bool))
        self.assertLess(r['abs'], 1.0)
        self.assertGreater(r['pixels'], 200000)

    def test_glows_the_scene_of_a_glow_stage_alone(self):
        scene = Image.fromarray(np.full((S.FRAME[1], S.FRAME[0], 3), 90, np.uint8)).convert('RGBA')
        gc = S.glow_capture
        saved = gc.filter_record, gc.mask_alpha, gc.run
        seen = []
        try:
            def none(a4dir, slot):
                raise ValueError('no filter')
            gc.filter_record = none
            self.assertIs(S.glowed(scene, 1, 'a4'), scene)
            gc.filter_record = lambda a4dir, slot: dict(type=gc.GLOW + 1, cfg=[], params=[])
            self.assertIs(S.glowed(scene, 1, 'a4'), scene)                          # the haze
            gc.filter_record = lambda a4dir, slot: dict(type=gc.GLOW, cfg=[128, 0, 72, 2], params=[0.0, 0.0, 1.0])
            gc.mask_alpha = lambda mask, shape: np.full(shape, 7 if mask else 128, np.int64)

            def run(rgba, cfg, tint):
                seen.append((rgba.shape, int(rgba[0, 0, 3]), cfg))
                return dict(scene=rgba + 10)
            gc.run = run
            got = np.asarray(S.glowed(scene, 1, 'a4', 'mask.png'))
        finally:
            gc.filter_record, gc.mask_alpha, gc.run = saved
        self.assertEqual(seen, [((S.FRAME[1], S.FRAME[0], 4), 7, [128, 0, 72, 2])])
        self.assertEqual(got.shape, (S.FRAME[1], S.FRAME[0], 3))
        self.assertTrue((got == 100).all())

    def test_the_glow_lies_over_the_fighters_too(self):
        # regression: only the scene picture took the stage's soft glow; the fighters of 0291 (FIX 128) read 80 levels dark
        size = S.FRAME[1], S.FRAME[0]
        scene = Image.fromarray(np.full((*size, 3), 90, np.uint8)).convert('RGBA')
        lit = np.full((*size, 3), 90, np.uint8)
        lit[100:200] = 130
        fighters = np.zeros((*size, 4), np.uint8)
        fighters[50:250, 100:200] = (40, 60, 240, 255)
        got = np.asarray(S.with_glow(Image.fromarray(fighters, 'RGBA'), scene, Image.fromarray(lit)))
        self.assertEqual(got[150, 150].tolist(), [80, 100, 255, 255])       # + 40, held at 255
        self.assertEqual(got[60, 150].tolist(), [40, 60, 240, 255])         # no glow there
        self.assertTrue((got[..., 3] == fighters[..., 3]).all())

    def test_nudge_moves_a_small_fighter_by_a_pixel_at_most(self):
        # a small textured patch drawn 0.75 picture pixels left of the given placement is found there (1245 P2: (-0.75, 0.25)
        # took its medians from [6, 14.5, 11] to [2, 7, 5]); one 3 pixels off is not followed past NUDGE_MAX
        rng = np.random.default_rng(1)
        tex = rng.integers(0, 255, (16, 16, 3)).astype(np.uint8)
        a = np.zeros((S.FRAME[1], S.FRAME[0], 4), np.uint8)
        a[200:216, 300:316, :3] = tex
        a[200:216, 300:316, 3] = 255
        port = Image.fromarray(a, 'RGBA')
        at = ((1.0, 1.0), (320.0, 240.0))
        for dx, want in ((-0.75, -0.75), (-3.0, None)):
            rgb, m = S.place(port, (640, 480), at[0], (at[1][0] + dx, at[1][1]))
            game = np.where(m[..., None], rgb, 0).astype(np.float32)
            o = S.nudge(game, port, *at)
            if want is not None:
                self.assertAlmostEqual(o[0] - at[1][0], want, delta=0.25)
                self.assertLessEqual(abs(o[1] - at[1][1]), 0.25)
            else:
                self.assertLessEqual(max(abs(o[0] - at[1][0]), abs(o[1] - at[1][1])), S.NUDGE_MAX)
        # a fighter of fewer than NUDGE_PIXELS pixels keeps the given placement
        b = np.zeros_like(a)
        b[200:205, 300:305] = a[200:205, 300:305]
        small = Image.fromarray(b, 'RGBA')
        rgb, m = S.place(small, (640, 480), at[0], (at[1][0] - 0.75, at[1][1]))
        self.assertEqual(S.nudge(np.where(m[..., None], rgb, 0).astype(np.float32), small, *at), at[1])

    def test_place_shows_colours_as_the_displayed_picture(self):
        # regression: a saturated port pixel (255) against the game's 5-bit 248 read as +7 on the reddened pixels, and every
        # other one was compared without the end copy's rounding, which lifts the picture by 1.75 levels
        port = Image.fromarray(np.full((S.FRAME[1], S.FRAME[0], 4), (255, 100, 0, 255), np.uint8), 'RGBA')
        rgb, m = S.place(port, (640, 480), *S.FIT_START)
        self.assertEqual(rgb[240, 320].tolist(), [248.0, 102.0, 2.0])
        self.assertTrue(m[240, 320])

    def test_stats_report_the_port_minus_the_game(self):
        game = np.zeros((4, 4, 3), np.float32)
        rgb = game + np.array([30, 0, 0], np.float32)
        m = np.ones((4, 4), bool)
        st = S.stats(game, rgb, m)
        self.assertEqual(st['diff'], [30.0, 0.0, 0.0])
        self.assertEqual(st['pixels'], 16)


class Sides(unittest.TestCase):
    def test_side_pictures_split_the_fighters(self):
        import tempfile
        im = np.zeros((S.FRAME[1], S.FRAME[0], 4), np.uint8)
        im[10:20, 10:20] = (255, 0, 0, 255)                # P1
        im[30:40, 10:20] = (0, 255, 0, 255)                # P2
        im[50:60, 10:20] = (128, 128, 0, 255)              # an edge mixing both: neither
        im[70:80, 10:20] = (255, 0, 0, 128)                # not opaque: neither
        im[90:100, 10:20] = (210, 0, 90, 255)              # regression: an edge mixing P1 with the stage's blue: neither
        im[90:100, 30:40] = (0, 0, 255, 255)               # the stage
        with tempfile.TemporaryDirectory() as d:
            base = os.path.join(d, 'x')
            Image.fromarray(im, 'RGBA').save('%s_side_1.png' % base)
            both = S.sides(base, 1)
            assert both is not None
            p1, p2 = both
            self.assertIsNone(S.sides(base, 0))
        self.assertEqual((int(p1.sum()), int(p2.sum())), (100, 100))
        self.assertTrue(p1[15, 15] and p2[35, 15] and not (p1 | p2)[55, 15] and not p1[75, 15])
        self.assertFalse((p1 | p2)[90:100].any())
        port = Image.fromarray(np.full((S.FRAME[1], S.FRAME[0], 4), 255, np.uint8), 'RGBA')
        self.assertEqual(int((np.asarray(S.only(port, p2))[..., 3] == 255).sum()), 100)


def mat(m: np.ndarray) -> str:
    return base64.b64encode(np.asarray(m, '<f4').tobytes()).decode()


class Overlays(unittest.TestCase):
    def test_frame_point_projects_like_the_gs(self):
        fx, fy = 679.448, 634.15                     # render context +0x454: x' = -fx x + 2048 z, y' = -fy y + 2048 z, w = z
        proj = np.zeros((4, 4))
        proj[0, 0], proj[1, 1], proj[2, 0], proj[2, 1], proj[2, 3] = -fx, -fy, 2048, 2048, 1
        data = dict(picture_view=mat(np.eye(4)), proj=mat(proj))
        at = S.frame_point(data, [1.0, 0.5, 10.0, 1.0])
        assert at is not None
        x, y = at
        self.assertAlmostEqual(x, 320 - fx * 0.1, places=3)
        self.assertAlmostEqual(y, 224 - fy * 0.05, places=3)
        self.assertIsNone(S.frame_point(data, [0.0, 0.0, -1.0, 1.0]))

    def test_white_texts_grow_and_the_flash_is_a_disc(self):
        game = np.zeros((480, 640, 3), np.float32)
        game[50, 50] = 255                           # a white text pixel
        m = S.overlays(game, [(400.0, 300.0)])
        half = S.WHITE_GROW // 2
        self.assertTrue(m[50 + half, 50 - half] and not m[50 + half + 1, 50])
        self.assertTrue(m[300, 400 + S.HIT_RADIUS - 1] and not m[300, 400 + S.HIT_RADIUS])
        self.assertFalse(m[200, 200])


class ProfilePanel(unittest.TestCase):
    """The attract bout's profile panel (A10 FUN_001ebdc0): its task in a state and the frame it draws over."""

    @staticmethod
    def task(ee: bytearray, at: int, fid: int, slides: tuple, free: bool = False, dead: int = 0,
             update: int = S.PANEL_UPDATE) -> None:
        struct.pack_into('<I', ee, at + S.T_UPDATE, update)
        struct.pack_into('<H', ee, at + S.T_FLAGS, S.T_FREE if free else 0)
        ee[at + S.T_DEAD] = dead
        struct.pack_into('<ii', ee, at + S.PANEL_ID, fid, 2)
        struct.pack_into('<3f', ee, at + S.PANEL_SLIDES, *slides)

    def test_the_live_task_is_the_panel(self):
        ee = bytearray(S.LANGUAGE + 0x100)
        self.task(ee, 0x1000, 26, (1, 1, 1), free=True)       # a freed record, then a dead one, then the live one
        self.task(ee, 0x2000, 30, (1, 1, 1), dead=1)
        self.task(ee, 0x3000, 34, (1.0, 0.5, 0.25))
        p = S.profile_panel(bytes(ee))
        assert p is not None
        self.assertEqual((p['task'], p['kind'], p['id'], p['state'], p['slides'], p['language']),
                         (0x3000, 'PROFILE', 34, 2, [1.0, 0.5, 0.25], 0))
        self.assertIsNone(S.profile_panel(bytes(S.LANGUAGE + 0x100)))
        k = bytearray(S.LANGUAGE + 0x100)
        self.task(k, 0x2000, 37, (1, 1, 1), update=S.PANEL_K_UPDATE)    # the Legend boss bout's P1 (FUN_001ec3b8)
        boss = S.profile_panel(bytes(k))
        assert boss is not None
        self.assertEqual(boss['kind'], 'PROFILEK')

    def test_boxes_follow_the_layout_and_the_slides(self):
        shown = S.panel_boxes(dict(slides=[1.0, 1.0, 1.0], language=0))
        # the name, line and reading right-aligned at x 320; the rows from the labels (x 32) to 17 glyphs after the values (x 128)
        self.assertEqual(shown, [(0.0, 226, 326.0, 294), (26.0, 290, 128 + 20 * 17 + 6, 388)])
        # the name not in yet; the labels and values half way (x 32 - 80, 128 - 16)
        self.assertEqual(S.panel_boxes(dict(slides=[0.0, 0.5, 0.5], language=0)), [(-54.0, 290, 112 + 340 + 6, 388)])
        # English: the values from x 192 to Zasalamel's birthplace's end, x 615
        self.assertEqual(S.panel_boxes(dict(slides=[1.0, 1.0, 1.0], language=1))[1][2], 615 + 6)
        self.assertEqual(S.panel_boxes(dict(slides=[1.0, 1.0, 0.0], language=1))[1][2], 615 - 32 + 6)
        self.assertEqual(S.panel_boxes(None), [])

    def test_profilek_boxes(self):
        # the names and line as PROFILE's; the boxes, medal and trophy (x -12 .. 217, y 296 .. 404); the Diagram about (506, 314)
        shown = S.panel_boxes(dict(kind='PROFILEK', slides=[1.0, 1.0, 1.0], language=1))
        self.assertEqual(shown, [(0.0, 226, 326.0, 294), (-18.0, 290, 223.0, 410), (398.0, 226, 614.0, 426)])
        # b at 0: the boxes 160 left; c at 0: the Diagram 320 right, off the frame
        out = S.panel_boxes(dict(kind='PROFILEK', slides=[1.0, 0.5, 0.0], language=1))
        self.assertEqual(out[1], (-98.0, 290, 143.0, 410))
        self.assertEqual(len(out), 2)

    def test_mask_places_the_boxes_on_the_picture(self):
        panel = dict(slides=[1.0, 0.0, 0.0], language=0)     # the name's box alone: frame (0 .. 326, 226 .. 294)
        m = S.panel_mask(panel, (640, 480), (1.0, 0.5), (320.0, 240.0))
        ys, xs = np.nonzero(m)
        self.assertEqual((xs.min(), xs.max(), ys.min(), ys.max()), (0, 325, 241, 274))   # y: 240 + 0.5 (226 - 224) .. ceil(275)


class GlowedEffects(unittest.TestCase):
    """`glowed` with what the game's effects add to the frame (`fx`)."""

    SIZE = (640, 448)
    REC = dict(type=S.glow_capture.GLOW, cfg=[128, 0, 72, 1], params=[0.0, 0.0, 1.0])

    def lit(self, fx):
        with mock.patch.object(S.glow_capture, 'filter_record', lambda a4dir, slot: self.REC):
            return np.asarray(S.glowed(Image.new('RGB', self.SIZE), 0, '', fx=fx)).astype(int)

    def test_the_glow_blurs_the_effects_and_leaves_them_out_of_the_scene(self):
        # Regression: the glow ran on the scene without the effects, so the pixels beside a bright trail stayed too dark
        fx = np.zeros(self.SIZE[::-1] + (3,))
        fx[200:240, 300:340] = 120.0
        black = self.lit(None)
        self.assertEqual(int(black.max()), 0)                       # a black scene has no glow
        out = self.lit(fx)
        self.assertGreater(int(out[220, 342].min()), 0)             # beside the effect: its light
        self.assertLessEqual(int(out[220, 320].max()), 120)         # on it: what the glow adds, not the effect itself
        self.assertEqual(int(out[20, 20].max()), 0)                 # far away: nothing


class LostPacketsTest(unittest.TestCase):
    """`effects`: the mask of a packet the next frame wrote over."""

    def change(self, lost):
        maps = {True: np.array([[9.0, 0.0]]), False: np.array([[0.0, 7.0]])}         # the picture's packets, the newest records
        with mock.patch.object(S.draw_records, 'picture', lambda d, p, z, back=False: (maps[back] * 2, maps[back], dict(lost=lost))):
            add, change = S.effects({}, {}, '')
        self.assertEqual(add.tolist(), (change * 2).tolist())
        return change.tolist()

    def test_a_lost_triangle_brings_the_newest_records_in(self):
        # Regression: s0310_900 P2 was compared under a weapon trail whose vertices were gone (13.3 / 11 levels off, now 8.7 / 8)
        self.assertEqual(self.change(0), [[9.0, 0.0]])
        self.assertEqual(self.change(3), [[9.0, 7.0]])


class HazeTest(unittest.TestCase):
    """The distortion haze over the compared pictures (`haze_packet`, `haze_change`)."""
    REC = dict(type=S.glow_capture.HAZE, cfg=[128, S.glow_capture.MODE_MIX, 11, 29], params=[0.0] * 7 + [1.0])

    def packet(self, current):
        ee, at = bytearray(0x100), []
        for k in range(3):                                          # three buffers, node (4, 3) moved k texels to the right
            off = np.zeros((29, 11, 2))
            off[3, 4, 0] = k / 1024
            at.append(len(ee))
            ee += warp_packet(off)
            ee += bytes(-len(ee) % 16)
        gc, task = S.glow_capture, len(ee)
        ee += bytes(0x100)
        struct.pack_into('<3I', ee, task + gc.HAZE_TASK_PACKETS, *at)
        struct.pack_into('<I', ee, task + gc.HAZE_TASK_CURRENT, at[current])
        with mock.patch.object(gc, 'filter_record', lambda a4dir, slot: self.REC):
            return S.haze_packet(bytes(ee), 'a4', 310)

    def test_the_picture_drew_the_packet_before_the_current_one(self):
        for current, want in ((0, 2), (1, 0), (2, 1)):
            h = self.packet(current)
            st = np.frombuffer(base64.b64decode(h['st']), '<f4').reshape(h['shape'])
            self.assertAlmostEqual((st[3, 4, 0, 0] - 4 * 0.0625 - 1 / 2048) * 1024, want, places=2)
        self.assertEqual((h['fix'], h['mode'], h['tint'][:3]), (128, S.glow_capture.MODE_MIX, [128, 128, 128]))
        for rec in (dict(self.REC, type=S.glow_capture.GLOW), None):
            def record(a4dir, slot, rec=rec):
                if rec is None:
                    raise ValueError('no filter')
                return rec
            with mock.patch.object(S.glow_capture, 'filter_record', record):
                self.assertIsNone(S.haze_packet(b'', 'a4', 1))

    def test_the_haze_bends_the_fighters_with_the_scene(self):
        # Regression: 0310's and 0400's pictures were compared without their haze, 5 .. 11 levels off the game's (now 2 .. 3)
        off = np.zeros((29, 11, 2))
        off[..., 0] = 8 / 1024                                      # the whole grid reads 8 texels to the right
        (m,) = S.glow_capture.warp_meshes(warp_packet(off), 11, 29)
        haze = dict(st=S.b64(m['st'].astype('<f4').tobytes()), shape=list(m['st'].shape), x=list(m['x']), y=list(m['y']), fix=128,
                    mode=S.glow_capture.MODE_MIX, tint=[128] * 4)
        w, h = S.FRAME
        scene = Image.fromarray(np.full((h, w, 3), 90, np.uint8)).convert('RGBA')
        px = np.zeros((h, w, 4), np.uint8)
        px[50:250, 100:200] = (40, 60, 240, 255)
        port = Image.fromarray(px, 'RGBA')
        d = S.haze_change(port, scene, haze)
        got, stage = np.asarray(S.changed(port, d)), np.asarray(S.changed(scene, d))
        self.assertEqual(got[100, 150].tolist(), [40, 60, 240, 255])
        self.assertEqual(got[100, 195].tolist(), [90, 90, 90, 255])                 # the scene's colour from 8 pixels on
        self.assertEqual(stage[100, 95].tolist(), [40, 60, 240, 255])               # and the fighter's before its left edge
        self.assertTrue((got[..., 3] == px[..., 3]).all())
        fx = np.zeros((h, w, 3))
        fx[100, 158] = 50                                           # an effect: the haze moves it too
        self.assertEqual((S.haze_change(port, scene, haze, fx) - d)[100, 148:160, 0].tolist(), [0, 0, 50] + [0] * 7 + [-50, 0])


@unittest.skipUnless(os.environ.get('SC3_STATE_RENDER'), 'SC3_STATE_RENDER not set')
class GameStates(unittest.TestCase):
    """The port's fighters (render_state.gd on the saved state) against the game's picture, each fighter on the array the
    picture shows (`DRAWN_AGE`) and fitted on its own (`sides`), without the game's overlays (HUD texts, the hit's flash about
    the strong light): every pixel of a fighter that fits well, and the pixels the strong hit's light reddens in the port
    (`red`)."""

    def test_fighters_colours_equal_the_games(self):
        sides, reds = 0, 0
        for path in os.environ['SC3_STATE_RENDER'].split(','):
            res = S.compare(path, a4dir=os.environ.get('SC3_A4_DIR'))
            self.assertEqual([r['age'] for r in res], list(range(S.AGES)),
                             '%s: no port pictures (run remake/tests/render_state.gd)' % path)
            self.assertTrue(all('sides' in r for r in res), '%s: no side pictures (run remake/tests/render_state.gd)' % path)
            scene = res[S.DRAWN_AGE].get('scene')
            if scene and scene['pixels'] and os.environ.get('SC3_A4_DIR'):      # without the a4 files no soft glow
                with self.subTest(scene=os.path.basename(path)):
                    print('%s scene: %s' % (os.path.basename(path), scene))
                    self.assertLess(max(scene['median_abs']), SCENE_MEDIAN_TOL)
            for side, r in enumerate(res[S.DRAWN_AGE]['sides']):
                name = '%s P%d' % (os.path.basename(path), side + 1)
                print('%s: %s' % (name, r))
                with self.subTest(fighter=name):   # every fighter is checked; one off does not hide the others
                    if not r['pixels']:
                        continue                    # off the screen or under the overlays
                    sides += 1
                    self.assertLess(r['fit'], FIT_TOL, name)
                    self.assertLess(max(r['median_abs']), MEDIAN_TOL, name)
                    red = r.get('red')
                    if not red or red['pixels'] < MIN_RED:
                        continue
                    reds += 1
                    self.assertEqual(min(res, key=lambda x: x['sides'][side]['fit'])['age'], S.DRAWN_AGE,
                                     '%s: another age fits better' % name)
                    self.assertLess(max(map(abs, red['median_diff'])), RED_MEDIAN_TOL, name)
                    self.assertLess(abs(red['lit_share'] - 1), LIT_SHARE_TOL, '%s: the game shows %s of the red' % (name, red['lit_share']))
        self.assertGreater(sides, 0, 'no fighter to compare')
        self.assertGreater(reds, 0, 'no fighter with %d reddened pixels outside the overlays' % MIN_RED)


if __name__ == '__main__':
    unittest.main()
