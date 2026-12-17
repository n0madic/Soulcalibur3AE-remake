#!/usr/bin/env python3
"""text_bank.py - the executable's system text banks for the remake (docs/04 4.1 / 5.1, docs/05 4 "Text pipeline").

Text bank 6 of sc3_text_get (FUN_001907f8, text id 0x6000001 + i = string i) is embedded in the executable: a Japanese table at
B03 0x41b128 (A10 0x41b728) and an English one at B03 0x41e768 (A10 0x41ed68), each {u32 language (0 / 1), u32 count (551),
u32 offsets[count] from the strings' start, NUL-terminated strings}; the board's area picks one (DAT_0055bd55).  The English
bytes are Latin-1.  In the Japanese table a byte >= 0x80 starts a two-byte glyph code (hi << 8 | lo) of the second text engine
(docs/05 4.3: its kana and kanji); the export keeps each such code as the character U+F0000 + code (the supplementary private
use area), so the remake's KanjiFont draws it as the game does without a Unicode mapping (tools/ee_glyphs.py decodes the kana).

The executable's names go with the banks (`names`), so the sources hold none (docs/08 section 2): `fighters`, the profile
records' names in capitals (sc3_profile_name_upper: record +4 of each fighter id below 0x80, '' without a record; the HUD, the
select, the VS screen, the rankings and the name entries draw them), `rank_defaults`, the ten names the ranking reset writes
(sc3_rank_name_list, FUN_002b9c68: inline literals at B03 0x4d73d0 / A10 0x4d79d0 after the ranking task's class name
"RankMana", each NUL-terminated and padded to 8 bytes), and `mina`, the name entry's literal for fighter 2 (FUN_001a2750: B03
0x4d7370 / A10 0x4d7970, after "NaEnMeBo").  The stage names are bank texts already (the stage select's records name their
text ids, remake/engine/roster.gd STAGE_TEXT_IDS).

The output is an empty glb whose root node carries extras.sc3_text_bank = {"ja": [551 strings], "en": [551 strings],
"names": {"fighters": [128], "rank_defaults": [10], "mina": name}}.

`word_lists_gltf` turns the ranking name entry's word lists a2 0267 .. 0270 (CR LF separated, NUL padded; entry for entry the
executable's pointer tables B03 0x437c20 / 0x438088 / 0x437ba0 / 0x437c40 that FUN_00205378 checks a name against, docs/03 2.4
"The ranking name entry") into an empty glb whose root carries extras.sc3_word_lists = [[words of 0267], .., [words of 0270]];
the remake loads them at run time (remake/engine/word_filter.gd), the sources never hold them.

Usage: python3 -I tools/text_bank.py <SC3AC10.BIN> <out.glb>
"""
import os
import struct
import sys
from typing import Any

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from gltf import Gltf  # noqa: E402
from sys_font import PROFILE_UPPER, profile_strings  # noqa: E402

BASE = 0x100000
ADDR_JA = 0x41B128          # B03 (A10 0x41b728)
ADDR_EN = 0x41E768          # B03 (A10 0x41ed68)
COUNT = 551
CODE_BASE = 0xF0000         # a Japanese glyph code c -> chr(CODE_BASE + c)
WIDE = 0x80                 # a byte from here on starts a two-byte code
RANK_DEFAULTS = 0x4D73D0    # B03 (A10 0x4d79d0): sc3_rank_name_list's literals, ZASALAMEL first
RANK_DEFAULT_COUNT = 10
RANK_TAG = (0x4D73C0, b'RankMana')   # the ranking task's class name just before them
MINA = 0x4D7370             # B03 (A10 0x4d7970): FUN_001a2750's name for fighter 2
MINA_TAG = (0x4D7360, b'NaEnMeBo')   # the name entry's task name just before it
LITERAL_ALIGN = 8           # each literal NUL-terminated and padded to 8 bytes


