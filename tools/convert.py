#!/usr/bin/env python3
"""Asset pipeline of the remake (docs/08-remake-plan.md phase 0): DVD -> engine-ready files + manifest of SHA-256 hashes.

    python3 -I tools/convert.py iso    <NM00031.iso> <work>            # 7z: root.olk (+ bgm/voice.afs, the executable SC3AC10.BIN)
                                                                       #     -> olk slots <work>/ex/a1..a5
    python3 -I tools/convert.py all    <work>/ex <out> [--jobs N] [--only stages,fighters,weapons,motions,effects,sounds,select] [--audio <work>/iso]
    python3 -I tools/convert.py verify <out> docs/data/golden_assets.json   # compare the manifest with the reference hashes
    python3 -I tools/convert.py golden <out> docs/data/golden_assets.json   # write the reference from a verified run

Outputs (glTF 2.0 binary, tools/sc3_gltf.py):
  stages/stage_NNNN.glb      every a4 stage container (geometry, textures, collision node)
  fighters/fighter_NNNN.glb  every distinct CHAR package (model + armour, without its weapon), named after its first a5 slot
  weapons/weapon_NNNN.glb    every WEAP package (new model magic; the 4 old-magic files are reported as skipped): bones, parts and
                             extras a fighter takes on (remake/engine/weapon_attach.gd, docs/formats/model.md 5.9)
  motions/motions_NNNN.glb   every KH11 / bare motion pack, on the skeleton of the matching fighter block [L]
  effects/fx_0000.glb        the common effect texture set a2/0000 (extras.sc3_fx_pack: the weapon trails' sprites)
  effects/fx_0006.glb        the weapon glare's texture set a2/0006 (extras.sc3_fx_pack: the strip and the flash)
  select/select_ui.glb       the character select's UI bundle a2/0037 (extras.sc3_select: CHRFACE, STGTHUM, 2D, MOYA, CHRPOS)
  select/select_motions.glb  its MOTION chunk, bank 2's clip pack while the select runs, on CHAR block 0's skeleton
                             (extras.sc3_kh11: the common KH11 the previews run)
  select/ending_NNNN.glb     the Standard ending's a3 scenes 0x4b / 0x4c (a3/0075, 0076): chunk 1's clips on CHAR block 0's skeleton
                             (bank 3 of both fighters) and extras.sc3_event (the script, the camera tracks, the clip frame counts)
  select/exhibition_NNNN.glb the console's martial-arts demos 0xa0 / 0xa1 (a3/0160, 0161), the same layout (the viewer's --exhibition)
  select/select_bg_NNNN.glb  the select's 3D backgrounds a2/0038 .. 0040 (Standard / versus, Legend, training), arena models
  select/sys_font.glb        the executable's system fonts (<ex>/../iso/SC3AC10.BIN, tools/sys_font.py; extras.sc3_font)
  select/hud.glb             the battle HUD's sprite pack a2/0005 chunk 3 (extras.sc3_hud, docs/05 4.4)
  select/screens.glb         the full-screen pictures (extras.sc3_screens): the attract loop's logos a2/0046, 0048, 0096 (docs/03 2.2)
                             the battle load's VS pictures a2/0053, 0071, 0072 (docs/03 2.4.1) and scene 0x10's a2/0050, 0051
                             (GAME OVER, a cleared run), with the VS light table
                             a2/0003 (extras.sc3_lights) and the sprite sheets of the mode select a2/0022 and the ranking
                             screen a2/0118 and Legend's name entry a2/0030 (extras.sc3_sheets, docs/03 2.4) and the results'
                             parchments a2/0348 .. 0374
  select/kanji_font.glb      the second text engine's font a2/0017 with the executable's code tables (tools/kanji_font.py;
                             extras.sc3_kanji_font)
  select/text_bank.glb       the executable's system text banks, Japanese and English (tools/text_bank.py; extras.sc3_text_bank)
  select/word_filter.glb     the ranking name entry's word lists a2/0267 .. 0270 (tools/text_bank.py; extras.sc3_word_lists)
  select/staff_roll.glb      the staff roll's files (extras.sc3_staff): its script a2/0303, the logo sprites a2/0304 and the twelve slide
                             pictures a2/0305 .. 0316 of a Standard run (docs/03 2.4 "The staff roll")
  select/results_ui.glb      the results' sprite pack embedded in the executable (B03 0x469560; extras.sc3_results: the Legend
                             summary's diagram and crowns, the name entry's frame, the medals)
  select/shadow_volumes.glb  the fighters' and weapons' shadow-volume records of the executable (tools/shadow_volumes.py;
                             extras.sc3_shadow_volumes, docs/05 3 "Shadows")
  motions/hands_0002.glb     the hand clips of a5/0002 and docs/data/hand_shapes.csv (extras.sc3_hands, animation.md 2.5)
  sounds/se_global.pcm/json  the global SE banks a2/0001; sounds/se_table.json the SE table (a2/0005 chunk 14), sounds/vol_table.json the volume table (its chunk 13); sounds/se_HASH.pcm/json
                             every distinct weapon (WEAP chunk 5), fighter (CHAR chunks 2, 6, 7), voice (CHAR chunk 8) and stage (a4
                             chunk 10) bank (tools/se_export.py),
                             named in the fighter / stage glb (extras.sc3_sound)
  audio/bgm_NNN.wav          with --audio: the ADX streams of bgm.afs (large; off by default)
  audio/voice_NNNNN.wav/json with --audio: the streamed voice lines of voice.afs (enter / win / event) and their lip sync
  audio/jingle.wav           with --audio: the battle load's jingle, the ADX clip of a2/0005 chunk 11 (docs/05 5.1)
  manifest.json              {outputs: {path: {sha256, bytes, source}}, skipped: [...], errors: [...]}
The exit code is 1 when any input failed to convert.
"""
import concurrent.futures
import hashlib
import json
import os
import subprocess
import sys
from collections.abc import Iterable
from typing import Any

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import a5_parse as a5  # noqa: E402
import hand_shapes  # noqa: E402
import kanji_font  # noqa: E402
import sc3_gltf  # noqa: E402
import se_export  # noqa: E402
import shadow_volumes  # noqa: E402
import sys_font  # noqa: E402
import text_bank  # noqa: E402
from chunks import parse_container, split  # noqa: E402

