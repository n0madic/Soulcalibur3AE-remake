"""Keep the remake's imported textures lossless: the pins of remake/project.godot's importer_defaults "texture".

    python3 -I tools/import_pins.py <assets dir>            # pin every texture .import under it, print what changed
    python3 -I tools/import_pins.py --check <assets dir>    # list the files off the pins, exit 1 if there are any

The glb files' textures are extracted to PNG files and imported by Godot's texture importer.  Its default leaves Detect 3D
on (`detect_3d/compress_to=1`): an editor session that draws such a texture in a 3D view rewrites its .import to
`compress/mode=2` (VRAM compressed, lossy) with `detect_3d/compress_to=0` and imports it again.  The port needs the stored
pixels: StageMips puts the game's own mip levels into the texture's chain, which a compressed image refuses, and the
picture's texels are compared with the game's.  Its default also gives a texel of alpha below 20 (of
255) the colour of its nearest neighbour of alpha 20 or more, up to four texels away (`process/fix_alpha_border`): the game
draws those texels' own colours where the surface is opaque or its blend does not multiply by As, and filters them into their
neighbours everywhere (4,282 textures of the assets were repainted, 10.6 million texels; stage 0028's ropes came out striped and
twice as bright).  New files take the project's importer defaults; this tool pins the files
imported before them and repairs the ones Detect 3D already changed.

Godot imports a file again when its .import changed (4.7.2: an edited parameter alone does it, the products' .md5 record
left in place), so the next `--import` imports every file this tool rewrote with the pinned parameters; a product made
with Detect 3D on carries the request for it, the new one does not.  A re-compressed file's old products (.s3tc.ctex,
.etc2.ctex) stay behind that import: once the .import names the new one, a later run of this tool removes them (`stale`).
"""
from __future__ import annotations

import os
import re
import sys

PINS = {'compress/mode': '0', 'detect_3d/compress_to': '0', 'process/fix_alpha_border': 'false'}
TEXTURE = 'importer="texture"'
PROJECT_FILE = 'project.godot'
IMPORTED = '.godot/imported'
RECORD = '.md5'
# a product below the project: .godot/imported/<file>-<md5 of its path>, then its format suffix (.ctex, .s3tc.ctex, ..)
PRODUCT = re.compile(r'"res://((%s/[^"]+?-[0-9a-f]{32})\.[^"]+)"' % re.escape(IMPORTED))
PRODUCT_FILE = re.compile(r'^(.+-[0-9a-f]{32})\..+$')


def is_texture(text: str) -> bool:
    """A .import file of the texture importer."""
    return TEXTURE in text


def off_pins(text: str) -> list[str]:
    """The pinned parameters whose value in a .import file's text is another (one the file leaves out is the default's)."""
    out = []
    for key, value in PINS.items():
        m = re.search(r'^%s=(.*)$' % re.escape(key), text, re.MULTILINE)
        if m and m.group(1).strip() != value:
            out.append(key)
    return out


def pinned(text: str) -> str:
    """The .import file's text with every pinned parameter at its value."""
    for key, value in PINS.items():
        text = re.sub(r'^%s=.*$' % re.escape(key), '%s=%s' % (key, value), text, flags=re.MULTILINE)
    return text


def products(text: str) -> dict[str, set[str]]:
    """A .import file's products below the project: base path (no format suffix) -> the product paths it names."""
    out: dict[str, set[str]] = {}
    for path, base in PRODUCT.findall(text):
        out.setdefault(base, set()).add(path)
    return out


def stale(text: str, listing: dict[str, list[str]]) -> list[str]:
    """The files of `listing` (base path -> the paths on disk) that are products the .import file no longer names."""
    out = []
    for base, named in products(text).items():
        for path in listing.get(base, []):
            if path not in named and not path.endswith(RECORD):
                out.append(path)
    return sorted(out)


def product_listing(project: str) -> dict[str, list[str]]:
    """The project's imported products on disk: base path -> their paths below the project."""
    out: dict[str, list[str]] = {}
    folder = os.path.join(project, IMPORTED)
    if project and os.path.isdir(folder):
        for name in os.listdir(folder):
            m = PRODUCT_FILE.match(name)
            if m:
                out.setdefault('%s/%s' % (IMPORTED, m.group(1)), []).append('%s/%s' % (IMPORTED, name))
    return out


def import_files(root: str) -> list[str]:
    """Every texture .import file under `root`, sorted."""
    out = []
    for folder, _, names in os.walk(root):
        for name in names:
            if name.endswith('.import'):
                path = os.path.join(folder, name)
                with open(path, encoding='utf-8') as f:
                    if is_texture(f.read()):
                        out.append(path)
    return sorted(out)


def drift(root: str) -> list[tuple[str, list[str]]]:
    """The texture .import files under `root` that are off the pins: (path, parameters)."""
    out = []
    for path in import_files(root):
        with open(path, encoding='utf-8') as f:
            keys = off_pins(f.read())
        if keys:
            out.append((path, keys))
    return out


def project_of(root: str) -> str:
    """The Godot project's folder holding `root` ('' when there is none above it)."""
    folder = os.path.abspath(root)
    while True:
        if os.path.isfile(os.path.join(folder, PROJECT_FILE)):
            return folder
        parent = os.path.dirname(folder)
        if parent == folder:
            return ''
        folder = parent


def pin(root: str) -> tuple[int, int]:
    """Pin every texture .import under `root`; returns (files rewritten: Godot imports them again, stale products removed)."""
    project = project_of(root)
    listing = product_listing(project)
    rewritten = 0
    removed = 0
    for path in import_files(root):
        with open(path, encoding='utf-8') as f:
            text = f.read()
        if off_pins(text):
            with open(path, 'w', encoding='utf-8') as f:
                f.write(pinned(text))
            rewritten += 1
            continue
        for old in stale(text, listing):               # a pinned file: the products its .import no longer names
            os.remove(os.path.join(project, old))
            removed += 1
    return rewritten, removed


def main(argv: list[str]) -> int:
    check = '--check' in argv
    args = [a for a in argv if a != '--check']
    if len(args) != 1:
        print(__doc__)
        return 2
    root = args[0]
    if not os.path.isdir(root):
        print('import_pins: no folder %s' % root)
        return 1 if check else 0
    if check:
        found = drift(root)
        for path, keys in found:
            print('%s: %s' % (path, ', '.join(keys)))
        print('import_pins: %d texture import(s) off the pins' % len(found))
        return 1 if found else 0
    rewritten, removed = pin(root)
    print('import_pins: %d texture import(s) pinned (Godot imports them again), %d stale product(s) removed' % (rewritten, removed))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
