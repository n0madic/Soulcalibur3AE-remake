"""Tests of tools/import_pins.py: the texture imports' pins, the repair of a file Detect 3D re-imported, and the tree's state.

Regression: an editor session re-imported 208 textures of remake/assets VRAM-compressed (stage 0102, fighters 0008 / 0009:
`compress/mode=2`), StageMips then failed on them with engine errors and `make test` passed.  The project's importer
defaults must carry the pins, and the imported files of remake/assets (when `make import` made them) must be on them.
Regression: the importer's `process/fix_alpha_border` (on by default) repainted the texels of low alpha, which the game draws.
"""
import contextlib
import io
import os
import re
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import import_pins as ip  # noqa: E402

REMAKE = os.path.join(os.path.dirname(HERE), 'remake')


def run(argv):
    """The tool's exit code for `argv`, its report kept off the test's output."""
    with contextlib.redirect_stdout(io.StringIO()):
        return ip.main(argv)

HASH = '1b82e76d8c33528d49c0e2dcb9f36a2e'
BASE = '.godot/imported/a.png-' + HASH

LOSSLESS = '''[remap]

importer="texture"
type="CompressedTexture2D"
path="res://%s.ctex"
metadata={
"vram_texture": false
}

[deps]

source_file="res://assets/a.png"
dest_files=["res://%s.ctex"]

[params]

compress/mode=0
mipmaps/generate=true
detect_3d/compress_to=1
''' % (BASE, BASE)
# as Detect 3D leaves it: VRAM compressed, two products, the detection spent
DRIFTED = '''[remap]

importer="texture"
type="CompressedTexture2D"
path.s3tc="res://%s.s3tc.ctex"
path.etc2="res://%s.etc2.ctex"
metadata={
"imported_formats": ["s3tc_bptc", "etc2_astc"],
"vram_texture": true
}

[deps]

source_file="res://assets/a.png"
dest_files=["res://%s.s3tc.ctex", "res://%s.etc2.ctex"]

[params]

compress/mode=2
mipmaps/generate=true
detect_3d/compress_to=0
''' % (BASE, BASE, BASE, BASE)
SCENE = '[remap]\n\nimporter="scene"\n\n[params]\n\ncompress/mode=2\n'

# the pins' reading of a file
assert ip.is_texture(LOSSLESS) and ip.is_texture(DRIFTED) and not ip.is_texture(SCENE)
assert ip.off_pins(LOSSLESS) == ['detect_3d/compress_to'], ip.off_pins(LOSSLESS)   # lossless, but open to Detect 3D
assert ip.off_pins(DRIFTED) == ['compress/mode'], ip.off_pins(DRIFTED)
fixed = ip.pinned(DRIFTED)
assert ip.off_pins(fixed) == [] and 'compress/mode=0\n' in fixed and 'detect_3d/compress_to=0\n' in fixed
assert fixed.replace('compress/mode=0', 'compress/mode=2') == DRIFTED               # nothing else touched
assert ip.pinned(fixed) == fixed
# the importer's repainting of the low-alpha texels
bordered = fixed + 'process/fix_alpha_border=true\n'
assert ip.off_pins(bordered) == ['process/fix_alpha_border'] and ip.pinned(bordered) == fixed + 'process/fix_alpha_border=false\n'
assert ip.off_pins('[remap]\n\nimporter="texture"\n') == []                         # a parameter left out is the default's
assert ip.products(DRIFTED) == {BASE: {BASE + '.s3tc.ctex', BASE + '.etc2.ctex'}}, ip.products(DRIFTED)
assert ip.products(LOSSLESS) == {BASE: {BASE + '.ctex'}}
# the products the file no longer names (never the .md5 record, never another file's)
on_disk = {BASE: [BASE + '.ctex', BASE + '.s3tc.ctex', BASE + '.etc2.ctex', BASE + '.md5'],
           '.godot/imported/b.png-' + HASH: ['.godot/imported/b.png-%s.ctex' % HASH]}
