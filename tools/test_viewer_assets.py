"""Tests of tools/viewer_assets.py: the viewer's file list follows the roster, not convert.py's 608 + 2 k pairing."""
import os
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import viewer_assets as va  # noqa: E402

r = {k: (char, pack) for k, char, pack, _ in va.roster()}
assert len(r) == 30 and sorted(r) == list(range(30)), len(r)
assert r[0] == (8, 608) and r[7] == (50, 622)                    # Mitsurugi, Rock: pairs of files
assert r[8] == (56, 624) and r[9] == (62, 625)                   # Hwang's single file shifts the packs after it
# regression: convert.py's pairing (block k <-> 608 + 2 k) gave Xianghua (block 11, fighter 0074) 630 / 631, which hold the
# small file of Xianghua and the large one of Lizardman (docs/data/a5_catalog.csv)
assert r[11] == (74, 629) and r[12] == (80, 631)
assert r[29] == (182, 662)                                       # Amy
# Olcadan (the random-fighter id) has no pack; the game's slot function remaps Abyss to Zasalamel's pack and Night Terror to
# Nightmare's (their own rows name the unused KH10 files 660 / 661), docs/04 2.2
assert r[26] == (164, None) and r[27] == (170, 656) and r[28] == (176, 635)
assert r[25] == (158, 656) and r[22] == (140, 651) and r[23] == (146, 652)

with tempfile.TemporaryDirectory() as d:
    for sub, names in (('stages', ['stage_0102.glb', 'stage_0000.glb', 'x.txt']),
                       ('fighters', ['fighter_0074.glb', 'fighter_0075.glb', 'fighter_0077.glb', 'fighter_0079.glb', 'fighter_0080.glb',
                                     'fighter_0164.glb', 'fighter_0169.glb']),
                       ('motions', ['motions_0629.glb', 'motions_0630.glb']),
                       ('weapons', ['weapon_0456.glb', 'weapon_0463.glb', 'weapon_0464.glb', 'weapon_0576.glb', 'weapon_0999.glb'])):
        os.makedirs(os.path.join(d, sub))
        for n in names:
            open(os.path.join(d, sub, n), 'w').close()
    got = va.files(d)
    # every variant of Xianghua (block 11: slots 74 .. 79) that exists, in slot order, then her pack, her small file (630: her
    # demonstration's kata) and her weapons (WEAP slots 456 .. 463: j = 0 .. 7); Lizardman's file (slot 80) and weapon 0464 are
    # listed without a pack file (only what exists is listed; the viewer's catalog hides a fighter without its pack), weapon 0999
    # belongs to nobody
    assert got == ['stages/stage_0000.glb', 'stages/stage_0102.glb', 'fighters/fighter_0074.glb', 'fighters/fighter_0075.glb',
                   'fighters/fighter_0077.glb', 'fighters/fighter_0079.glb', 'motions/motions_0629.glb', 'motions/motions_0630.glb',
                   'weapons/weapon_0456.glb',
                   'weapons/weapon_0463.glb', 'fighters/fighter_0080.glb', 'weapons/weapon_0464.glb',
                   'fighters/fighter_0164.glb', 'fighters/fighter_0169.glb', 'weapons/weapon_0576.glb'], got
    # regression: Olcadan (the random-fighter id, block 26) has no pack, so his body used to be left out; the captured bouts
    # load it (+0x232c = 0x25).  His weapons (WEAP 576 .. 583) are listed: in a bout he wears the picked fighter's weapon 7, in his
    # demonstration his own weapon 1
    assert va.random_char() == 164
    # the select's files (tools/convert.py: select/) come last, sorted
    os.makedirs(os.path.join(d, 'select'))
    for n in ['select_ui.glb', 'select_bg_0038.glb', 'select_motions.glb', 'notes.txt']:
        open(os.path.join(d, 'select', n), 'w').close()
    assert va.files(d)[len(got):] == ['select/select_bg_0038.glb', 'select/select_motions.glb', 'select/select_ui.glb'], va.files(d)

