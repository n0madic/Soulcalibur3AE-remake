#!/usr/bin/env python3
"""ee_glyphs.py - decode the 16-bit glyph codes used by the Japanese/Korean texts of SC3 Arcade Edition.

Code format (see docs/04-content-tables.md section 4.2):
    byte < 0x80            : ASCII (also the markup characters $ # % ...)
    byte >= 0x80, + next   : 2-byte code, glyph index = ((b0 << 8) | b1) >> 3   (b1 & 7 == 7 always)
The glyph index is the cell number in the font atlas (a2 slot 17 for Japanese, 18 for Korean).
Decoded so far (all confirmed by names/words whose reading is known):
    0x1300-0x134d  hiragana   (ぁ-ん order: big kana followed by its small form, no small tsu/ya/yu/yo here)
    0x134e-0x139b  katakana   (same order), 0x139c ヴ, 0x139f ー, 0x13a6-0x13a9 ッ ャ ュ ョ
    0x1400 、 0x1401 。
Everything else (kanji pages 0x15xx-0x1cxx, symbols 0x11xx-0x12xx, rest of 0x14xx) is left as <hex index>;
the atlas stores kanji in Unicode (radical) order, so the remaining mapping needs the atlas bitmaps (OCR) or the font metrics table.

Usage: python3 -I tools/ee_glyphs.py <sc3game_dec.bin> [outfile.tsv]
"""
import contextlib
import sys

HIRA = "あぁいぃうぅえぇおぉかがきぎくぐけげこごさざしじすずせぜそぞただちぢつづてでとどなにぬねのはばぱひびぴふぶぷへべぺほぼぽまみむめもやゆよらりるれろわゐゑをん"
KATA = "アァイィウゥエェオォカガキギクグケゲコゴサザシジスズセゼソゾタダチヂツヅテデトドナニヌネノハバパヒビピフブプヘベペホボポマミムメモヤユヨラリルレロワヰヱヲン"

TABLE = {}
for i, c in enumerate(HIRA):
    TABLE[0x1300 + i] = c
for i, c in enumerate(KATA):
    TABLE[0x134E + i] = c
TABLE.update({0x139C: "ヴ", 0x139F: "ー", 0x13A6: "ッ", 0x13A7: "ャ", 0x13A8: "ュ", 0x13A9: "ョ", 0x1400: "、", 0x1401: "。"})


def decode(s: bytes) -> str:
    out = []
    i = 0
    while i < len(s):
        b = s[i]
        if b >= 0x80 and i + 1 < len(s):
            k = ((b << 8) | s[i + 1]) >> 3
            out.append(TABLE.get(k, "<%x>" % k))
            i += 2
        else:
            out.append(chr(b))
            i += 1
    return "".join(out)


def main():
    sys.path.insert(0, __file__.rsplit("/", 1)[0])
    import ee_tables
    img = ee_tables.Image(sys.argv[1])
    _, ja = img.text_table(ee_tables.ADDR_TEXT_JA)
    _, en = img.text_table(ee_tables.ADDR_TEXT_EN)
    with contextlib.ExitStack() as stack:
        out = stack.enter_context(open(sys.argv[2], "w", encoding="utf-8")) if len(sys.argv) > 2 else sys.stdout
        for i, (j, e) in enumerate(zip(ja, en)):
            out.write("%d\t%s\t%s\n" % (i, decode(j).replace("\n", "\\n"), e.decode("latin1").replace("\n", "\\n")))


if __name__ == "__main__":
    main()