assert ip.stale(LOSSLESS, on_disk) == [BASE + '.etc2.ctex', BASE + '.s3tc.ctex'], ip.stale(LOSSLESS, on_disk)
assert ip.stale(DRIFTED, on_disk) == [BASE + '.ctex']

with tempfile.TemporaryDirectory() as d:
    assets = os.path.join(d, 'assets')
    imported = os.path.join(d, '.godot', 'imported')
    os.makedirs(os.path.join(assets, 'select'))
    os.makedirs(imported)
    open(os.path.join(d, ip.PROJECT_FILE), 'w').close()
    files = {'a.png.import': DRIFTED, 'select/b.png.import': LOSSLESS.replace('a.png', 'b.png'), 'c.glb.import': SCENE}
    for name, text in files.items():
        with open(os.path.join(assets, name), 'w', encoding='utf-8') as f:
            f.write(text)
    for name in ('a.png-%s.s3tc.ctex' % HASH, 'a.png-%s.etc2.ctex' % HASH, 'a.png-%s.md5' % HASH,
                 'b.png-%s.ctex' % HASH, 'b.png-%s.md5' % HASH):
        open(os.path.join(imported, name), 'w').close()
    assert ip.project_of(assets) == os.path.realpath(d) or ip.project_of(assets) == os.path.abspath(d)
    assert [os.path.relpath(p, assets) for p in ip.import_files(assets)] == ['a.png.import', os.path.join('select', 'b.png.import')]
    assert [(os.path.relpath(p, assets), k) for p, k in ip.drift(assets)] == [
        ('a.png.import', ['compress/mode']), (os.path.join('select', 'b.png.import'), ['detect_3d/compress_to'])]
    assert run(['--check', assets]) == 1
    # both pinned (Godot imports a rewritten file again); the products stay while the .import files name them
    before = sorted(os.listdir(imported))
    assert ip.pin(assets) == (2, 0)
    assert sorted(os.listdir(imported)) == before, os.listdir(imported)
    assert ip.drift(assets) == [] and run(['--check', assets]) == 0
    with open(os.path.join(assets, 'c.glb.import'), encoding='utf-8') as f:
        assert f.read() == SCENE                                                   # another importer's file is left alone
    assert ip.pin(assets) == (0, 0)                                                # a second run changes nothing
    # Godot's import: the new product, the .import naming it; the next run removes the old ones
    with open(os.path.join(assets, 'a.png.import'), 'w', encoding='utf-8') as f:
        f.write(ip.pinned(LOSSLESS))
    open(os.path.join(imported, 'a.png-%s.ctex' % HASH), 'w').close()
    assert ip.pin(assets) == (0, 2)
    assert sorted(os.listdir(imported)) == sorted(['a.png-%s.ctex' % HASH, 'a.png-%s.md5' % HASH, 'b.png-%s.ctex' % HASH,
                                                   'b.png-%s.md5' % HASH])
    assert run(['--check', os.path.join(d, 'none')]) == 1 and run([os.path.join(d, 'none')]) == 0
    assert run([]) == 2

# the project's importer defaults carry every pin (new files import pinned)
with open(os.path.join(REMAKE, 'project.godot'), encoding='utf-8') as f:
    project = f.read()
block = re.search(r'^texture=\{(.*?)^\}', project, re.MULTILINE | re.DOTALL)
assert block, 'remake/project.godot: no importer_defaults entry "texture"'
for key, value in ip.PINS.items():
    assert re.search(r'"%s":\s*%s\b' % (re.escape(key), value), block.group(1)), 'remake/project.godot: %s is not pinned' % key

# the imported textures of remake/assets are on the pins (the folder is generated: nothing to check without it)
ASSETS = os.path.join(REMAKE, 'assets')
if os.path.isdir(ASSETS):
    found = ip.drift(ASSETS)
    assert not found, '%d texture import(s) of remake/assets off the pins (first: %s %s): python3 -I tools/import_pins.py ' \
                      'remake/assets, then import again (make import)' % (len(found), found[0][0], found[0][1])
    print('remake/assets: %d texture imports on the pins' % len(ip.import_files(ASSETS)))
print('OK')