# Night Terror (block 28) plays Nightmare's pack, and his own copy of it (tools/convert.py: on his model and weapon layer) follows it;
# Nightmare's own entry (block 14) lists that pack first
with tempfile.TemporaryDirectory() as d:
    for sub, names in (('fighters', ['fighter_0176.glb']), ('motions', ['motions_0635.glb', 'motions_0635_39.glb']),
                       ('weapons', ['weapon_0592.glb'])):
        os.makedirs(os.path.join(d, sub))
        for n in names:
            open(os.path.join(d, sub, n), 'w').close()
    os.makedirs(os.path.join(d, 'stages'))
    got = va.files(d)
    assert got == ['motions/motions_0635.glb', 'fighters/fighter_0176.glb', 'motions/motions_0635.glb', 'motions/motions_0635_39.glb',
                   'weapons/weapon_0592.glb'], got

# --ai: the roster's command files (a1 slot fighter id x 8: Mitsurugi 8, Olcadan's legacy file 296, Amy 384), raw, in slot order;
# slots of no roster entry (320: char 40, not in the roster) and missing files are left out
with tempfile.TemporaryDirectory() as d:
    for slot, head in ((8, 7), (296, 7), (320, 7), (384, 7)):
        with open(os.path.join(d, '%04d.bin' % slot), 'wb') as f:
            f.write(head.to_bytes(4, 'little') + bytes(32))
    got = va.command_files(d)
    assert got == [(os.path.join(d, '0008.bin'), 'cmd_0008.bin'), (os.path.join(d, '0296.bin'), 'cmd_0296.bin'),
                   (os.path.join(d, '0384.bin'), 'cmd_0384.bin')], got
    # a roster slot holding another kind of file (a text file's string count) is refused, not copied
    with open(os.path.join(d, '0016.bin'), 'wb') as f:
        f.write((825).to_bytes(4, 'little'))
    try:
        va.command_files(d)
        raise AssertionError('a text file passed as a command file')
    except ValueError:
        pass
    os.remove(os.path.join(d, '0016.bin'))
    # the copy (`make import`): the files under their names; a missing a1 directory fails instead of copying nothing
    dest = os.path.join(d, 'out', 'ai')
    assert va.copy_command_files(d, dest) == ['cmd_0008.bin', 'cmd_0296.bin', 'cmd_0384.bin'], os.listdir(dest)
    with open(os.path.join(dest, 'cmd_0296.bin'), 'rb') as f:
        assert f.read() == (7).to_bytes(4, 'little') + bytes(32)
    try:
        va.copy_command_files(os.path.join(d, 'no_a1'), dest)
        raise AssertionError('a missing a1 directory copied nothing without an error')
    except FileNotFoundError:
        pass

# the small KH11 files (the catalog's "KH11 small"): the katas (Mitsurugi 609 .. Zasalamel 657) and Olcadan's two files 658 / 659;
# Hwang, Li Long and Amy have none, so the file after their pack is the next fighter's pack (625, 652), not a kata
small = va.small_slots()
assert {609, 628, 630, 653, 655, 657, 658, 659} <= small and not {608, 624, 625, 651, 652, 656, 660, 661, 662} & small, sorted(small)
assert va.own_motion(0x25) == 658 and va.own_motion(0x24) == 656 and va.own_motion(0x99) is None
# the small file right after an entry's pack is listed after it (the demonstration's kata, sc3_motion_slot's s4 + 1);
# regression: Zasalamel's three small files kept only the last (659) and his kata 657 was left out
with tempfile.TemporaryDirectory() as d:
    for sub, names in (('fighters', ['fighter_0158.glb']), ('motions', ['motions_0656.glb', 'motions_0657.glb', 'motions_0659.glb']),
                       ('stages', [])):
        os.makedirs(os.path.join(d, sub))
        for n in names:
            open(os.path.join(d, sub, n), 'w').close()
    got = va.files(d)
    # (Olcadan, block 26, lists his own kata 659; Abyss, block 27, lists Zasalamel's pack again: he plays it; not its small file)
    assert got == ['fighters/fighter_0158.glb', 'motions/motions_0656.glb', 'motions/motions_0657.glb', 'motions/motions_0659.glb',
                   'motions/motions_0656.glb'], got
