#!/usr/bin/env python3
"""The console game's own files for the a3 scene 0xa0 (docs/formats/a3-scene-package.md 3.3): the Lizardman whose tail comes off.

The scene's second fighter is the id 56.  The console's roster gives him the CHAR slot 672, Lizardman's body without his tail,
and the WEAP slot 1267, Lizardman's axe and shield with the severed tail as a third part on the weapon joint `buki_3`, which the
scene's clips move from the hip to the floor.  The arcade's DVD holds the scene and its clips but neither file, so the remake
takes them from an image of the console disc when there is one, and draws him in Lizardman's second costume without them.

    python3 -I tools/console_assets.py IMAGE.iso OUT_DIR

writes console_fighter_0672.glb and console_weapon_1267.glb (`make console-assets CONSOLE=IMAGE.iso` puts them into the remake).
The file ROOT.OLK is found in the image's directory, its archive by the two slots' contents.  The sound banks are left out: the
scene's scripts for this fighter make no sound, and the arcade's banks do not hold the console's.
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
BODY_CHUNKS, WEAPON_CHUNKS = 9, 6         # the console's CHAR file has no weapon package of its own (the arcade's has ten chunks)
TAIL_JOINT, TAIL_BONE = 'buki_3', 'SHIPPO'
OUTPUTS = {BODY_SLOT: 'console_fighter_%04d.glb' % BODY_SLOT, WEAPON_SLOT: 'console_weapon_%04d.glb' % WEAPON_SLOT}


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
    """{slot: file} of the two files, from the archive of ROOT.OLK whose slots hold a fighter's body and a weapon with the tail."""
    for _, base in olk.top_archives(root):
        count, data_at, _, _, entries = olk.read_dir(root, base)
        if count <= WEAPON_SLOT:
            continue
        files = {}
        for slot in OUTPUTS:
            _, off, size, _ = entries[slot]
            root.seek(base + data_at + off)
            files[slot] = root.read(size)
        tail = model_bones(files[WEAPON_SLOT], WEAPON_CHUNKS)
        if TAIL_JOINT in tail and any(TAIL_BONE in n for n in tail) and model_bones(files[BODY_SLOT], BODY_CHUNKS):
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
    """Writes the two glb files of `image` into `out`; their paths."""
    with open(image, 'rb') as f:
        files = tail_files(Window(f, find_file(f, ROOT_OLK)))
    os.makedirs(out, exist_ok=True)
    paths = []
    for slot, exporter in ((BODY_SLOT, sc3_gltf.fighter_gltf), (WEAPON_SLOT, sc3_gltf.weapon_gltf)):
        g, _ = exporter(files[slot])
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
