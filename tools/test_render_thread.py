"""The port under Godot's render thread apart, `--render-thread separate` (remake/README.md "Speed").

    SC3_RENDER_THREAD=0428,0310 python3 -I -W error tools/test_render_thread.py

Opt-in, with a display: SC3_RENDER_THREAD=<stage ids of remake/assets, comma-separated> (0428 has the soft glow StageGlow,
0310 the distortion grid StageHaze; the fighters are `make import`'s).  For each stage the viewer's training bout is drawn at
a fixed step once with the renderer on the main thread and once on a thread of its own: the two pictures are equal, the
first run prints no error, and the second none but the engine's own (ENGINE_NOISE).  GODOT=<the engine's binary> as in the
Makefile.

Regression: the compositor effects (GammaFrame, StageGlow, StageHaze) freed their rendering-device objects on the main
thread, which the device refuses once the renderer has a thread of its own ("free_rid can only be called from the render
thread", then the RIDs leaked at exit).  StageHaze's render callback also read the grid the main thread steps (a race found
in the code, no torn picture was caught: `StageHaze.publish`, remake/tests/test_stage_filter.gd).

Pictures that differed now and then were the keyboard's, not the thread's: the viewer's window takes the focus, and what was
typed meanwhile played the bout.  24 runs on 0291 and 0102 (2026-12-22): keys pressed under either thread model change the
picture, by the same pixels under both; without keys, or with the devices out (`Pad.unplug`, which `--screenshot` does since),
every run of a stage gives one picture (remake/tests/test_pad.gd).
"""
from __future__ import annotations

import os
import subprocess
import tempfile
import unittest

from PIL import Image, ImageChops

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PROJECT = os.path.join(ROOT, 'remake')
GODOT = os.environ.get('GODOT', '/Applications/Godot.app/Contents/MacOS/Godot')
SHOT_FRAMES = 400                       # drawn frames before the picture: the bout's entrances, then the fight
TIMEOUT = 180                           # seconds a run may take

# What Godot 4.7 prints on its own with the render thread apart, the project's scripts aside: its exit path, and a Label
# with a font outline (the viewer's debug label) whose glyph pages it updates late.
ENGINE_NOISE = (
    'This function (finalize) can only be called from the render thread.',
    'Condition "p_image.is_null() || p_image->is_empty()" is true.',
)


def run_viewer(stage: str, thread: str, shot: str) -> list[str]:
    """Draw the viewer's training bout on `stage` under the thread model `thread` into `shot`; its ERROR lines.
    On top of the other windows, as macOS slows a covered window's frames."""
    cmd = [GODOT, '--path', PROJECT, '--always-on-top', '--fixed-fps', '60', '--render-thread', thread, 'res://viewer/viewer.tscn', '--',
           '--training', '--camera=bout', '--sound=off', f'--stage=res://assets/stage_{stage}.glb',
           f'--screenshot={shot}', f'--shot-frames={SHOT_FRAMES}']
    done = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=TIMEOUT, check=False)
    return [line.strip() for line in done.stdout.splitlines() if 'ERROR' in line]


@unittest.skipUnless(os.environ.get('SC3_RENDER_THREAD'), 'SC3_RENDER_THREAD not set (stage ids, needs a display)')
class RenderThread(unittest.TestCase):
    def test_same_picture_and_no_errors(self) -> None:
        for stage in os.environ['SC3_RENDER_THREAD'].split(','):
            with self.subTest(stage=stage), tempfile.TemporaryDirectory() as tmp:
                self.assertTrue(os.path.exists(os.path.join(PROJECT, 'assets', f'stage_{stage}.glb')), 'the stage glb')
                shots = {t: os.path.join(tmp, f'{t}.png') for t in ('safe', 'separate')}
                errors = {t: run_viewer(stage, t, shots[t]) for t in shots}
                self.assertEqual(errors['safe'], [], 'the renderer on the main thread: no error')
                own = [e for e in errors['separate'] if not any(n in e for n in ENGINE_NOISE)]
                self.assertEqual(own, [], 'the render thread apart: no error but the engine\'s own')
                with Image.open(shots['safe']) as a, Image.open(shots['separate']) as b:
                    self.assertEqual(a.size, b.size)
                    self.assertIsNone(ImageChops.difference(a.convert('RGB'), b.convert('RGB')).getbbox(),
                                      'the same picture under both thread models')


if __name__ == '__main__':
    unittest.main()