# every entry with a demonstration record gets its kata: Kilik his small file 628 (regression: the kata went by the catalog's owner
# of the small file, which names Zasalamel for Olcadan's 659), Abyss his copy of Zasalamel's kata (0657_38), Olcadan his own 659
with tempfile.TemporaryDirectory() as d:
    for sub, names in (('fighters', ['fighter_0068.glb', 'fighter_0164.glb', 'fighter_0170.glb']),
                       ('motions', ['motions_0627.glb', 'motions_0628.glb', 'motions_0656.glb', 'motions_0656_38.glb', 'motions_0657.glb',
                                    'motions_0657_38.glb', 'motions_0658.glb', 'motions_0659.glb']),
                       ('weapons', ['weapon_0577.glb', 'weapon_0585.glb']), ('stages', [])):
        os.makedirs(os.path.join(d, sub))
        for n in names:
            open(os.path.join(d, sub, n), 'w').close()
    got = va.files(d)
    assert got == ['fighters/fighter_0068.glb', 'motions/motions_0627.glb', 'motions/motions_0628.glb', 'motions/motions_0656.glb',
                   'motions/motions_0657.glb', 'fighters/fighter_0164.glb', 'motions/motions_0659.glb', 'weapons/weapon_0577.glb',
                   'fighters/fighter_0170.glb', 'motions/motions_0656.glb', 'motions/motions_0656_38.glb', 'motions/motions_0657_38.glb',
                   'weapons/weapon_0585.glb'], got

# --mode-data: a2/0534 copied as mode_data.bin; a missing file, another size or a record 0 other than the default record fails
with tempfile.TemporaryDirectory() as d:
    table = bytearray(va.MODE_DATA_RECORD * va.MODE_DATA_RECORDS)
    table[:4] = va.MODE_DATA_DEFAULT.to_bytes(4, 'little')
    table[0x24 * 40:0x24 * 40 + 4] = (1660).to_bytes(4, 'little')
    src = os.path.join(d, '%04d.bin' % va.MODE_DATA_SLOT)
    try:
        va.copy_mode_data(d, os.path.join(d, 'out'))
        raise AssertionError('a missing MODE DATA file copied nothing without an error')
    except FileNotFoundError:
        pass
    for bad in (bytes(table[:-1]), bytes(4) + bytes(table[4:])):
        with open(src, 'wb') as f:
            f.write(bad)
        try:
            va.copy_mode_data(d, os.path.join(d, 'out'))
            raise AssertionError('a malformed MODE DATA file was copied')
        except ValueError:
            pass
    with open(src, 'wb') as f:
        f.write(table)
    out = va.copy_mode_data(d, os.path.join(d, 'out'))
    assert out == os.path.join(d, 'out', 'mode_data.bin')
    with open(out, 'rb') as f:
        assert f.read() == table

# --fighter-info: the records of the pointer table by id, zero where it holds none; a pointer outside the image, a short image
# or another record count fails, as does a missing executable
img = bytearray(va.FIGHTER_INFO_TABLE - va.EXE_BASE + 4 * va.FIGHTER_INFO_IDS + va.FIGHTER_INFO_RECORDS * va.FIGHTER_INFO_RECORD)
recs = va.FIGHTER_INFO_TABLE - va.EXE_BASE + 4 * va.FIGHTER_INFO_IDS
for k in range(va.FIGHTER_INFO_RECORDS):
    i = k + 1 + (k >= 9)                                         # id 10 without a record
    o = recs + k * va.FIGHTER_INFO_RECORD
    t = va.FIGHTER_INFO_TABLE - va.EXE_BASE + 4 * i
    img[t:t + 4] = (va.EXE_BASE + o).to_bytes(4, 'little')
    img[o:o + va.FIGHTER_INFO_RECORD] = bytes([i]) * va.FIGHTER_INFO_RECORD
