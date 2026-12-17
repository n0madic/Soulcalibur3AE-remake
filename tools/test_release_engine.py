"""Tests of tools/release_engine.py: the release folder of `make run-release` / `make bench-release` on each desktop system.

Regression: the Makefile unzipped the macOS export template and linked the project with `ln`, so both targets ran on macOS
alone.  The Windows junctions are replaced by symlinks here: only a Windows machine can make them.
"""
import os
import sys
import tempfile
import unittest
import zipfile
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import release_engine as engine  # noqa: E402


def write(path, data=b''):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'wb') as out:
        out.write(data)


def read(path):
    with open(path, 'rb') as data:
        return data.read()


class ReleaseEngineTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = os.path.join(tmp.name, 'a folder with spaces')
        self.templates = os.path.join(root, 'templates')
        self.project = os.path.join(root, 'remake')
        self.release = os.path.join(root, 'work', 'release')
        os.makedirs(self.templates)
        with zipfile.ZipFile(os.path.join(self.templates, 'macos.zip'), 'w') as archive:
            archive.writestr(engine.MACOS_MEMBER, b'macos engine')
        for name, data in (('linux_release.x86_64', b'linux engine'), ('linux_release.arm64', b'linux arm engine'),
                           ('windows_release_x86_64.exe', b'windows engine'),
                           ('windows_release_x86_64_console.exe', b'console')):
            write(os.path.join(self.templates, name), data)
        write(os.path.join(self.project, 'project.godot'), b'[application]\n')
        write(os.path.join(self.project, 'engine', 'swing.gd'), b'extends Node\n')
        write(os.path.join(self.project, '.godot', 'uid_cache.bin'), b'cache')
        write(os.path.join(self.project, '.gdignore'))
        write(os.path.join(self.project, 'override.cfg'), b'the project own')

    def run_tool(self, platform, arch='x86_64'):
        engine.main(['--platform', platform, '--arch', arch, '--templates', self.templates, self.project, self.release])

    def path(self, name):
        return os.path.join(self.release, name)

    def assert_links(self):
        for name in ('project.godot', 'engine', '.godot'):
            self.assertEqual(os.path.realpath(self.path(name)), os.path.realpath(os.path.join(self.project, name)), name)
        # the folder's override.cfg is the Makefile's (SCENE=), written after this tool: the project's is not linked
        self.assertFalse(os.path.lexists(self.path('override.cfg')))
        self.assertFalse(os.path.lexists(self.path('.gdignore')))

    def test_macos(self):
        self.run_tool('macos', 'arm64')
        self.assertEqual(read(self.path('godot_release')), b'macos engine')
        self.assertTrue(os.access(self.path('godot_release'), os.X_OK))
        self.assert_links()

    def test_linux_takes_the_machine_architecture(self):
        for arch, data in (('x86_64', b'linux engine'), ('aarch64', b'linux arm engine')):
            with self.subTest(arch=arch):
                self.run_tool('linux', arch)
                self.assertEqual(read(self.path('godot_release')), data)
                self.assertTrue(os.access(self.path('godot_release'), os.X_OK))
                self.assert_links()

    def test_windows_junctions_the_folders_and_copies_the_files(self):
        junctions = []

        def junction(source, target):
            junctions.append(os.path.basename(target))
            os.symlink(source, target)

        with mock.patch.object(engine, 'make_junction', junction):
            self.run_tool('windows')
            write(os.path.join(self.project, 'project.godot'), b'[rendering]\n')
            self.run_tool('windows')
        self.assertEqual(junctions, ['engine', '.godot'] * 2)
        self.assertFalse(os.path.islink(self.path('project.godot')))
        self.assertEqual(read(self.path('project.godot')), b'[rendering]\n')
        self.assertEqual(read(self.path('godot_release.exe')), b'windows engine')
        self.assertEqual(read(self.path('godot_release.console.exe')), b'console')
        self.assertEqual(read(os.path.join(self.project, 'engine', 'swing.gd')), b'extends Node\n')

    def test_a_changed_template_replaces_the_binary(self):
        self.run_tool('linux')
        source = os.path.join(self.templates, 'linux_release.x86_64')
        write(source, b'an older version of another size')
        os.utime(source, (0, 0))
        self.run_tool('linux')
        self.assertEqual(read(self.path('godot_release')), b'an older version of another size')

    def test_an_empty_folder_gives_way(self):
        # as a junction does on Windows: neither a link nor a file, removed by rmdir
        os.makedirs(self.path('engine'))
        self.run_tool('linux')
        self.assertTrue(os.path.islink(self.path('engine')))

    def test_a_folder_with_files_is_not_removed(self):
        write(os.path.join(self.release, 'engine', 'kept.txt'), b'kept')
        with self.assertRaises(OSError):
            self.run_tool('linux')
        self.assertEqual(read(os.path.join(self.release, 'engine', 'kept.txt')), b'kept')

    def test_what_is_missing_is_named(self):
        os.remove(os.path.join(self.templates, 'macos.zip'))
        with self.assertRaisesRegex(SystemExit, 'export template'):
            self.run_tool('macos')
        with self.assertRaisesRegex(SystemExit, 'mips'):
            self.run_tool('linux', 'mips')
        os.remove(os.path.join(self.project, '.godot', 'uid_cache.bin'))
        os.rmdir(os.path.join(self.project, '.godot'))
        with self.assertRaisesRegex(SystemExit, 'make import'):
            self.run_tool('linux')


if __name__ == '__main__':
    unittest.main()