KINDS = ('stages', 'fighters', 'weapons', 'motions', 'effects', 'sounds', 'select')
FX_PACK = 0                               # a2/0000: the EFFECT pool's texture set (motion-commands.md 5)
GLARE_PACK = 6                            # a2/0006: the set 0x42ef80, the weapon glare's strip and flash (model.md 5.10)
KANJI_FONT = 17                           # a2/0017: the second text engine's font (docs/05 4.3)
SELECT_UI = 37                            # a2/0037: the character select's bundle (docs/04 2.2.2 "The select's resources")
HUD_PACK = 5                              # a2/0005: chunk 3 is the battle HUD's sprite pack (docs/05 4.4), ...
JINGLE_CHUNK = 11                         # ... chunk 11 the battle load's jingle 0x149 (FUN_0027d798, played from memory)
JINGLE_WAV = 'audio/jingle.wav'
LOGOS = (0x2e, 0x30, 0x60)                # a2: the CRI ADX, namco and Project Soul logos (scenes 0x1d / 0x0d / 0x24, docs/03 2.2)
LOAD_SCREENS = (0x35, 0x47, 0x48)         # a2: the battle load's VS pictures (FUN_001ebb38, docs/03 2.4.1 "The battle load")
OVER_SCREENS = (0x32, 0x33)               # a2: scene 0x10's pictures after a game over / a cleared run (FUN_0019bf88 [B03])
PARCHMENTS = tuple(range(0x15c, 0x15c + 27))   # a2 0348 .. 0374: the results' parchments (FUN_002bbe48: 0x15c + FUN_001b1ac0(id))
SCREENS = LOGOS + LOAD_SCREENS + OVER_SCREENS + PARCHMENTS
MODE_SELECT_SHEET = 0x16                  # a2: the mode select's sprites (FUN_00292fa8's profile +0x78, docs/03 2.4 "The mode select")
RANKING_SHEET = 0x76                      # a2: the ranking screen's sprites (chunk 0 of a container, FUN_00285ac8, docs/03 2.4)
NAME_ENTRY_SHEET = 0x1e                   # a2: Legend's name entry NameEntr (FUN_002b3748, docs/03 2.4.1 "Legend's name entry")
SHEETS = (MODE_SELECT_SHEET, RANKING_SHEET, NAME_ENTRY_SHEET)  # a2 sprite sheets drawn by descriptor, into screens.glb
                                          # (`extras.sc3_sheets`)
VS_LIGHTS = 3                             # a2: the VS set-up's light table (FUN_001ea6a8(1), docs/03 2.4.1), into screens.glb
ENDING_SCENES = (0x4b, 0x4c)              # a3/0075, 0076: the Standard ending's scenes (against Abyss / Night Terror, docs/03 2.4.1 "The ending")
EXHIBITION_SCENES = (0xa0, 0xa1)          # a3/0160, 0161: the console's martial-arts demos (演武: Lizardman's, Kilik vs Xianghua); no arcade
                                          # path loads them (formats/a3-scene-package.md 3.3 "The martial-arts demos")
STAFF_SCRIPT = 0x12f                      # a2/0303: the staff roll's record list (FUN_001ffb00 loads it, FUN_001ffef8 lays it out)
STAFF_LOGOS = 0x130                       # a2/0304: its sprites (the namco logo of the script's kind 0x10)
STAFF_PICTURES = tuple(range(0x131, 0x131 + 12))   # a2/0305 .. 0316: the slide pictures of a Standard run (the other sets 0x13d, 0x149 are
                                          # the console modes', FUN_001ffef8's +0x88)
