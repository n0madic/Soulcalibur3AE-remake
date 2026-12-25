#!/usr/bin/env python3
"""The console game's own files of the Lizardman whose tail comes off (docs/formats/a3-scene-package.md 3.3): the fighter id 56 of
Lizardman's demonstration (game mode 10) and of the a3 scene 0xa0.

The console's roster gives the id 56 the CHAR slots 672 and 673, Lizardman's two costumes without the tail, and the WEAP group
1267 .. 1274, Lizardman's weapons with the severed tail as a third part on the weapon joint `buki_3`, which the clips move from
the hip to the floor.  The scene wears the weapon 0 (1267), the demonstration the weapon 1 (1268).  The arcade's DVD holds the
scripts and the clips but none of these files, so the remake takes them from an image of the console disc when there is one;
without them the demonstration is Lizardman's own and the scene draws his second costume.

    python3 -I tools/console_assets.py IMAGE.iso OUT_DIR

writes console_fighter_0672 / 0673.glb and console_weapon_1267 / 1268.glb (`make console-assets CONSOLE=IMAGE.iso` puts them into the remake).
The file ROOT.OLK is found in the image's directory, its archive by the contents of 672 and 1267.  The sound banks are left out: the
arcade's banks do not hold the console's.
"""
from __future__ import annotations

import os
import struct
import sys
from typing import Any, BinaryIO

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import a5_parse as a5  # noqa: E402
import iso_list  # noqa: E402
import olk  # noqa: E402
import sc3_gltf  # noqa: E402
from chunks import split  # noqa: E402

ROOT_OLK = 'ROOT.OLK'
PVD_SECTOR, PVD_ROOT = 16, 156            # the primary volume descriptor and its root directory record
BODY_SLOT, WEAPON_SLOT = 672, 1267        # the console roster's row of the fighter id 56
BODY_SLOTS = (BODY_SLOT, BODY_SLOT + 1)             # the costumes k = 0, 1
WEAPON_SLOTS = (WEAPON_SLOT, WEAPON_SLOT + 1)       # the weapons w = 0 (the scene's), 1 (the demonstration's)
BODY_CHUNKS, WEAPON_CHUNKS = 9, 6         # the console's CHAR file has no weapon package of its own (the arcade's has ten chunks)
TAIL_JOINT, TAIL_BONE = 'buki_3', 'SHIPPO'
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
    f.seek(PVD_SECTOR * iso_list.SEC)
    pvd = f.read(iso_list.SEC)
    if pvd[1:6] != b'CD001':
        raise ValueError('not an ISO9660 image')
    root = iso_list.parse_dirrec(pvd, PVD_ROOT)
    found: list[dict[str, Any]] = []
    iso_list.walk(f, root['lba'], root['size'], '', found)
    for r in found:
        if not r['isdir'] and r['path'].rsplit('/', 1)[-1].split(';')[0].upper() == name:
            return r['lba'] * iso_list.SEC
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
    os.makedirs(out, exist_ok=True)
    paths = []
    for slot, data in files.items():
        g, _ = (sc3_gltf.fighter_gltf if slot in BODY_SLOTS else sc3_gltf.weapon_gltf)(data)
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
