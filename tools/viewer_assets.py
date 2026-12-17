"""List the converted files `make import` copies for the viewer's stage / fighter switch.

    python3 -I tools/viewer_assets.py <assets dir>      # paths relative to it, one per line
    python3 -I tools/viewer_assets.py --ai <a1 dir> <dest dir>   # copies the roster's command files there, prints their names
    python3 -I tools/viewer_assets.py --mode-data <a2 dir> <dest dir>   # copies the MODE DATA table there as mode_data.bin
    python3 -I tools/viewer_assets.py --fighter-info <SC3AC10.BIN> <dest dir>   # writes the fighter-info records as fighter_info.bin
    python3 -I tools/viewer_assets.py --smoke-tables <SC3AC10.BIN> <dest dir>   # writes the select smoke's emitter strings as smoke_tables.json

Every stage, and per roster entry of docs/data/characters.csv each costume and colour (CHAR slots 8 + 6 r .. 13 + 6 r; the
glb of a variant that duplicates an earlier file does not exist), its eight weapons (WEAP slots 368 + 8 r .. 375 + 8 r; the fighter
files hold the body only) and the large KH11 motion pack of the entry (`a5_motion`, the first file; docs/data/a5_catalog.csv names the owner of every KH11 slot),
then the entry's kata, the small KH11 file right after its pack (the catalog's "KH11 small"), which the game plays in game mode 10,
the demonstration (sc3_motion_slot's s4 + 1, remake EnbuDemo; docs/04-content-tables.md 2.2, docs/03 2.3).  tools/convert.py
pairs KH11 file 608 + 2 k with CHAR block k, which is wrong after Hwang (one file): the roster's files are the right ones.
The game's slot function remaps two ids before it looks the KH11 file up (docs/04-content-tables.md 2.2): Abyss (0x26) plays
Zasalamel's pack and Night Terror (0x27) Nightmare's, on their own models and weapon layers (tools/convert.py exports that pack
once more for each of them, `a5_parse.boss_motions_name`, listed after the donor's; Abyss's kata too, the donor's kata on his model);
Olcadan (0x25) is the random-fighter id: his body (CHAR block 26, the captured +0x232c) is listed with no pack, since in a bout he
plays the picked fighter's pack and weapon 7, but with his own kata (his row's s4 658 + 1) and weapons (WEAP 576 .. 583): in game
mode 10 he keeps his id (FUN_001a1568), so his demonstration plays 659 with his weapon 1.
The character select's files (select/: the UI bundle, its bank-2 motions, the three 3D backgrounds and the system fonts, tools/convert.py) come last.
`--ai` copies the computer players' command files: a1 slot `a1_cmd_slot` (= fighter id x 8) of every roster entry, raw (the
bytes the game loads into the fighter's buffer +0x3de0, docs/07-fighter-state-and-move-system.md 1.6) as `cmd_NNNN.bin`; a
missing a1 directory or a slot that holds no command file fails (exit 1).
`--mode-data` copies the MODE DATA table a2/0534 (40 records of 40 bytes by fighter id: the demonstration's length, stage, music
and place, docs/formats/root-a2.md; the console's a2/0531 holds the same bytes) as `mode_data.bin`; a missing or malformed file
fails (exit 1).
`--fighter-info` writes the executable's fighter-info records (sc3_fighter_info [B03 0x1dfd78]: the pointer table 0x4285c8 of
ids 1 .. 0xef, 0x28 bytes a record: age, height, weight, the female and class bytes, the alias ids, the hit-side rows;
docs/04-content-tables.md 2.3) as `fighter_info.bin`, 0xf0 records by id, zero where the table holds none; a missing
executable or another table fails (exit 1).
`--smoke-tables` writes the executable's emitter strings of the character select's smoke (the tables 0x42d358 by fighter id
and variant, 0x42d858 by weapon and the rows 0x42ddf8, the game's fallbacks resolved: tools/smoke_capture.py `body_string` /
`weapon_string`; docs/04-content-tables.md 2.2.2) as `smoke_tables.json` (remake SelectSmoke); it fails like `--fighter-info`.
"""
import csv
import json
import os
import shutil
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from a5_parse import MOTION_REMAP, boss_motions_name  # noqa: E402