got = va.fighter_info(bytes(img))
assert len(got) == va.FIGHTER_INFO_IDS * va.FIGHTER_INFO_RECORD
assert got[:va.FIGHTER_INFO_RECORD] == bytes(va.FIGHTER_INFO_RECORD)                    # id 0: none
assert got[10 * va.FIGHTER_INFO_RECORD:11 * va.FIGHTER_INFO_RECORD] == bytes(va.FIGHTER_INFO_RECORD)
assert got[0x24 * va.FIGHTER_INFO_RECORD:0x25 * va.FIGHTER_INFO_RECORD] == bytes([0x24]) * va.FIGHTER_INFO_RECORD
assert got[va.FIGHTER_INFO_RECORDS * va.FIGHTER_INFO_RECORD:][:va.FIGHTER_INFO_RECORD] == bytes([va.FIGHTER_INFO_RECORDS]) * va.FIGHTER_INFO_RECORD
# each case fails on its own check (regression: the short image held id 1's whole pointer and failed on the pointer's check)
id1 = va.FIGHTER_INFO_TABLE - va.EXE_BASE + 4
for bad, why in ((bytes(img[:id1 + 2]), 'ends inside'),                                         # the image ends in id 1's pointer
                 (bytes(img[:id1]) + (0x7fffff00).to_bytes(4, 'little') + bytes(img[id1 + 4:]), 'outside the image'),
                 (bytes(img[:id1]) + bytes(4) + bytes(img[id1 + 4:]), 'records, not')):     # 164 records
    try:
        va.fighter_info(bad)
        raise AssertionError('a malformed fighter-info table was read')
    except ValueError as e:
        assert why in str(e), (why, str(e))
with tempfile.TemporaryDirectory() as d:
    try:
        va.copy_fighter_info(os.path.join(d, 'SC3AC10.BIN'), os.path.join(d, 'out'))
        raise AssertionError('a missing executable wrote nothing without an error')
    except FileNotFoundError:
        pass

# --smoke-tables: the three tables resolved to indices into the distinct strings; a row's id is its key; an image with another
# number of strings is not the executable
import smoke_capture as smoke  # noqa: E402

img = bytearray(smoke.LAYER_SIZES - smoke.IMAGE_BASE)
strings_at = 0x300000 - smoke.IMAGE_BASE


def word(addr, value):
    img[addr - smoke.IMAGE_BASE:addr - smoke.IMAGE_BASE + 4] = value.to_bytes(4, 'little')


def place(k):
    s = bytes([ord('A'), k, 0, 1]) + bytes([k]) * 8        # letter, two bytes, one 8-byte record
    img[strings_at + 16 * k:strings_at + 16 * k + len(s)] = s
    return smoke.IMAGE_BASE + strings_at + 16 * k


at = [place(k) for k in range(va.SMOKE_STRINGS)]
for i in range(smoke.BODY_IDS * smoke.BODY_VARIANTS):
    word(smoke.BODY_TABLE + 4 * i, at[i % 60])
for i in range(smoke.WEAPON_IDS * smoke.WEAPONS):
    word(smoke.WEAPON_TABLE + 4 * i, at[60 + i % 35])
word(smoke.WEAPON_ROWS, 0x30)
for w in range(smoke.ROW_WEAPONS):
    word(smoke.WEAPON_ROWS + 4 * (w + 1), at[95] if w == 6 else at[60 + w])
word(smoke.WEAPON_ROWS + 4 * smoke.ROW_WORDS, smoke.ROW_END)
got = va.smoke_tables(bytes(img))
assert len(got['strings']) == va.SMOKE_STRINGS and len(set(got['strings'])) == va.SMOKE_STRINGS
assert (len(got['body']), len(got['weapon']), list(got['rows'])) == (320, 360, ['48'])
assert got['strings'][got['body'][61]] == smoke.string_at(bytes(img), at[1]).hex()
assert got['strings'][got['weapon'][36]] == smoke.string_at(bytes(img), at[61]).hex()
assert got['strings'][got['rows']['48'][6]] == smoke.string_at(bytes(img), at[95]).hex()
word(smoke.WEAPON_ROWS + 4 * 7, at[60])                          # the 96th string is named by nothing
try:
    va.smoke_tables(bytes(img))
    raise AssertionError('tables with 95 strings were read')
except ValueError as e:
    assert '95 smoke strings' in str(e), str(e)
with tempfile.TemporaryDirectory() as d:
    try:
        va.copy_smoke_tables(os.path.join(d, 'SC3AC10.BIN'), os.path.join(d, 'out'))
        raise AssertionError('a missing executable wrote nothing without an error')
    except FileNotFoundError:
        pass
print('OK')
