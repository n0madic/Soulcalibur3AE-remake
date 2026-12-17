"""The release folder of `make run-release` / `make bench-release`: Godot's export template put beside the project.

    python3 -I tools/release_engine.py --platform macos|linux|windows --arch <uname -m> --templates <dir> remake work/release

The template takes no `--path` and finds the project only beside its own file (it is built with disable_path_overrides),
so the release folder holds its binary (`godot_release`; on Windows `godot_release.exe` and the console wrapper
`godot_release.console.exe`, which prints to the terminal) and a link to each entry of the project, the generated `.godot`
too.  macOS and Linux links are symlinks.  On Windows the folders become junctions (they need no privilege, unlike
symlinks; MSYS `ln -s` would copy the gigabytes of assets) and the files are copied anew at every run.  The project's own
`override.cfg` is not taken: the folder's is the Makefile's (SCENE=).
"""
from __future__ import annotations

import argparse
import os
import shutil
import sys
import zipfile

MACOS_MEMBER = 'macos_template.app/Contents/MacOS/godot_macos_release.universal'
# `uname -m` -> the architecture of the Linux and Windows templates' names (macOS's binary is universal)
ARCHES = {'x86_64': 'x86_64', 'amd64': 'x86_64', 'aarch64': 'arm64', 'arm64': 'arm64',
          'i386': 'x86_32', 'i686': 'x86_32', 'armv7l': 'arm32'}
GENERATED = '.godot'
OVERRIDE = 'override.cfg'


def template_files(platform: str, arch: str) -> list[tuple[str, str | None, str]]:
    """(a file of the templates folder, its member if it is a zip, its name in the release folder) of the engine."""
    if platform == 'macos':
        return [('macos.zip', MACOS_MEMBER, 'godot_release')]
    if arch not in ARCHES:
        sys.exit(f'no export template for the architecture {arch}')
    if platform == 'linux':
        return [(f'linux_release.{ARCHES[arch]}', None, 'godot_release')]
    return [(f'windows_release_{ARCHES[arch]}.exe', None, 'godot_release.exe'),
            (f'windows_release_{ARCHES[arch]}_console.exe', None, 'godot_release.console.exe')]


def put_binary(source: str, member: str | None, target: str) -> None:
    """Copy (or unzip) the template to `target`, executable, unless it is there, as large and not older."""
    if not os.path.isfile(source):
        sys.exit(f'no export template {source}: install the export templates of this Godot version (the editor: '
                 'Editor > Manage Export Templates), or set TEMPLATES=<their folder>')
    if member is None:
        size = os.path.getsize(source)
    else:
        with zipfile.ZipFile(source) as archive:
            size = archive.getinfo(member).file_size
    if (os.path.isfile(target) and os.path.getsize(target) == size
            and os.path.getmtime(target) >= os.path.getmtime(source)):
        return
    part = target + '.tmp'
    if member is None:
        shutil.copyfile(source, part)
    else:
        with zipfile.ZipFile(source) as archive, archive.open(member) as data, open(part, 'wb') as out:
            shutil.copyfileobj(data, out)
    os.chmod(part, 0o755)
    os.replace(part, target)


def make_junction(source: str, target: str) -> None:
    if sys.platform != 'win32':
        raise OSError(f'no junction {target}: the Windows release folder is made on Windows')
    import _winapi
    _winapi.CreateJunction(source, target)


def remove_entry(path: str) -> None:
    """Remove an earlier run's entry (a link, a copied file or a junction), never what a link points to."""
    if os.path.islink(path) or os.path.isfile(path):
        os.unlink(path)
    elif os.path.lexists(path):
        os.rmdir(path)  # a junction; a folder that holds files raises instead


def link_project(project: str, release: str, platform: str) -> None:
    generated = os.path.join(project, GENERATED)
    if not os.path.isdir(generated):
        sys.exit(f'{generated} is missing: run make import first')
    names = sorted(name for name in os.listdir(project) if not name.startswith('.') and name != OVERRIDE)
    for name in names + [GENERATED]:
        source = os.path.abspath(os.path.join(project, name))
        target = os.path.join(release, name)
        remove_entry(target)
        if platform != 'windows':
            os.symlink(source, target)
        elif os.path.isdir(source):
            make_junction(source, target)
        else:
            shutil.copyfile(source, target)


def main(argv: list[str] | None = None) -> None:
    parser = argparse.ArgumentParser(description='The release folder of make run-release / make bench-release.')
    parser.add_argument('--platform', required=True, choices=('macos', 'linux', 'windows'))
    parser.add_argument('--arch', required=True, help='`uname -m` of the system that runs the engine')
    parser.add_argument('--templates', required=True, help="the export templates' folder of the engine's version")
    parser.add_argument('project', help='the Godot project (remake)')
    parser.add_argument('release', help='the release folder (work/release)')
    args = parser.parse_args(argv)
    os.makedirs(args.release, exist_ok=True)
    for name, member, as_name in template_files(args.platform, args.arch):
        put_binary(os.path.join(args.templates, name), member, os.path.join(args.release, as_name))
    link_project(args.project, args.release, args.platform)


if __name__ == '__main__':
    main()