CHARACTERS = os.path.join(HERE, '..', 'docs', 'data', 'characters.csv')
CATALOG = os.path.join(HERE, '..', 'docs', 'data', 'a5_catalog.csv')
CHAR_FIRST, BLOCK = 8, 6
WEAPON_FIRST, WEAPONS = 368, 8
CMD_SECTIONS = 7                          # a command file starts with its section count (formats/root-a1-data-tables.md 3)
RANDOM_ID = 0x25                          # Olcadan: picks another fighter's resources at the start of a bout
MODE_DATA_SLOT = 534                      # a2/0534: MODE DATA (FUN_001d4540's records)
MODE_DATA_RECORD, MODE_DATA_RECORDS = 40, 40
MODE_DATA_DEFAULT = 10000                 # record 0's length: the record of the ids without a demonstration
EXE_BASE = 0x100000                       # the executable's image base (tools/sys_font.py exe_image)
FIGHTER_INFO_TABLE = 0x4285c8             # B03 sc3_fighter_info's pointer table (A10 0x428bc8), indexed by fighter id
FIGHTER_INFO_IDS = 0xf0                   # the ids it answers, 1 .. 0xef (id 0 and the rest: none)
FIGHTER_INFO_RECORD = 0x28
FIGHTER_INFO_RECORDS = 165                # the ids with a record in B03
SMOKE_STRINGS = 96                        # the distinct emitter strings of B03's smoke tables


def main_packs():
    """KH11 slots of the catalog marked "main" (the large file with the motion pack)."""
    with open(CATALOG, newline='') as f:
        return {int(r['slot']) for r in csv.DictReader(f) if r['family'] == 'KH11' and 'KH11 main' in r['role']}


def small_slots():
    """The KH11 slots of the catalog's small files ("KH11 small": a fighter's kata, Olcadan's two files), whatever fighter the
    catalog names (it gives every small file to the main file before it, Olcadan's 658 / 659 to Zasalamel)."""
    with open(CATALOG, newline='') as f:
        return {int(r['slot']) for r in csv.DictReader(f) if r['family'] == 'KH11' and 'KH11 small' in r['role']}


def own_motion(fid):
    """The first slot of `a5_motion` of fighter `fid`'s roster entry (its row's s4), None without one."""
    with open(CHARACTERS, newline='') as f:
        for r in csv.DictReader(f):
            if int(r['roster_idx']) >= 0 and int(r['fighter_id']) == fid and r['a5_motion'][:1].isdigit():
                return int(r['a5_motion'].split('-')[0])
    return None


def roster():
    """[(block k, CHAR slot, big motion pack slot or None, fighter id)] of the playable roster entries.  `a5_motion` of
    characters.csv is a slot range of the entry; its first file is the pack when the catalog calls it main.  Abyss and Night
    Terror take the pack of the fighter the game remaps their id to; Olcadan has none (the random-fighter id)."""
    mains = main_packs()
    with open(CHARACTERS, newline='') as f:
        rows = [r for r in csv.DictReader(f) if int(r['roster_idx']) >= 0]
    own = {int(r['fighter_id']): int(r['a5_motion'].split('-')[0]) for r in rows}
    out = []
    for r in rows:
        fid = int(r['fighter_id'])
        pack = None if fid == RANDOM_ID else own[MOTION_REMAP.get(fid, fid)]
        out.append((int(r['roster_idx']), CHAR_FIRST + BLOCK * int(r['roster_idx']), pack if pack in mains else None, fid))
    return out


def random_char():
    """The first CHAR slot of the random-fighter entry's body (Olcadan's block 26: 164 .. 169)."""
    with open(CHARACTERS, newline='') as f:
        for r in csv.DictReader(f):
            if int(r['roster_idx']) >= 0 and int(r['fighter_id']) == RANDOM_ID:
                return CHAR_FIRST + BLOCK * int(r['roster_idx'])
    raise ValueError('no random-fighter entry in characters.csv')