SELECT_BGS = (38, 39, 40)                 # a2/0038 .. 0040: its 3D backgrounds (Standard / versus, Legend, training; 0041 .. 0043
                                          # belong to modes the arcade never stores)
CHAR_FIRST, BLOCK = 8, 6                  # CHAR blocks: slots 8 + 6k .. 13 + 6k (+180 = other voice language), root-a5.md 1
OTHER_VOICE = 180
KH11_FIRST = 608                          # the fighters' KH11 files: a main file (header T2 offset set) of each a5.KH11_IDS entry in
                                          # slot order, followed by its small files (Hwang, Li Long, Amy: none) [C: a5_catalog.csv]
KH10_OWNERS = {660: 38, 661: 39}          # the two older KH10 files after Zasalamel's: Abyss, Night Terror (characters.csv order) [L]
# Olcadan's own KH11 files, which follow Zasalamel's: his roster row's s4 is 658 (sc3_motion_slot's table, engine/roster.gd), and
# in game mode 10 the random pick keeps his id (FUN_001a1568 [B03]: FUN_001d5fa8(f, +0x2320)), so his demonstration plays 659,
# s4 + 1, on his own body (docs/03 2.3 "The demonstration on the console") [C code]
OWN_KH11 = {658: 37, 659: 37}
# the remapped bosses (a5.MOTION_REMAP) with a demonstration record (MODE DATA a2/0534 +0xc, docs/03 2.3): in mode 10 they play
# the donor's kata, sc3_motion_slot's s4 + 1 of the donor's row, exported on their model and layer as their pack is [C code + data]
DEMO_BOSSES = (0x26,)
COMMON_SET = 0                            # a5/0000: the common KH11 set (chunk 9 = the fighters' weapon layers, animation.md 2.4)
GENERIC_BLOCK = 0                         # skeleton for motion packs without a fighter (0000..0003): block 0 (Mitsurugi) [H]
HAND_SHAPES = os.path.join(HERE, '..', 'docs', 'data', 'hand_shapes.csv')   # tools/hand_shapes.py from the executable
EXE = 'SC3AC10.BIN'                       # the DVD's game executable (build B03), next to root.olk: the system fonts


