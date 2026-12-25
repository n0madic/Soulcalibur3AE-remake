#!/usr/bin/env python3
"""Tests for convert.py (planning, error capture, manifest / golden verification).  Run: python3 -I tools/test_convert.py"""
import csv
import json
import os
import shutil
import struct
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import convert as C  # noqa: E402
import sc3_gltf as S  # noqa: E402


class ConvertTests(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()

    def tearDown(self):
        shutil.rmtree(self.dir)

    def test_plan_skips_non_stage_files(self):
        os.makedirs(os.path.join(self.dir, 'a4'))
        with open(os.path.join(self.dir, 'a4', '0001.bin'), 'wb') as f:
            f.write(b'not a container' * 4)
        jobs, skipped = C.plan(self.dir)
        self.assertEqual(jobs, [])
        self.assertEqual(len(skipped), 1)

    def test_plan_lists_the_select_files(self):
        # the select's UI bundle a2/0037, its 3D backgrounds 0038 .. 0040 (not 0041: a mode the arcade never stores); its motions
        # need CHAR block 0's skeleton and the common set's KH11, so without a5 they are reported as skipped
        # the system fonts come from the executable next to root.olk (<ex>/../iso/SC3AC10.BIN), skipped without it
        ex = os.path.join(self.dir, 'ex')
        os.makedirs(os.path.join(ex, 'a2'))
        for s in (17, 37, 38, 40, 41):
            with open(os.path.join(ex, 'a2', '%04d.bin' % s), 'wb') as f:
                f.write(b'\0' * 16)
        jobs, skipped = C.plan(ex, only=('select',))
        self.assertEqual([(k, rel) for k, _, rel, _ in jobs], [('select_ui', 'select/select_ui.glb'),
                                                                ('stage', 'select/select_bg_0038.glb'),
                                                                ('stage', 'select/select_bg_0040.glb')])
        self.assertEqual([s['reason'] for s in skipped], ['select motions: no CHAR file of block 0 or no common set',
                                                          'system fonts, texts, the kanji font and the shadow volumes: no SC3AC10.BIN next to root.olk '
                                                          '(convert.py iso)'])
        os.makedirs(os.path.join(self.dir, 'iso'))
        exe = os.path.join(self.dir, 'iso', C.EXE)
        with open(exe, 'wb') as f:
            f.write(b'\0' * 16)
        jobs, _ = C.plan(ex + os.sep, only=('select',))
        self.assertEqual(jobs[1], ('sys_font', exe, 'select/sys_font.glb', None))
        self.assertEqual(jobs[2], ('text_bank', exe, 'select/text_bank.glb', None))      # its text banks (docs/04 4.1)
        self.assertEqual(jobs[3], ('results_ui', exe, 'select/results_ui.glb', None))    # its results' sprite pack (0x469560)
        # the fighters' and weapons' shadow-volume records (docs/05 3 "Shadows")
        self.assertEqual(jobs[4], ('shadow_volumes', exe, 'select/shadow_volumes.glb', None))
        # the second text engine's font: a2/0017's atlas with the executable's code tables (docs/05 4.3)
        self.assertEqual(jobs[5], ('kanji_font', os.path.join(ex, 'a2', '0017.bin'), 'select/kanji_font.glb', exe))
        os.remove(os.path.join(ex, 'a2', '0037.bin'))           # the fonts need the executable, not the UI bundle
        jobs, _ = C.plan(ex, only=('select',))
        self.assertIn(('sys_font', exe, 'select/sys_font.glb', None), jobs)

    def test_plan_lists_the_hud_and_the_screens(self):
        # the battle HUD's pack a2/0005 (chunk 3, docs/05 4.4), the attract loop's logos a2 0x2e / 0x30 / 0x60 and the battle
        # load's VS pictures 0x35 / 0x47 / 0x48 with its light table a2/0003 (docs/03 2.4.1) and the mode select's sheet a2/0022
        # in one glb
        ex = os.path.join(self.dir, 'ex')
        os.makedirs(os.path.join(ex, 'a2'))
        for s in (3, 5, 0x2e, 0x60, 0x35, 0x32, 0x33, 0x16, 0x76, 0x1e):
            with open(os.path.join(ex, 'a2', '%04d.bin' % s), 'wb') as f:
                f.write(b'\0' * 16)
        jobs, _ = C.plan(ex, only=('select',))
        a2 = os.path.join(ex, 'a2')
        self.assertIn(('hud', os.path.join(a2, '0005.bin'), 'select/hud.glb', None), jobs)
        self.assertIn(('screens', {0x2e: os.path.join(a2, '0046.bin'), 0x60: os.path.join(a2, '0096.bin'), 0x35: os.path.join(a2, '0053.bin'),
                                   0x32: os.path.join(a2, '0050.bin'), 0x33: os.path.join(a2, '0051.bin'),      # scene 0x10's
                                   0x16: os.path.join(a2, '0022.bin'), 0x76: os.path.join(a2, '0118.bin'),  # and the sprite sheets
                                   0x1e: os.path.join(a2, '0030.bin')},
                       'select/screens.glb', os.path.join(a2, '0003.bin')), jobs)     # with the VS light table (FUN_001ea6a8(1))
        self.assertEqual(C._source({0x60: os.path.join(a2, '0096.bin'), 0x2e: os.path.join(a2, '0046.bin')}),
                         'a2/0046.bin, a2/0096.bin')

    def test_plan_lists_the_word_lists_and_the_parchments(self):
        # the name entry's word lists a2 0267 .. 0270 (all four or none) and the results' parchments a2 0348 .. 0374
        ex = os.path.join(self.dir, 'ex')
        os.makedirs(os.path.join(ex, 'a2'))
        a2 = os.path.join(ex, 'a2')
        for s in (0x10b, 0x10c, 0x10d, 0x10e, 0x15c, 0x176):
            with open(os.path.join(a2, '%04d.bin' % s), 'wb') as f:
                f.write(b'\0' * 16)
        jobs, _ = C.plan(ex, only=('select',))
        lists = [os.path.join(a2, '%04d.bin' % n) for n in (267, 268, 269, 270)]
        self.assertIn(('word_lists', lists, 'select/word_filter.glb', None), jobs)
        self.assertEqual(C._source(lists), 'a2/0267.bin, a2/0268.bin, a2/0269.bin, a2/0270.bin')
        scr = [j for j in jobs if j[0] == 'screens'][0]
        self.assertEqual(sorted(scr[1]), [0x15c, 0x176])
        os.remove(lists[0])
        self.assertFalse([j for j in C.plan(ex, only=('select',))[0] if j[0] == 'word_lists'])

    def test_plan_lists_the_ending_scenes(self):
        # the Standard ending's a3 scenes 0x4b / 0x4c (a3/0075, 0076) and the martial-arts demos 0xa0 / 0xa1 (a3/0160, 0161) on
        # CHAR block 0's skeleton (a5/0008); without it they are reported as skipped, and a3's other scenes are not exported
        ex = os.path.join(self.dir, 'ex')
        for d, slots in (('a3', (0x4b, 0x4c, 0x4d)), ('a5', ())):
            os.makedirs(os.path.join(ex, d))
        for s in (0x4b, 0x4c, 0x4d, 0x9f, 0xa0, 0xa1):
            with open(os.path.join(ex, 'a3', '%04d.bin' % s), 'wb') as f:
                f.write(b'\0' * 16)
        jobs, skipped = C.plan(ex, only=('select',))
        self.assertEqual([j for j in jobs if j[0] == 'ending'], [])
        self.assertEqual([s['reason'] for s in skipped if 'scene: no CHAR' in s['reason']],
                         ['ending scene: no CHAR file of block 0'] * 2 + ['exhibition scene: no CHAR file of block 0'] * 2)
        char = os.path.join(ex, 'a5', '%04d.bin' % C.CHAR_FIRST)
        with open(char, 'wb') as f:
            f.write(struct.pack('<III', 1, 0x80, 0x80) + bytes(0x80 - 12))   # an empty one-chunk container (the plan classifies every a5 file)
        jobs, _ = C.plan(ex, only=('select',))
        self.assertEqual([(rel, extra) for k, _, rel, extra in jobs if k == 'ending'],
                         [('select/ending_0075.glb', char), ('select/ending_0076.glb', char),
                          ('select/exhibition_0160.glb', char), ('select/exhibition_0161.glb', char)])

    def test_plan_lists_the_staff_roll(self):
        # the staff roll's script a2/0303, its logos a2/0304 and the slide pictures of a Standard run a2/0305 .. 0316 (the next set,
        # a2/0317 .., belongs to a console mode) in one glb; without the script or the logos no job
        ex = os.path.join(self.dir, 'ex')
        a2 = os.path.join(ex, 'a2')
        os.makedirs(a2)
        for s in (303, 304, 305, 316, 317):
            with open(os.path.join(a2, '%04d.bin' % s), 'wb') as f:
                f.write(b'\0' * 16)
        jobs, _ = C.plan(ex, only=('select',))
        staff = [j for j in jobs if j[0] == 'staff']
        self.assertEqual([(j[2], sorted(j[1])) for j in staff], [('select/staff_roll.glb', [303, 304, 305, 316])])
        self.assertEqual(C._source(staff[0][1]), 'a2/0303.bin, a2/0304.bin, a2/0305.bin, a2/0316.bin')
        os.remove(os.path.join(a2, '0304.bin'))
        self.assertFalse([j for j in C.plan(ex, only=('select',))[0] if j[0] == 'staff'])

    def test_plan_lists_the_effect_sets(self):
        # the EFFECT pool's set a2/0000 with the trails' palettes and the weapon glare's a2/0006 without (model.md 5.10)
        ex = os.path.join(self.dir, 'ex')
        os.makedirs(os.path.join(ex, 'a2'))
        for s in (0, 6):
            with open(os.path.join(ex, 'a2', '%04d.bin' % s), 'wb') as f:
                f.write(b'\0' * 16)
        jobs, _ = C.plan(ex, only=('effects',))
        self.assertEqual([(k, rel, x) for k, _, rel, x in jobs], [('fx', 'effects/fx_0000.glb', C.sc3_gltf.FX_PALETTE_SPRITES),
                                                                  ('fx', 'effects/fx_0006.glb', ())])

    def test_plan_passes_the_intro_track(self):
        # a stage slot K takes the camera tracks of slot K + 1 (the stage intro, director mode 1) and K + 3 (the panorama, mode
        # 0xd) along (stage-geometry.md 7)
        a4 = os.path.join(self.dir, 'a4')
        os.makedirs(a4)
        stage = struct.pack('<13I', 11, *([0x80] * 12)) + b'\0' * (0x80 - 52)      # an empty 11-chunk container
        for s, data in ((0, stage), (1, b'track' * 8), (14, stage), (17, b'track' * 8)):
            with open(os.path.join(a4, '%04d.bin' % s), 'wb') as f:
                f.write(data)
        jobs, skipped = C.plan(self.dir, only=('stages',))
        self.assertEqual([(rel, x) for _, _, rel, x in jobs], [('stages/stage_0000.glb', (os.path.join(a4, '0001.bin'), None)),
                                                               ('stages/stage_0014.glb', (None, os.path.join(a4, '0017.bin')))])
        self.assertEqual(len(skipped), 2)                                          # the two tracks are not stages

    @unittest.skipUnless(os.environ.get('SC3_ISO_DIR'), 'set SC3_ISO_DIR (the folder of voice.afs) to export real lines')
    def test_voice_jobs_narrator(self):
        # the battle start's narrator lines: voice.afs 24800 + n as audio/voice_NNNNN.wav, no lip sync (docs/03 2.4.1)
        os.makedirs(os.path.join(self.dir, 'audio'))
        res = C.voice_jobs(os.environ['SC3_ISO_DIR'], self.dir, slots=(), narrator=range(0x16, 0x18))
        self.assertEqual([r['rel'] for r in res], ['audio/voice_24822.wav', 'audio/voice_24823.wav'])
        with open(os.path.join(self.dir, 'audio', 'voice_24822.wav'), 'rb') as f:
            self.assertEqual(f.read(4), b'RIFF')

    def test_jingle_job(self):
        # the battle load's jingle: a2/0005 chunk 11 (an ADX clip) -> audio/jingle.wav (docs/05 5.1); a missing slot is an error
        adx = bytearray(0x20 + 18)
        adx[0:2] = b'\x80\x00'
        adx[2:0x14] = struct.pack('>HBBBBIIHBB', 0x1c, 3, 18, 4, 1, 24000, 32, 500, 3, 0)
        adx[0x1a:0x20] = b'(c)CRI'
        parts = [b''] * C.JINGLE_CHUNK + [bytes(adx), b'tail']
        n = len(parts)
        head = 4 * (n + 2)
        off, offs, body = (head + 0x7f) & ~0x7f, [], b''
        for p in parts:
            offs.append(off + len(body))
            body += p + b'\0' * (-len(p) % 0x80)
        offs.append(off + len(body))
        blob = struct.pack('<%dI' % (n + 2), n, *offs) + b'\0' * (off - head) + body
        a2 = os.path.join(self.dir, 'ex', 'a2')
        os.makedirs(a2)
        out = os.path.join(self.dir, 'out')
        self.assertIn('error', C.jingle_job(os.path.join(self.dir, 'ex'), out)[0])
        with open(os.path.join(a2, '%04d.bin' % C.HUD_PACK), 'wb') as f:
            f.write(blob)
        r = C.jingle_job(os.path.join(self.dir, 'ex'), out)
        self.assertEqual([x['rel'] for x in r], [C.JINGLE_WAV])
        self.assertNotIn('error', r[0])
        with open(os.path.join(out, C.JINGLE_WAV), 'rb') as f:
            w = f.read()
        self.assertEqual((w[:4], w[8:12]), (b'RIFF', b'WAVE'))
        self.assertEqual(struct.unpack_from('<HHI', w, w.find(b'fmt ') + 8), (1, 1, 24000))
        self.assertEqual(struct.unpack_from('<I', w, w.find(b'data') + 4)[0], 32 * 2)

    def test_run_job_reports_errors(self):
        src = os.path.join(self.dir, '0000.bin')
        with open(src, 'wb') as f:
            f.write(b'\0' * 64)
        r = C.run_job(('stage', src, 'stages/stage_0000.glb', None), self.dir)
        self.assertIn('error', r)
        self.assertEqual(r['rel'], 'stages/stage_0000.glb')

    def test_pack_owners(self):
        # regression: slot 608 + 2 k <-> block k shifted every pack after Hwang (one file); the main files go to a5.KH11_IDS in order
        with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'docs', 'data', 'a5_catalog.csv')) as f:
            rows = list(csv.DictReader(f))
        kinds = {int(r['slot']): 'main' if 'KH11 main' in r['role'] else 'small' if r['family'] == 'KH11' else 'other'
                 for r in rows if r['clips'] and r['family'] != 'CHAR' and r['family'] != 'WEAP' and (r['family'] == 'KH11' or 'motion pack' in r['role'] or 'KH10' in r['role'])}
        o = C.pack_owners(kinds)
        self.assertEqual((o[0], o[2]), ((0, None), (0, None)))     # the common set, the hand clips: the generic block
        self.assertEqual((o[608], o[609]), ((0, 1), (0, 1)))       # Mitsurugi: block 0, fighter id 1
        self.assertEqual(o[624], (8, 9))                           # Hwang's single file
        self.assertEqual((o[625], o[626]), ((9, 11), (9, 11)))     # Ivy (block 9, id 11)
        self.assertEqual((o[629], o[630]), ((11, 13), (11, 13)))   # Xianghua = fighter_0074's block 11
        self.assertEqual(o[631], (12, 14))                         # Lizardman, not Xianghua
        self.assertEqual((o[651], o[652]), ((22, 30), (23, 34)))     # Li Long, Setsuka: single main files
        self.assertEqual(o[657], (25, 36))                         # Zasalamel's kata
        # regression: Olcadan's own files (his row's s4 = 658, his demonstration's kata 659) went to Zasalamel's block and layer
        self.assertEqual((o[658], o[659]), ((26, 37), (26, 37)))
        self.assertEqual((o[660], o[661]), ((27, None), (28, None)))  # KH10: Abyss, Night Terror (blocks 27 / 28), no weapon layer
        self.assertEqual(o[662][1], 48)

    @unittest.skipUnless(os.environ.get('SC3_A5_DIR'), 'set SC3_A5_DIR (work/dvd/ex/a5) to plan the real files')
    def test_fighter_jobs_keep_the_other_voice(self):
        # a fighter glb is named after the first slot of its model; the CHAR file of the other voice language (slot +/- 180, the same
        # model) goes with it, so the glb can keep both voice packages (sc3_gltf.fighter_gltf voice_alt); no twin: no extra
        ex = os.path.dirname(os.path.abspath(os.environ['SC3_A5_DIR']))
        jobs, _ = C.plan(ex, only=('fighters',))
        by_slot = {int(os.path.basename(j[1])[:4]): j for j in jobs if j[0] == 'fighter'}
        self.assertEqual(os.path.basename(by_slot[8][3]), '0188.bin')              # Mitsurugi: half A with its twin in half B
        self.assertIsNone(by_slot[32][3])                                          # Voldo has one voice for both languages
        self.assertIsNone(by_slot[80][3])                                          # Lizardman too
        for s, j in by_slot.items():
            if j[3] is not None:
                self.assertEqual(abs(int(os.path.basename(j[3])[:4]) - s), 180)

    @unittest.skipUnless(os.environ.get('SC3_A5_DIR'), 'set SC3_A5_DIR (work/dvd/ex/a5) to plan the real files')
    def test_weapon_jobs_are_one_per_slot(self):
        # a fighter is picked with a WEAP slot (368 + 8 r + w), so every package gets its file, named after its own slot (no sharing
        # between equal models); the four old-format packages (590, 591, 598, 599) are skipped
        ex = os.path.dirname(os.path.abspath(os.environ['SC3_A5_DIR']))
        jobs, skipped = C.plan(ex, only=('weapons',))
        slots = sorted(int(os.path.basename(j[1])[:4]) for j in jobs if j[0] == 'weapon')
        self.assertEqual(len(slots), 233)
        self.assertEqual(slots, sorted(set(slots)))
        self.assertTrue({368, 369, 375, 583} <= set(slots) and not {590, 591, 598, 599} & set(slots))
        self.assertTrue(all(j[2] == 'weapons/weapon_%04d.glb' % int(os.path.basename(j[1])[:4]) for j in jobs if j[0] == 'weapon'))
        self.assertEqual(sorted(int(os.path.basename(x['source'])[:4]) for x in skipped if 'a5/' in x['source'].replace('\\', '/')
                                and 590 <= int(os.path.basename(x['source'])[:4]) <= 599)[:4], [590, 591, 598, 599])

    @unittest.skipUnless(os.environ.get('SC3_A5_DIR'), 'set SC3_A5_DIR (work/dvd/ex/a5) to plan the real files')
    def test_boss_motion_jobs(self):
        # Abyss and Night Terror play the packs of Zasalamel (656) and Nightmare (635), on their own models and with their own
        # weapon layers (fighter +0x2324 is not remapped): one more job per boss, the KH11 file's id kept for the VM
        ex = os.path.dirname(os.path.abspath(os.environ['SC3_A5_DIR']))
        jobs, _ = C.plan(ex, only=('motions',))
        by_rel = {j[2]: j for j in jobs if j[0] == 'motions'}
        name = lambda p: int(os.path.basename(p)[:4])                         # noqa: E731
        for rel, pack, char, fid, layer in (('motions/motions_0656_38.glb', 656, 170, 0x24, 0x26),
                                            ('motions/motions_0635_39.glb', 635, 176, 0x11, 0x27)):
            j = by_rel[rel]
            self.assertEqual((name(j[1]), name(j[3][0]), name(j[3][1]), j[3][2], j[3][3]), (pack, char, 0, fid, layer))
        j = by_rel['motions/motions_0657_38.glb']                              # Abyss's demonstration: Zasalamel's kata on his model
        self.assertEqual((name(j[1]), name(j[3][0]), j[3][2], j[3][3]), (657, 170, 0x24, 0x26))
        self.assertNotIn('motions/motions_0636_39.glb', by_rel)                # Night Terror has no demonstration record
        j = by_rel['motions/motions_0659.glb']                                 # Olcadan's kata on his own model and layer
        self.assertEqual((name(j[3][0]), j[3][2], j[3][3]), (164, 37, 37))
        j = by_rel['motions/motions_0635.glb']                                 # the donor's own file: its model and layer
        self.assertEqual((name(j[3][0]), j[3][2], j[3][3]), (92, 0x11, 0x11))
        # only the common set a5/0000 carries every fighter's weapon layer (sc3_weapon_layers)
        self.assertEqual([rel for rel, j in by_rel.items() if j[3][4]], ['motions/motions_0000.glb'])

    @unittest.skipUnless(os.environ.get('SC3_A5_DIR'), 'set SC3_A5_DIR (work/dvd/ex/a5) to export the real files')
    def test_night_terror_wings_on_his_layer(self):
        # regression: Night Terror played motions_0635.glb, exported on Nightmare's model with Nightmare's weapon layer, which
        # has no wing joints, so his wings (buki_2 .. 4 / buki_5 .. 7) stood in their bind pose, in one line ahead of him.  His
        # own layer (a5/0000 chunk 9, entry 0x27) puts both wing roots on body bone 1, mirrored about the body's plane
        ex = os.path.dirname(os.path.abspath(os.environ['SC3_A5_DIR']))
        jobs, _ = C.plan(ex, only=('motions',))
        job = next(j for j in jobs if j[2] == 'motions/motions_0635_39.glb')
        r = C.run_job(job, self.dir)
        self.assertNotIn('error', r)
        with open(os.path.join(self.dir, r['rel']), 'rb') as f:
            b = f.read()
        n = struct.unpack_from('<I', b, 12)[0]
        g = json.loads(b[20:20 + n])
        root = next(x for x in g['nodes'] if 'sc3_clip_parents' in x.get('extras', {}))
        parents = root['extras']['sc3_clip_parents']
        lay = (S.CLIP_LAYER, S.CLIP_LAYER_TILT)
        layered = [c for c, p in parents.items() if p.get('buki_2') in lay and p.get('buki_5') in lay]
        self.assertGreater(len(layered), 300)                                  # the clips that take the wings from the layer
        names = [x.get('name', '') for x in g['nodes']]
        anim = next(a for a in g['animations'] if a['name'] == layered[0])

        def first(node, path):
            c = next(c for c in anim['channels'] if names[c['target']['node']] == node and c['target']['path'] == path)
            a = g['accessors'][anim['samplers'][c['sampler']]['output']]
            v = g['bufferViews'][a['bufferView']]
            return struct.unpack_from('<3f', b, 20 + n + 8 + v.get('byteOffset', 0) + a.get('byteOffset', 0))
        l2, l5 = first('buki_2', 'translation'), first('buki_5', 'translation')
        self.assertAlmostEqual(l2[0], -l5[0], places=3)                         # left and right wing roots mirrored
        self.assertAlmostEqual(l2[1], l5[1], places=3)
        self.assertGreater(abs(l2[0]), 0.1)

    def test_narrator_lines_cover_the_replay(self):
        # the K.O. replay's narrator task (FUN_001b29c0) says line 0x10 or 0x11, phase 6 the lines from 0x16: all are exported;
        # regression: the lines below 0x10 (GAME OVER's 2, the K.O. texts' 5 / 6) and Legend's music lines 0x100 .. 0x102 were not
        self.assertTrue({2, 5, 6, 0x10, 0x11, 0x16, 0x6c, 0x6e, 0x7f, 0x100, 0x101, 0x102} <= set(C.NARRATOR_LINES))
        self.assertEqual((C.NARRATOR_LINES.start, C.NARRATOR_LINES.stop), (0, 25067 - C.NARRATOR_AT))   # voice.afs ends at 25066

    @unittest.skipUnless(os.environ.get('SC3_A5_DIR'), 'set SC3_A5_DIR (work/dvd/ex/a5) to plan the real files')
    def test_plan_lists_the_fighters_own_banks(self):
        # CHAR chunk 2 (engine bank 0 sub-bank 6 + side: FUN_0027d1b0 plays its entry 1 under the K.O. replay) is one sound job
        # per distinct bank, and the 12 files of a fighter share it
        ex = os.path.dirname(os.path.abspath(os.environ['SC3_A5_DIR']))
        jobs, _ = C.plan(ex, only=('sounds',))
        own = [j for j in jobs if j[0] == 'sound' and j[3] == ('chunk', 2) and '/a5/' in j[1].replace('\\', '/')]
        self.assertTrue(0 < len(own) <= 30, len(own))
        self.assertEqual(len({j[2] for j in own}), len(own))

    def test_verify(self):
        manifest = dict(outputs={'a': dict(sha256='1'), 'b': dict(sha256='2'), 'c': dict(sha256='3')}, errors=[])
        golden = {'a': '1', 'b': 'X', 'd': '4'}
        self.assertEqual(C.verify(manifest, golden), (['d'], ['b'], ['c']))

    def test_golden_refuses_failed_run(self):
        out = os.path.join(self.dir, 'out')
        os.makedirs(out)
        C.write_json(os.path.join(out, 'manifest.json'), dict(outputs={}, skipped=[], errors=[dict(rel='x', source='y', error='z')]))
        g = os.path.join(self.dir, 'golden.json')
        self.assertEqual(C.main(['convert.py', 'golden', out, g]), 1)
        self.assertFalse(os.path.exists(g))

    def test_verify_cli_roundtrip(self):
        out = os.path.join(self.dir, 'out')
        os.makedirs(out)
        C.write_json(os.path.join(out, 'manifest.json'), dict(outputs={'a': dict(sha256='1', bytes=1, source='s', info={})},
                                                            skipped=[], errors=[]))
        g = os.path.join(self.dir, 'golden.json')
        self.assertEqual(C.main(['convert.py', 'golden', out, g]), 0)
        with open(g) as f:
            self.assertEqual(json.load(f), {'a': '1'})
        self.assertEqual(C.main(['convert.py', 'verify', out, g]), 0)


if __name__ == '__main__':
    unittest.main()