def files(assets):
    """Every stage, and per roster entry the glb of each variant k = 0..5 (costume = k & 1, colour = k >> 1: CHAR slots 8 + 6 r + k,
    docs/04-content-tables.md 2.2.1) and of each weapon w = 0..7 (WEAP slot 368 + 8 r + w) that exists, with the entry's motion pack
    (a remapped boss's: the donor's, then its own copy) and its kata when the slot after the pack is a small file (the
    demonstration's; a remapped boss's: its own copy of the donor's kata); the random-fighter entry lists its body variants, its own
    kata (its row's s4 + 1) and its weapons; then the select's files."""
    out = sorted('stages/' + n for n in os.listdir(os.path.join(assets, 'stages')) if n.endswith('.glb'))
    body = random_char()
    small = small_slots()
    for r, char, pack, fid in roster():
        weapons = ['weapons/weapon_%04d.glb' % (WEAPON_FIRST + WEAPONS * r + w) for w in range(WEAPONS)]
        if char == body:
            own = own_motion(fid)
            out += ['fighters/fighter_%04d.glb' % (char + k) for k in range(BLOCK)]
            out += ['motions/motions_%04d.glb' % (own + 1)] if own is not None and own + 1 in small else []
            out += weapons
        elif pack is not None:
            out += ['fighters/fighter_%04d.glb' % (char + k) for k in range(BLOCK)] + ['motions/motions_%04d.glb' % pack]
            out += ['motions/' + boss_motions_name(pack, fid)] if fid in MOTION_REMAP else []
            if pack + 1 in small:
                out += ['motions/' + (boss_motions_name(pack + 1, fid) if fid in MOTION_REMAP else 'motions_%04d.glb' % (pack + 1))]
            out += weapons
    sel = os.path.join(assets, 'select')
    out += sorted('select/' + n for n in os.listdir(sel) if n.endswith('.glb')) if os.path.isdir(sel) else []
    return [p for p in out if os.path.exists(os.path.join(assets, p))]


def command_files(a1: str) -> list[tuple[str, str]]:
    """[(a1 file, name under assets/ai)] of the roster's command files (`a1_cmd_slot` of characters.csv) that exist in `a1`.
    A file that does not start with the section count is not a command file: ValueError."""
    with open(CHARACTERS, newline='') as f:
        slots = sorted({int(r['a1_cmd_slot']) for r in csv.DictReader(f) if int(r['roster_idx']) >= 0})
    out = []
    for s in slots:
        path = os.path.join(a1, '%04d.bin' % s)
        if not os.path.exists(path):
            continue
        with open(path, 'rb') as f:
            head = f.read(4)
        if len(head) < 4 or int.from_bytes(head, 'little') != CMD_SECTIONS:
            raise ValueError('%s is not a command file' % path)
        out.append((path, 'cmd_%04d.bin' % s))
    return out


def copy_command_files(a1: str, dest: str) -> list[str]:
    """The roster's command files of the extracted a1 directory `a1` copied to `dest` (created); their names.  A missing `a1`
    is FileNotFoundError: `make import` must not end with no AI files (regression: its shell pipe hid the failures)."""
    if not os.path.isdir(a1):
        raise FileNotFoundError('no a1 directory %s (make extract)' % a1)
    os.makedirs(dest, exist_ok=True)
    names = []
    for src, name in command_files(a1):
        shutil.copyfile(src, os.path.join(dest, name))
        names.append(name)
    return names


def copy_mode_data(a2: str, dest: str) -> str:
    """The MODE DATA table of the extracted a2 directory `a2` copied to `dest` (created) as mode_data.bin; its path.  A missing file
    is FileNotFoundError, one of another size or whose record 0 is not the default record ValueError."""
    src = os.path.join(a2, '%04d.bin' % MODE_DATA_SLOT)
    if not os.path.isfile(src):
        raise FileNotFoundError('no MODE DATA file %s (make extract)' % src)
    with open(src, 'rb') as f:
        data = f.read()
    if len(data) != MODE_DATA_RECORD * MODE_DATA_RECORDS or int.from_bytes(data[:4], 'little') != MODE_DATA_DEFAULT:
        raise ValueError('%s is not the MODE DATA table' % src)
    os.makedirs(dest, exist_ok=True)
    out = os.path.join(dest, 'mode_data.bin')
    with open(out, 'wb') as f:
        f.write(data)
    return out