def sha256(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for b in iter(lambda: f.read(1 << 20), b''):
            h.update(b)
    return h.hexdigest()


def read(path):
    with open(path, 'rb') as f:
        return f.read()


def slots(d):
    """{slot number: path} of an olk archive directory (NNNN.bin)."""
    out = {}
    if os.path.isdir(d):
        for n in os.listdir(d):
            if n.endswith('.bin') and n[:4].isdigit():
                out[int(n[:4])] = os.path.join(d, n)
    return out


# ------------------------------------------------------------------------------------------------ planning
def plan(ex, only=KINDS):
    """Return (jobs, skipped). job = (kind, source path, output relpath, extra): extra = None, or for motions (CHAR path,
    a5/0000 path or None, the KH11 file's fighter id or None, the weapon layer's fighter id: the same, or for a remapped boss's
    copy of its donor's pack (a5.MOTION_REMAP) the boss's, whether the pack is the common set a5/0000: its glb carries every
    fighter's weapon layer, sc3_gltf.weapon_layers_extras), for an effect set the sprite ids exported once per palette, for a stage the
    paths of its intro and panorama camera tracks (or None)."""
    jobs, skipped = [], []
    a4 = slots(os.path.join(ex, 'a4'))
    a5s = slots(os.path.join(ex, 'a5'))
    banks = set()                         # the distinct SE banks (se_export.bank_name)

    def sound(src, mmp, where):
        if 'sounds' in only and mmp is not None and mmp[:4] == b'mmp\0':
            name = se_export.bank_name(mmp)
            if name not in banks:
                banks.add(name)
                jobs.append(('sound', src, 'sounds/%s.json' % name, where))
    if 'stages' in only or 'sounds' in only:
        for s, p in sorted(a4.items()):
            r = parse_container(read(p))
            if r is not None and r[0] == 11:
                if 'stages' in only:              # extra: the camera tracks of the stage intro, slot K + 1, and the
                    # panorama, slot K + 3 (stage-geometry.md 7)
                    jobs.append(('stage', p, 'stages/stage_%04d.glb' % s, (a4.get(s + 1), a4.get(s + 3))))
                ch = split(read(p))
                sound(p, ch[10] if len(ch) > 10 else None, ('chunk', 10))
            else:
                skipped.append(dict(source=p, reason='a4 file is not a stage container (camera track / table)'))
    chars, packs, seen, kinds, fighter_jobs = {}, {}, set(), {}, {}
    for s, p in sorted(a5s.items()):
        ch = split(read(p))
        fam = a5.classify_file(ch)
        if fam == 'CHAR':
            sound(p, se_export.weapon_bank(ch), ('weapon', 5))
            sound(p, se_export.char_bank(ch), ('chunk', 2))
            for k, b in zip(se_export.GEAR, se_export.gear_banks(ch)):
                sound(p, b, ('chunk', k))
            vp = se_export.voice_package(ch)
            sound(p, vp['bank'] if vp else None, ('voice', 8))
            key = hashlib.sha256(ch[0]).hexdigest()         # the model: colours are chunk 0 alone; the weapon (chunk 9) is its own file
            chars.setdefault(s, key)
            if key not in seen:
                seen.add(key)
                if 'fighters' in only:
                    fighter_jobs[s] = len(jobs)
                    jobs.append(('fighter', p, 'fighters/fighter_%04d.glb' % s, None))
        elif fam == 'WEAP':
            sound(p, ch[5] if len(ch) > 5 else None, ('chunk', 5))
            if 'weapons' in only:                  # one file per package: a fighter is picked with the package of its slot
                jobs.append(('weapon', p, 'weapons/weapon_%04d.glb' % s, None))
        elif len(ch) > 1 and ch[1] and a5.looks_like_motion_pack(ch[1]):
            packs[s] = p
            kinds[s] = ('main' if a5.kh11_info(ch[0])['main'] else 'small') if fam == 'KH11' else 'other'
        else:
            skipped.append(dict(source=p, reason='a5 family %s: no exporter' % fam))
    for s, i in fighter_jobs.items():                          # the other voice language's CHAR file of the same model
        alt = s + OTHER_VOICE if s < CHAR_FIRST + OTHER_VOICE else s - OTHER_VOICE
        if chars.get(alt) is not None and chars.get(alt) == chars.get(s):
            jobs[i] = jobs[i][:3] + (a5s[alt],)
    if 'motions' in only and a5.HAND_PACK in a5s:
        jobs.append(('hands', a5s[a5.HAND_PACK], 'motions/hands_%04d.glb' % a5.HAND_PACK, HAND_SHAPES))
    a2 = slots(os.path.join(ex, 'a2'))
    if 'sounds' in only and se_export.GLOBAL_BANK in a2 and se_export.SE_TABLE[0] in a2:
        jobs.append(('sound', a2[se_export.GLOBAL_BANK], 'sounds/se_global.json', ('file', None)))
        jobs.append(('se_table', os.path.join(ex, 'a2'), 'sounds/se_table.json', None))
        jobs.append(('vol_table', os.path.join(ex, 'a2'), 'sounds/vol_table.json', None))
    if 'effects' in only:
        for k, pal in ((FX_PACK, sc3_gltf.FX_PALETTE_SPRITES), (GLARE_PACK, ())):
            if k in a2:
                jobs.append(('fx', a2[k], 'effects/fx_%04d.glb' % k, pal))
    if 'select' in only and SELECT_UI in a2:
        jobs.append(('select_ui', a2[SELECT_UI], 'select/select_ui.glb', None))
        if CHAR_FIRST + BLOCK * GENERIC_BLOCK in a5s and COMMON_SET in a5s:
            jobs.append(('select_motions', a2[SELECT_UI], 'select/select_motions.glb',
                         (a5s[CHAR_FIRST + BLOCK * GENERIC_BLOCK], a5s[COMMON_SET])))
        else:
            skipped.append(dict(source=a2[SELECT_UI], reason='select motions: no CHAR file of block %d or no common set' % GENERIC_BLOCK))
    if 'select' in only and HUD_PACK in a2:
        jobs.append(('hud', a2[HUD_PACK], 'select/hud.glb', None))
    if 'select' in only and all(s in a2 for s in text_bank.WORD_LISTS):
        jobs.append(('word_lists', [a2[s] for s in text_bank.WORD_LISTS], 'select/word_filter.glb', None))
    if 'select' in only and any(s in a2 for s in SCREENS + SHEETS):
        jobs.append(('screens', {s: a2[s] for s in SCREENS + SHEETS if s in a2}, 'select/screens.glb', a2.get(VS_LIGHTS)))
    a3 = slots(os.path.join(ex, 'a3'))
    for s, what in [(s, 'ending') for s in ENDING_SCENES] + [(s, 'exhibition') for s in EXHIBITION_SCENES]:
        if 'select' in only and s in a3:
            if CHAR_FIRST + BLOCK * GENERIC_BLOCK in a5s:
                jobs.append(('ending', a3[s], 'select/%s_%04d.glb' % (what, s), a5s[CHAR_FIRST + BLOCK * GENERIC_BLOCK]))
            else:
                skipped.append(dict(source=a3[s], reason='%s scene: no CHAR file of block %d' % (what, GENERIC_BLOCK)))
    if 'select' in only and STAFF_SCRIPT in a2 and STAFF_LOGOS in a2:
        jobs.append(('staff', {s: a2[s] for s in (STAFF_SCRIPT, STAFF_LOGOS) + STAFF_PICTURES if s in a2}, 'select/staff_roll.glb', None))
    if 'select' in only:
        exe = os.path.join(os.path.dirname(os.path.normpath(ex)), 'iso', EXE)      # the texts' fonts: the executable, not a2
        if os.path.isfile(exe):
            jobs.append(('sys_font', exe, 'select/sys_font.glb', None))
            jobs.append(('text_bank', exe, 'select/text_bank.glb', None))
            jobs.append(('results_ui', exe, 'select/results_ui.glb', None))
            jobs.append(('shadow_volumes', exe, 'select/shadow_volumes.glb', None))
            if KANJI_FONT in a2:                   # the atlas is a2's, its code tables the executable's
                jobs.append(('kanji_font', a2[KANJI_FONT], 'select/kanji_font.glb', exe))
        elif a2:                                   # a DVD's slots without the executable next to them
            skipped.append(dict(source=exe, reason='system fonts, texts, the kanji font and the shadow volumes: no %s next to root.olk (convert.py iso)' % EXE))
        for s in SELECT_BGS:
            if s in a2:
                jobs.append(('stage', a2[s], 'select/select_bg_%04d.glb' % s, None))
    if 'motions' in only:
        owners = pack_owners(kinds)

        def block_char(block):                     # the first CHAR file of a roster block (either voice language)
            cand = [x for x in range(CHAR_FIRST + BLOCK * block, CHAR_FIRST + BLOCK * (block + 1)) if x in chars]
            cand += [x + OTHER_VOICE for x in range(CHAR_FIRST + BLOCK * block, CHAR_FIRST + BLOCK * (block + 1)) if x + OTHER_VOICE in chars]
            return a5s[cand[0]] if cand else None
        for s, p in sorted(packs.items()):
            block, fid = owners[s]
            char = block_char(block) if block is not None else None
            if char is None:
                skipped.append(dict(source=p, reason='motion pack without a fighter block (%s)' % (block,)))
                continue
            jobs.append(('motions', p, 'motions/motions_%04d.glb' % s, (char, a5s.get(COMMON_SET), fid, fid, s == COMMON_SET)))
        for boss, donor in sorted(a5.MOTION_REMAP.items()):   # the donor's pack on the boss's model and weapon layer
            s = next((x for x in sorted(packs) if kinds[x] == 'main' and owners[x][1] == donor), None)
            if s is None:                          # no donor pack among the files: nothing to copy
                continue
            char = block_char(a5.ROSTER_IDS.index(boss))
            if char is None:
                skipped.append(dict(source=packs[s], reason='boss %d: no CHAR file of block %d' % (boss, a5.ROSTER_IDS.index(boss))))
                continue
            jobs.append(('motions', packs[s], 'motions/' + a5.boss_motions_name(s, boss), (char, a5s.get(COMMON_SET), donor, boss,
                                                                                         False)))
            if boss in DEMO_BOSSES and kinds.get(s + 1) == 'small':   # the donor's kata, the boss's demonstration
                jobs.append(('motions', packs[s + 1], 'motions/' + a5.boss_motions_name(s + 1, boss),
                             (char, a5s.get(COMMON_SET), donor, boss, False)))
    return jobs, skipped


def pack_owners(kinds):
    """{pack slot: (CHAR block, fighter id for the weapon layer or None)} from {pack slot: 'main' | 'small' | 'other'}.

    The KH11 files from KH11_FIRST on go to a5.KH11_IDS in order, one entry per main file; the small files after it belong to it
    (the old rule "slot 608 + 2 k <-> block k" shifted every pack after Hwang, who has one file), but Olcadan's two files
    (OWN_KH11).  Packs below KH11_FIRST (the common set, the hand clips) take the generic block."""
    out, n = {}, -1
    for s in sorted(kinds):
        if s < KH11_FIRST:
            out[s] = (GENERIC_BLOCK, None)
            continue
        if s in OWN_KH11:                          # Olcadan's own files (no main file of his own)
            out[s] = (a5.ROSTER_IDS.index(OWN_KH11[s]), OWN_KH11[s])
            continue
        if kinds[s] == 'main':
            n += 1
        fid = a5.KH11_IDS[n] if kinds[s] != 'other' and 0 <= n < len(a5.KH11_IDS) else None
        owner = fid if fid is not None else KH10_OWNERS.get(s)
        out[s] = (a5.ROSTER_IDS.index(owner) if owner in a5.ROSTER_IDS else None, fid)
    return out


# ------------------------------------------------------------------------------------------------ workers
def run_job(job, out) -> dict[str, Any]:
    kind, src, rel, extra = job
    path = os.path.join(out, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    try:
        if kind == 'stage':
            g, info = sc3_gltf.stage_gltf(read(src), intro=read(extra[0]) if extra and extra[0] else None,
                                          panorama=read(extra[1]) if extra and extra[1] else None)
        elif kind == 'fighter':
            g, info = sc3_gltf.fighter_gltf(read(src), voice_alt=read(extra) if extra else None)
        elif kind == 'weapon':
            g, info = sc3_gltf.weapon_gltf(read(src))
        elif kind == 'fx':
            g, info = sc3_gltf.fx_pack_gltf(read(src), palette_sprites=extra)
        elif kind == 'select_ui':
            g, info = sc3_gltf.select_ui_gltf(read(src))
        elif kind == 'hud':
            g, info = sc3_gltf.hud_gltf(read(src))
        elif kind == 'screens':
            g, info = sc3_gltf.screens_gltf({s: read(f) for s, f in src.items() if s not in SHEETS}, read(extra) if extra else b'',
                                            sheets={s: read(f) for s, f in src.items() if s in SHEETS})
        elif kind == 'staff':
            g, info = sc3_gltf.staff_gltf(read(src[STAFF_SCRIPT]), read(src[STAFF_LOGOS]),
                                          {s: read(f) for s, f in src.items() if s in STAFF_PICTURES})
        elif kind == 'ending':
            g, info = sc3_gltf.ending_gltf(read(src), read(extra))
        elif kind == 'select_motions':
            g, info = sc3_gltf.select_motions_gltf(read(src), read(extra[0]), read(extra[1]))
        elif kind == 'sys_font':
            g, info = sys_font.font_gltf(sys_font.exe_image(src))
        elif kind == 'kanji_font':
            g, info = kanji_font.font_gltf(read(src), sys_font.exe_image(extra))
        elif kind == 'word_lists':
            g, info = text_bank.word_lists_gltf([read(f) for f in src])
        elif kind == 'text_bank':
            g, info = text_bank.bank_gltf(sys_font.exe_image(src))
        elif kind == 'results_ui':
            g, info = sc3_gltf.results_ui_gltf(sys_font.exe_image(src))
        elif kind == 'shadow_volumes':
            g, info = shadow_volumes.volumes_gltf(sys_font.exe_image(src))
        elif kind == 'sound':
            how, k = extra
            data = read(src)
            if how == 'chunk':
                data = split(data)[k]
            elif how == 'weapon':
                data = se_export.weapon_bank(split(data))
            elif how == 'voice':
                pkg = se_export.voice_package(split(data))
                if pkg is None:
                    raise ValueError('no voice package')
                data = pkg['bank']
            info = se_export.write(data, path[:-len('.json')], os.path.basename(src))
            return dict(rel=rel, source=os.path.basename(os.path.dirname(src)) + '/' + os.path.basename(src),
                        sha256=sha256(path), bytes=os.path.getsize(path), info=info)
        elif kind == 'se_table':
            with open(path, 'w') as f:
                json.dump([list(r) for r in se_export.se_table(src)], f, separators=(',', ':'))
            return dict(rel=rel, source='a2/%04d.bin' % se_export.SE_TABLE[0], sha256=sha256(path), bytes=os.path.getsize(path),
                        info={})
        elif kind == 'vol_table':
            with open(path, 'w') as f:
                json.dump(se_export.vol_table(src), f, separators=(',', ':'))
            return dict(rel=rel, source='a2/%04d.bin' % se_export.VOL_TABLE[0], sha256=sha256(path), bytes=os.path.getsize(path),
                        info={})
        elif kind == 'hands':
            g, info = sc3_gltf.hands_gltf(read(src), hand_shapes.read_csv(extra))
        else:
            char, common, fid, layer_id, layers = extra
            cb = read(common) if common and fid is not None else None
            layer = a5.weapon_layer_clip(cb, layer_id) if cb else None
            g, info = sc3_gltf.motions_gltf(read(src), read(char), layer=layer, common=cb, fighter_id=fid, weapon_layers=layers)
        g.write(path)
        return dict(rel=rel, source=_source(src), sha256=sha256(path), bytes=os.path.getsize(path), info=_jsonable(info))
    except Exception as e:      # noqa: BLE001  (every failure is reported in the manifest and fails the run)
        return dict(rel=rel, source=src, error='%s: %s' % (type(e).__name__, e))


def _source(src):
    """A job's source for the manifest: archive/slot (a2/0037.bin), several of them joined by ', ' (the screens' logos)."""
    paths = [src[k] for k in sorted(src)] if isinstance(src, dict) else list(src) if isinstance(src, (list, tuple)) else [src]
    return ', '.join(os.path.basename(os.path.dirname(p)) + '/' + os.path.basename(p) for p in paths)


def _jsonable(d):
    return {k: (float(v) if hasattr(v, 'dtype') else v) for k, v in d.items()}


def audio_jobs(iso_dir, out):
    """bgm.afs ADX streams -> WAV (sequential: one archive, large files)."""
    import adx2wav
    from afs import Afs
    res = []
    p = os.path.join(iso_dir, 'bgm.afs')
    if not os.path.exists(p):
        return [dict(rel='audio', source=p, error='bgm.afs not found')]
    a = Afs(p)
    os.makedirs(os.path.join(out, 'audio'), exist_ok=True)
    for e in a.entries:
        if not e.size:
            continue
        rel = 'audio/bgm_%03d.wav' % e.index
        try:
            wav, _ = adx2wav.to_wav(a.read(e))
            with open(os.path.join(out, rel), 'wb') as f:
                f.write(wav)
            res.append(dict(rel=rel, source='bgm.afs/%d' % e.index, sha256=sha256(os.path.join(out, rel)),
                            bytes=len(wav), info={}))
        except Exception as ex:      # noqa: BLE001
            res.append(dict(rel=rel, source='bgm.afs/%d' % e.index, error='%s: %s' % (type(ex).__name__, ex)))
    return res + voice_jobs(iso_dir, out)


def jingle_job(ex: str, out: str) -> list[dict[str, Any]]:
    """The battle load's jingle (Bgm.JINGLE: a2/0005 chunk 11, an ADX clip sc3_onmembgm plays from memory) -> audio/jingle.wav."""
    import adx2wav
    p = slots(os.path.join(ex, 'a2')).get(HUD_PACK)
    if p is None:
        return [dict(rel=JINGLE_WAV, source=os.path.join(ex, 'a2'), error='a2/%04d not found' % HUD_PACK)]
    src = '%s#%d' % (p, JINGLE_CHUNK)
    try:
        b = read(p)
        c = parse_container(b)
        if c is None or c[0] <= JINGLE_CHUNK:
            raise ValueError('no chunk %d' % JINGLE_CHUNK)
        wav, _ = adx2wav.to_wav(b[c[1][JINGLE_CHUNK]:c[1][JINGLE_CHUNK + 1]])
        os.makedirs(os.path.join(out, 'audio'), exist_ok=True)
        with open(os.path.join(out, JINGLE_WAV), 'wb') as f:
            f.write(wav)
        return [dict(rel=JINGLE_WAV, source=src, sha256=sha256(os.path.join(out, JINGLE_WAV)), bytes=len(wav), info={})]
    except Exception as ex_:      # noqa: BLE001
        return [dict(rel=JINGLE_WAV, source=src, error='%s: %s' % (type(ex_).__name__, ex_))]


VOICE_SLOTS = range(1, 62)                # voice.afs: 400 entries a character slot (1..30 Japanese, 32..61 English), afs.md 5
VOICE_SLOT, VOICE_STREAMED = 400, 3       # the streamed lines: banks 0 enter / 1 win / 2 event (FUN_00277068: 0x200e / 0x200f / 0x2010)
NARRATOR_AT = 24800                       # the narrator's line n is entry 24800 + n (FUN_00276d60, no lpb; afs.md 5)
NARRATOR_LINES = range(0, 0x10b)          # all of voice.afs 24800 .. 25066: GAME OVER's 2 and the K.O. texts' 5 / 6 (FUN_00276d60 [B03]), the
                                          # K.O. replay's 0x10 / 0x11 (FUN_001b29c0), phase 6's from 0x16 (RoundFlow.narrator_line), the
                                          # title's 0x6c .. 0x6f, Legend's music lines 0x100 .. 0x102 (FUN_00276e48 [B03])


def voice_jobs(iso_dir, out, slots: Iterable[int] = VOICE_SLOTS, narrator: Iterable[int] = NARRATOR_LINES):
    """voice.afs: the streamed voice lines (FUN_002778a8, 05-rendering-audio-ui.md 5.4) -> audio/voice_NNNNN.wav (the ADX index) and
    their lip sync audio/voice_NNNNN.json (se_export.lip_lines of the lpb before it); the narrator's lines (FUN_00276d60 /
    FUN_00276e48 [B03]: the K.O. texts, GAME OVER, the K.O. replay, the battle start, the title, Legend's music lines; docs/05
    5.1 "The streams' levels") the same way, without lip sync."""
    import adx2wav
    from afs import Afs
    p = os.path.join(iso_dir, 'voice.afs')
    if not os.path.exists(p):
        return [dict(rel='audio', source=p, error='voice.afs not found')]
    a, res = Afs(p), []
    by_index = {e.index: e for e in a.entries}

    def entry(i, lip=None):
        e = by_index.get(i)
        if e is None or not e.size:
            return
        rel = 'audio/voice_%05d.wav' % i
        try:
            wav, _ = adx2wav.to_wav(a.read(e))
            with open(os.path.join(out, rel), 'wb') as f:
                f.write(wav)
            res.append(dict(rel=rel, source='voice.afs/%d' % i, sha256=sha256(os.path.join(out, rel)), bytes=len(wav), info={}))
            lp = by_index.get(lip) if lip is not None else None
            if lp is not None and lp.size:
                lines = se_export.lip_lines(a.read(lp))
                if lines:
                    jrel = 'audio/voice_%05d.json' % i
                    with open(os.path.join(out, jrel), 'w') as f:
                        json.dump(lines, f, separators=(',', ':'))
                    res.append(dict(rel=jrel, source='voice.afs/%d' % lip, sha256=sha256(os.path.join(out, jrel)),
                                    bytes=os.path.getsize(os.path.join(out, jrel)), info={}))
        except Exception as ex:      # noqa: BLE001
            res.append(dict(rel=rel, source='voice.afs/%d' % i, error='%s: %s' % (type(ex).__name__, ex)))
    for slot in slots:
        for k in range(VOICE_SLOT * slot, VOICE_SLOT * slot + 100 * VOICE_STREAMED, 2):
            entry(k + 1, k)
    for n in narrator:
        entry(NARRATOR_AT + n)
    return res


def convert_all(ex, out, jobs_n=None, only=KINDS, audio=None, progress=True) -> dict[str, Any]:
    jobs, skipped = plan(ex, only)
    results = []
    with concurrent.futures.ProcessPoolExecutor(max_workers=jobs_n) as pool:
        futs = [pool.submit(run_job, j, out) for j in jobs]
        for k, f in enumerate(concurrent.futures.as_completed(futs)):
            results.append(f.result())
            if progress and (k + 1) % 25 == 0:
                print('  %d / %d' % (k + 1, len(jobs)), flush=True)
    if audio:
        results += audio_jobs(audio, out) + jingle_job(ex, out)
    manifest = dict(outputs={r['rel']: dict(sha256=r['sha256'], bytes=r['bytes'], source=r['source'], info=r['info'])
                             for r in sorted(results, key=lambda r: r['rel']) if 'error' not in r},
                    skipped=sorted(skipped, key=lambda s: s['source']),
                    errors=sorted(({k: r[k] for k in ('rel', 'source', 'error')} for r in results if 'error' in r),
                                  key=lambda r: r['rel']))
    write_json(os.path.join(out, 'manifest.json'), manifest)
    return manifest


def write_json(path, obj):
    with open(path, 'w') as f:
        json.dump(obj, f, indent=1, sort_keys=True)
        f.write('\n')


# ------------------------------------------------------------------------------------------------ golden hashes
def golden_from(manifest):
    return {k: v['sha256'] for k, v in manifest['outputs'].items()}


def verify(manifest, golden):
    """-> (missing, changed, extra) lists of relpaths."""
    out = golden_from(manifest)
    missing = sorted(k for k in golden if k not in out)
    changed = sorted(k for k in golden if k in out and out[k] != golden[k])
    extra = sorted(k for k in out if k not in golden)
    return missing, changed, extra


# ------------------------------------------------------------------------------------------------ CLI
def cmd_iso(iso, work):
    import olk
    os.makedirs(os.path.join(work, 'iso'), exist_ok=True)
    subprocess.run(['7z', 'e', '-y', iso, 'root.olk', 'bgm.afs', 'voice.afs', EXE, '-o' + os.path.join(work, 'iso')],
                   check=True, stdout=subprocess.DEVNULL)
    olk.extract(os.path.join(work, 'iso', 'root.olk'), os.path.join(work, 'ex'))


def main(argv):
    if len(argv) < 4 or argv[1] not in ('iso', 'all', 'verify', 'golden'):
        print(__doc__)
        return 2
    cmd, a, b = argv[1], argv[2], argv[3]
    if cmd == 'iso':
        cmd_iso(a, b)
        return 0
    if cmd == 'all':
        opt = {argv[i]: argv[i + 1] for i in range(4, len(argv) - 1, 2)}
        only = tuple(opt['--only'].split(',')) if '--only' in opt else KINDS
        m = convert_all(a, b, int(opt['--jobs']) if '--jobs' in opt else None, only, opt.get('--audio'))
        print('outputs %d, skipped %d, errors %d -> %s' % (len(m['outputs']), len(m['skipped']), len(m['errors']),
                                                           os.path.join(b, 'manifest.json')))
        for e in m['errors'][:20]:
            print('  ERROR %s (%s): %s' % (e['rel'], e['source'], e['error']))
        return 1 if m['errors'] else 0
    with open(os.path.join(a, 'manifest.json')) as f:
        manifest = json.load(f)
    if cmd == 'golden':
        if manifest['errors']:
            print('refusing to write a golden file from a run with errors')
            return 1
        write_json(b, golden_from(manifest))
        print('wrote %d hashes to %s' % (len(manifest['outputs']), b))
        return 0
    with open(b) as f:
        golden = json.load(f)
    missing, changed, extra = verify(manifest, golden)
    for k in missing:
        print('MISSING ' + k)
    for k in changed:
        print('CHANGED ' + k)
    for k in extra:
        print('EXTRA   ' + k)
    print('%d outputs, %d missing, %d changed, %d extra' % (len(manifest['outputs']), len(missing), len(changed), len(extra)))
    return 1 if (missing or changed or manifest['errors']) else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
