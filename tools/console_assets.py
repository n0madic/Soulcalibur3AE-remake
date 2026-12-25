#!/usr/bin/env python3
"""The console game's own files of the Lizardman whose tail comes off (docs/formats/a3-scene-package.md 3.3): the fighter id 56 of
Lizardman's demonstration (game mode 10) and of the a3 scene 0xa0.

The console's roster gives the id 56 the CHAR slots 672 and 673, Lizardman's two costumes without the tail, 680 and 681, the same two
for the select's EDIT COLOR 1 / 2 (the colour numbers k = 8, 9: the slot is the row's + 8 + (k & 1), FUN_001d3dc0), and the WEAP group
1267 .. 1274, Lizardman's weapons with the severed tail as a third part on the weapon joint `buki_3`, which the clips move from
the hip to the floor.  The files of the two edit colours hold palettes to mix, not colours: they are written recoloured as the
console recolours them at load (tools/edit_color.py), with the executable's default colours of Lizardman, and so are the two tails
of the weapon that only those colour numbers show (`COLOUR_TAILS`).  The scene wears the weapon 0 (1267), the demonstration the weapon 1 (1268).  The arcade's DVD holds the
scripts and the clips but none of these files, so the remake takes them from an image of the console disc when there is one;
without them the demonstration is Lizardman's own and the scene draws his second costume.

    python3 -I tools/console_assets.py IMAGE.iso OUT_DIR

writes console_fighter_0672 / 0673 / 0680 / 0681.glb and console_weapon_1267 / 1268.glb (`make console-assets CONSOLE=IMAGE.iso` puts them into the remake).
The file ROOT.OLK is found in the image's directory, its archive by the contents of 672 and 1267.  The sound banks are left out: the
arcade's banks do not hold the console's.
"""
from __future__ import annotations

import os
import struct
import sys
from typing import Any, BinaryIO

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import a2_gstx  # noqa: E402
import a5_parse as a5  # noqa: E402
import edit_color  # noqa: E402
import iso_list  # noqa: E402
import olk  # noqa: E402
import sc3_gltf  # noqa: E402
from chunks import parse_container, split  # noqa: E402

ROOT_OLK, EXECUTABLE = 'ROOT.OLK', 'SLUS_212.16'
PVD_SECTOR, PVD_ROOT = 16, 156            # the primary volume descriptor and its root directory record
BODY_SLOT, WEAPON_SLOT = 672, 1267        # the console roster's row of the fighter id 56
BODY_SLOTS = (BODY_SLOT, BODY_SLOT + 1, BODY_SLOT + 8, BODY_SLOT + 9)   # the costume and colour numbers k = 0, 1, 8, 9
WEAPON_SLOTS = (WEAPON_SLOT, WEAPON_SLOT + 1)       # the weapons w = 0 (the scene's), 1 (the demonstration's)
BODY_CHUNKS, WEAPON_CHUNKS = 9, 6         # the console's CHAR file has no weapon package of its own (the arcade's has ten chunks)
TAIL_JOINT, TAIL_BONE = 'buki_3', 'SHIPPO'
COLOUR_FIGHTER = 14                       # the loaders of the body and the weapon take the id 56's colours from Lizardman's row
COLOUR_TAILS = {3: 8, 4: 9}               # the weight word that shows a tail -> the only colour number k that sets it
OUTPUTS = {s: 'console_fighter_%04d.glb' % s for s in BODY_SLOTS} | {s: 'console_weapon_%04d.glb' % s for s in WEAPON_SLOTS}


class Window:
    """The file of an image that starts at byte `base`, as `olk` reads one."""

    def __init__(self, f: BinaryIO, base: int) -> None:
        self.f, self.base = f, base

    def seek(self, offset: int) -> None:
        self.f.seek(self.base + offset)

    def read(self, size: int) -> bytes:
        return self.f.read(size)


def find_file(f: BinaryIO, name: str) -> int:
    """The byte offset of the file `name` (any folder, any case) in the ISO9660 image `f`."""
    return file_extent(f, name)[0]


def file_extent(f: BinaryIO, name: str) -> tuple[int, int]:
    """The byte offset and the size of the file `name` (any folder, any case) in the ISO9660 image `f`."""
    f.seek(PVD_SECTOR * iso_list.SEC)
    pvd = f.read(iso_list.SEC)
    if pvd[1:6] != b'CD001':
        raise ValueError('not an ISO9660 image')
    root = iso_list.parse_dirrec(pvd, PVD_ROOT)
    found: list[dict[str, Any]] = []
    iso_list.walk(f, root['lba'], root['size'], '', found)
    for r in found:
        if not r['isdir'] and r['path'].rsplit('/', 1)[-1].split(';')[0].upper() == name:
            return r['lba'] * iso_list.SEC, r['size']
    raise ValueError('no %s in the image' % name)