def fighter_info(img: bytes) -> bytes:
    """The fighter-info records of the flat executable image `img` (base EXE_BASE): FIGHTER_INFO_IDS records of
    FIGHTER_INFO_RECORD bytes by id, zero for an id whose pointer is null.  ValueError when a pointer leaves the image or the
    table does not hold FIGHTER_INFO_RECORDS records."""
    out = bytearray(FIGHTER_INFO_IDS * FIGHTER_INFO_RECORD)
    found = 0
    for i in range(1, FIGHTER_INFO_IDS):
        at = FIGHTER_INFO_TABLE + 4 * i - EXE_BASE
        if at + 4 > len(img):
            raise ValueError('the image ends inside the fighter-info table')
        p = int.from_bytes(img[at:at + 4], 'little')
        if p == 0:
            continue
        o = p - EXE_BASE
        if o < 0 or o + FIGHTER_INFO_RECORD > len(img):
            raise ValueError('fighter-info pointer 0x%x of id 0x%x outside the image' % (p, i))
        out[i * FIGHTER_INFO_RECORD:(i + 1) * FIGHTER_INFO_RECORD] = img[o:o + FIGHTER_INFO_RECORD]
        found += 1
    if found != FIGHTER_INFO_RECORDS:
        raise ValueError('%d fighter-info records, not %d: not the B03 executable' % (found, FIGHTER_INFO_RECORDS))
    return bytes(out)


def copy_fighter_info(exe: str, dest: str) -> str:
    """The fighter-info records of the executable `exe` (SC3AC10.BIN, decrypted and unpacked by tools/sys_font.py exe_image)
    written to `dest` (created) as fighter_info.bin; its path.  A missing file is FileNotFoundError."""
    if not os.path.isfile(exe):
        raise FileNotFoundError('no executable %s (convert.py iso)' % exe)
    from sys_font import exe_image
    data = fighter_info(exe_image(exe))
    os.makedirs(dest, exist_ok=True)
    out = os.path.join(dest, 'fighter_info.bin')
    with open(out, 'wb') as f:
        f.write(data)
    return out


def smoke_tables(img: bytes) -> dict:
    """The smoke's emitter strings of the flat executable image `img`: {strings: the distinct strings (hex), body: BODY_IDS x
    BODY_VARIANTS indices into them, weapon: WEAPON_IDS x WEAPONS, rows: {fighter id: ROW_WEAPONS indices}}.  ValueError when
    the image does not hold SMOKE_STRINGS distinct strings."""
    import smoke_capture as smoke
    index: dict[bytes, int] = {}

    def ref(s):
        assert s is not None                       # body_string answers every id below BODY_IDS
        return index.setdefault(s, len(index))

    body = [ref(smoke.body_string(img, fid, v)) for fid in range(smoke.BODY_IDS) for v in range(smoke.BODY_VARIANTS)]
    weapon = [ref(smoke.weapon_string(img, fid, w)) for fid in range(smoke.WEAPON_IDS) for w in range(smoke.WEAPONS)]
    rows = {}
    at = smoke.WEAPON_ROWS
    while (fid := smoke.image_word(img, at)) < smoke.ROW_END:
        rows[str(fid)] = [ref(smoke.weapon_string(img, fid, w)) for w in range(smoke.ROW_WEAPONS)]
        at += 4 * smoke.ROW_WORDS
    if len(index) != SMOKE_STRINGS:
        raise ValueError('%d smoke strings, not %d: not the B03 executable' % (len(index), SMOKE_STRINGS))
    return dict(strings=[s.hex() for s in index], body=body, weapon=weapon, rows=rows)


def copy_smoke_tables(exe: str, dest: str) -> str:
    """`smoke_tables` of the executable `exe` (SC3AC10.BIN) written to `dest` (created) as smoke_tables.json; its path.  A
    missing file is FileNotFoundError."""
    if not os.path.isfile(exe):
        raise FileNotFoundError('no executable %s (convert.py iso)' % exe)
    from sys_font import exe_image
    data = smoke_tables(exe_image(exe))
    os.makedirs(dest, exist_ok=True)
    out = os.path.join(dest, 'smoke_tables.json')
    with open(out, 'w') as f:
        json.dump(data, f, separators=(',', ':'))
    return out


if __name__ == '__main__':
    if len(sys.argv) == 4 and sys.argv[1] == '--ai':
        print('\n'.join(copy_command_files(sys.argv[2], sys.argv[3])))
    elif len(sys.argv) == 4 and sys.argv[1] == '--mode-data':
        print(copy_mode_data(sys.argv[2], sys.argv[3]))
    elif len(sys.argv) == 4 and sys.argv[1] == '--fighter-info':
        print(copy_fighter_info(sys.argv[2], sys.argv[3]))
    elif len(sys.argv) == 4 and sys.argv[1] == '--smoke-tables':
        print(copy_smoke_tables(sys.argv[2], sys.argv[3]))
    elif len(sys.argv) == 2:
        print('\n'.join(files(sys.argv[1])))
    else:
        sys.exit(__doc__)