def table(img, addr):
    """The strings (bytes) of the table at `addr`; raises ValueError when its header is not a 551-string table."""
    o = addr - BASE
    if o < 0 or o + 8 > len(img):
        raise ValueError('text table 0x%x: outside the image' % addr)
    _, n = struct.unpack_from('<II', img, o)
    if n != COUNT:
        raise ValueError('text table 0x%x: %d strings, not %d' % (addr, n, COUNT))
    offs = struct.unpack_from('<%dI' % n, img, o + 8)
    base = o + 8 + 4 * n
    return [img[base + x:img.index(b'\0', base + x)] for x in offs]


def ja_text(b):
    """A Japanese string: single bytes as themselves, each two-byte code as chr(CODE_BASE + code)."""
    out = []
    i = 0
    while i < len(b):
        if b[i] >= WIDE and i + 1 < len(b):
            out.append(chr(CODE_BASE + (b[i] << 8 | b[i + 1])))
            i += 2
        else:
            out.append(chr(b[i]))
            i += 1
    return ''.join(out)


def banks(img):
    """{"ja": [...], "en": [...]} from the flat B03 image `img` (base 0x100000)."""
    return dict(ja=[ja_text(s) for s in table(img, ADDR_JA)], en=[s.decode('latin1') for s in table(img, ADDR_EN)])


def _cstr(img, addr):
    o = addr - BASE
    return img[o:img.index(b'\0', o)]


def _tagged(img, tag):
    """Raises ValueError unless the bytes at tag[0] are tag[1] (the literals' neighbourhood in this build)."""
    o = tag[0] - BASE
    if img[o:o + len(tag[1])] != tag[1]:
        raise ValueError('no %s at 0x%x: not the B03 image' % (tag[1].decode(), tag[0]))


def literals(img, addr, count):
    """`count` NUL-terminated latin-1 literals from `addr`, each padded to LITERAL_ALIGN bytes."""
    out = []
    for _ in range(count):
        b = _cstr(img, addr)
        out.append(b.decode('latin1'))
        addr += (len(b) + LITERAL_ALIGN) // LITERAL_ALIGN * LITERAL_ALIGN
    return out


def names(img):
    """{"fighters": [128], "rank_defaults": [10], "mina": name} of the flat B03 image `img` (the module doc)."""
    _tagged(img, RANK_TAG)
    _tagged(img, MINA_TAG)
    return dict(fighters=profile_strings(img, PROFILE_UPPER), rank_defaults=literals(img, RANK_DEFAULTS, RANK_DEFAULT_COUNT),
                mina=_cstr(img, MINA).decode('latin1'))


def bank_gltf(img):
    """The banks and the names as an empty glb (extras.sc3_text_bank) and the manifest's info."""
    b: dict[str, Any] = banks(img)
    b['names'] = names(img)
    g = Gltf()
    g.scene([g.node('text_bank', extras=dict(sc3_text_bank=b))])
    wide = sum(1 for s in b['ja'] if any(ord(c) >= CODE_BASE for c in s))
    return g, dict(strings=len(b['en']), wide_ja=wide, fighters=sum(1 for n in b['names']['fighters'] if n))


WORD_LISTS = (0x10B, 0x10C, 0x10D, 0x10E)     # a2 0267 .. 0270


def word_list(b):
    """One list file: its CR LF separated entries (Latin-1), the NUL padding and empty lines dropped."""
    return [w.decode('latin1') for w in b.rstrip(b'\0').split(b'\r\n') if w]


def word_lists_gltf(files):
    """The four lists (bytes, in the order of WORD_LISTS) as an empty glb (extras.sc3_word_lists) and the manifest's info."""
    lists = [word_list(b) for b in files]
    g = Gltf()
    g.scene([g.node('word_lists', extras=dict(sc3_word_lists=lists))])
    return g, dict(words=[len(x) for x in lists])


def main(argv):
    if len(argv) != 3:
        print(__doc__)
        return 2
    import sys_font
    g, info = bank_gltf(sys_font.exe_image(argv[1]))
    g.write(argv[2])
    print('%s: %d strings, %d Japanese with wide codes' % (argv[2], info['strings'], info['wide_ja']))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
