#!/usr/bin/env python3
"""Unit tests for tools/state_capture.py (synthetic data, no emulator), and with SC3_STATE_RENDER the port's pictures of saved
game states against the game's (remake/tests/render_state.gd; docs/formats/motion-commands.md 5 "The strong hit's light").

    python3 -I tools/test_state_capture.py
    SC3_STATE_RENDER=<abs paths of extracted state json files, comma-separated> python3 -I tools/test_state_capture.py
"""
import base64
import os
import struct
import sys
import unittest

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import state_capture as S  # noqa: E402

# a fighter pixel of the port may differ from the game's by this much in the median per channel, on the states that fit well
# (the 8-bit picture, the PS2's dithering, bilinear texels on both sides, the fit's 2D placement of a frame whose camera is a
# frame older than the state's view matrix); the redness of the strong hit's light showed as +40 .. +90 on R alone before the
# light's evaluation equalled the game's
MEDIAN_TOL = 14.0
FIT_CLEAN = 16.0                         # a state that fits this well is compared on every fighter pixel
FIT_MAX = 25.0                           # a worse fit: the game's picture is the effects' (shock wave), not the fighters'
RED_MEDIAN_TOL = 6.0                     # the median difference of the reddened pixels, per channel
LIT_SHARE_TOL = 0.1                      # the median share of the port's added red the game shows, about 1
MIN_RED = 1000                           # reddened pixels outside the overlays for the redness to be compared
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
        from unittest import mock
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
        saved = (S.draw_records.stage_file, S.stage_files, S.stage_layout, S.a4_parse.node_streams, dict(S._STAGE_FILES))
        try:
            S._STAGE_FILES.clear()
            S.draw_records.stage_file = lambda e: dict(base=base, pack=0x200, footer=footer, stamp=base64.b64encode(m[footer:footer + 32]).decode())
            S.stage_files = lambda a4dir: {102: (bytes(m), dict(footer=footer))}
            S.stage_layout = lambda mm, h: dict(arrays={})
            S.a4_parse.node_streams = lambda mm, h: (None, None, nodes)
            got = S.stage_nodes(bytes(ee), 'a4')
        finally:
            S.draw_records.stage_file, S.stage_files, S.stage_layout, S.a4_parse.node_streams = saved[:4]
            S._STAGE_FILES.clear()
            S._STAGE_FILES.update(saved[4])
        assert got is not None
        self.assertEqual((got['slot'], got['base']), (102, base))
        self.assertEqual(list(got['world']), ['64'])
        self.assertEqual(struct.unpack('<16f', base64.b64decode(got['world']['64'])), tuple(float(i) for i in range(16)))
        self.assertEqual(got['weight'], {'128': 1.0, '132': 0.0})
        self.assertEqual(got['arrays'], {'192': 0x180})
        self.assertEqual(got['mem'], {'256': base64.b64encode(bytes(range(0xc0))).decode()})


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
        self.assertEqual(r['median_abs'], [40.0, 40.0, 40.0])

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

    def test_place_caps_colours_at_the_frame_buffers_top(self):
        # regression: a saturated port pixel (255) against the game's 5-bit 248 read as +7 on the reddened pixels
        port = Image.fromarray(np.full((S.FRAME[1], S.FRAME[0], 4), (255, 100, 0, 255), np.uint8), 'RGBA')
        rgb, m = S.place(port, (640, 480), *S.FIT_START)
        self.assertEqual(rgb[240, 320].tolist(), [S.FB_MAX, 100.0, 0.0])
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


@unittest.skipUnless(os.environ.get('SC3_STATE_RENDER'), 'SC3_STATE_RENDER not set')
class GameStates(unittest.TestCase):
    """The port's fighters (render_state.gd on the saved state) against the game's picture, each fighter on the array the
    picture shows (`DRAWN_AGE`) and fitted on its own (`sides`), without the game's overlays (HUD texts, the hit's flash about
    the strong light): every pixel of a fighter that fits well, and the pixels the strong hit's light reddens in the port
    (`red`)."""

    def test_fighters_colours_equal_the_games(self):
        clean, reds = 0, 0
        for path in os.environ['SC3_STATE_RENDER'].split(','):
            res = S.compare(path, a4dir=os.environ.get('SC3_A4_DIR'))
            self.assertEqual([r['age'] for r in res], list(range(S.AGES)),
                             '%s: no port pictures (run remake/tests/render_state.gd)' % path)
            self.assertTrue(all('sides' in r for r in res), '%s: no side pictures (run remake/tests/render_state.gd)' % path)
            for side, r in enumerate(res[S.DRAWN_AGE]['sides']):
                name = '%s P%d' % (os.path.basename(path), side + 1)
                print('%s: %s' % (name, r))
                with self.subTest(fighter=name):   # every fighter is checked; one off does not hide the others
                    if r['fit'] > FIT_MAX:
                        continue                    # on its own placement or both fighters' (912 P2's 3 pixels beside the PROFILE panel)
                    if r['placed'] == 'given':
                        # too few pixels outside the overlays to place the frame: both fighters' placement, every pixel compared
                        for c in range(3 if r['pixels'] else 0):
                            self.assertLess(r['median_abs'][c], MEDIAN_TOL, '%s channel %d median %s' % (name, c, r['median_abs']))
                        continue
                    if r['fit'] <= FIT_CLEAN:
                        clean += 1
                        for c in range(3):
                            self.assertLess(r['median_abs'][c], MEDIAN_TOL, '%s channel %d median %s' % (name, c, r['median_abs']))
                    red = r.get('red')
                    if not red or red['pixels'] < MIN_RED:
                        continue
                    reds += 1
                    self.assertEqual(min(res, key=lambda x: x['sides'][side]['fit'])['age'], S.DRAWN_AGE,
                                     '%s: another age fits better' % name)
                    for c in range(3):
                        self.assertLess(abs(red['median_diff'][c]), RED_MEDIAN_TOL,
                                        '%s reddened channel %d median %s' % (name, c, red['median_diff']))
                    self.assertLess(abs(red['lit_share'] - 1), LIT_SHARE_TOL, '%s: the game shows %s of the red' % (name, red['lit_share']))
        self.assertGreater(clean, 0, 'no fighter fits within %s' % FIT_CLEAN)
        self.assertGreater(reds, 0, 'no fighter with %d reddened pixels outside the overlays' % MIN_RED)

if __name__ == '__main__':
    unittest.main()