def model_bones(data: bytes, count: int) -> list[str]:
    """The bone names of a CHAR / WEAP file of `count` chunks, [] for anything else."""
    try:
        ch = split(data)
    except (ValueError, IndexError, struct.error):
        return []
    if len(ch) != count or not a5.is_model_blob(ch[0]):
        return []
    return [b['name'] for b in a5.Model(ch[0]).bones if b['valid']]


def tail_files(root: Window) -> dict[int, bytes]:
    """{slot: file} of OUTPUTS, from the archive of ROOT.OLK whose slots all hold a fighter's body or a weapon with the tail."""
    for _, base in olk.top_archives(root):
        count, data_at, _, _, entries = olk.read_dir(root, base)
        if count <= max(OUTPUTS):
            continue
        files = {}
        for slot in OUTPUTS:
            _, off, size, _ = entries[slot]
            root.seek(base + data_at + off)
            files[slot] = root.read(size)
        tails = [model_bones(files[s], WEAPON_CHUNKS) for s in WEAPON_SLOTS]
        if all(TAIL_JOINT in t and any(TAIL_BONE in n for n in t) for t in tails) and all(
                model_bones(files[s], BODY_CHUNKS) for s in BODY_SLOTS):
            return files
    raise ValueError('no archive holds the body %d and the tail %d' % (BODY_SLOT, WEAPON_SLOT))


def executable(f: BinaryIO) -> bytes:
    """The game's ELF in the image `f`."""
    at, size = file_extent(f, EXECUTABLE)
    f.seek(at)
    return f.read(size)


def drawn_places(model: a5.Model, word: int) -> set[int]:
    """The blob offsets of the palettes and of the lighting constants that the draws of the weight word `word` read."""
    pack = model.h['pack']
    info = a2_gstx.parse(model.blob[pack:model.h['footer']])
    descs = {d['pos']: d for d in info['descs']}
    words = a5.weight_words(model.blob)
    places = set()
    for draw in model.draws:
        if a5.draw_word(draw, words) != word:
            continue
        entry = draw['entry']
        if entry.get('own'):
            places.add(entry['w1'])
        d = descs.get(model.texture_index(entry))
        if d:
            palette = a2_gstx.tex0_fields(d['tex0'])['cbp']
            places |= {pack + u['off'] for u in info['segments'][d['slot']][d['seg']]['uploads'] if u['dbp'] == palette}
    return places


def recoloured(data: bytes, slot: int, elf: bytes) -> bytes:
    """The file of `slot` as the console holds it after loading: a body in its edit colour, a weapon with each tail of COLOUR_TAILS
    in the colour of its k (the console mixes the whole weapon for the one k it is loaded with; no tail is seen at another's)."""
    parsed = parse_container(data)
    if parsed is None:
        raise ValueError('the slot %d is no chunk container' % slot)
    first, end = parsed[1][:2]
    blob = data[first:end]
    if slot in BODY_SLOTS:
        changes = edit_color.patches(blob, edit_color.default_colours(elf, COLOUR_FIGHTER, slot - BODY_SLOT))
    else:
        model, changes = a5.Model(blob), []
        for word, k in COLOUR_TAILS.items():
            places = drawn_places(model, word)
            changes += [p for p in edit_color.patches(blob, edit_color.default_colours(elf, COLOUR_FIGHTER, k)) if p.at in places]
    return data[:first] + edit_color.apply(blob, changes) + data[end:]


def silent(g: Any) -> Any:
    """The glb without its sound banks' names (`extras.sc3_sound`, `extras.sc3_weapon.sound`)."""
    for node in g.j['nodes']:
        extras = node.get('extras', {})
        extras.pop('sc3_sound', None)
        extras.get('sc3_weapon', {}).pop('sound', None)
    return g


def convert(image: str, out: str) -> list[str]:
    """Writes the glb files of `image` (OUTPUTS) into `out`; their paths."""
    with open(image, 'rb') as f:
        files = tail_files(Window(f, find_file(f, ROOT_OLK)))
        elf = executable(f)
    os.makedirs(out, exist_ok=True)
    paths = []
    for slot, data in files.items():
        g, _ = (sc3_gltf.fighter_gltf if slot in BODY_SLOTS else sc3_gltf.weapon_gltf)(recoloured(data, slot, elf))
        paths.append(os.path.join(out, OUTPUTS[slot]))
        silent(g).write(paths[-1])
    return paths


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        print(__doc__)
        return 2
    try:
        for p in convert(argv[1], argv[2]):
            print('%s %d bytes' % (p, os.path.getsize(p)))
    except (OSError, ValueError) as e:
        print('ERROR %s: %s' % (argv[1], e), file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
