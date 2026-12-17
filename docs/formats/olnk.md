# `olnk` container (`root.olk` / `root2.olk`)

`root.olk` is the main data file of the game (1,162,592,256 bytes = 0x454BC000). It is a **nested, name-less
archive** of the `olnk` type. `root2.olk` is byte-identical (same size; second-layer duplicate on the DVD,
see `flistd.txt`). Every file is addressed by *(sub-archive, slot index)* — there are **no file names** in the
container; names exist only inside the (encrypted) game executable, which references files by index.

Status: structure **confirmed** on the whole file (parser: [`tools/olk.py`](../../tools/olk.py), all five
sub-archives are contiguous, 0x800-aligned and the last one ends exactly at EOF).

## 1. Directory layout

All integers are little-endian. Alignment unit is `ALIGN = 0x800` (one DVD sector).

```
struct OlnkDir {                 // at absolute offset `base`
    u32 count;                   // number of entries (slots), NOT counting entry "zero" below
    char magic[4];               // "olnk"
    u32 align;                   // always 0x800
    u32 reserved;                // 0
    Entry whole;                 // 'data window' descriptor (see below)
    Entry entries[count];        // slot table; empty slots are all-zero or have size==0
    // padding with zeros up to data_off
}
struct Entry {                   // 16 bytes
    u32 offset;                  // relative to (base + whole.offset); multiple of 0x800
    u32 size;                    // exact payload size in bytes (NOT padded)
    u32 stamp;                   // Unix timestamp (build time of the source file), e.g. 0x4434da4a = 2006-04-06
    u32 reserved;                // 0
}
```

* `whole.offset` (called `data_off` in the tool) = `round_up(0x20 + 16*count, 0x800)` — the directory occupies
  an integral number of sectors, payload starts right after it. (Confirmed for all 6 directories.)
* `whole.size` is the size of the data region for the root and for archives 1 and 3; it is `0` in archives 2, 4
  and 5 (unused field — do not rely on it).
* File *i* is located at `base + data_off + entries[i].offset`, length `entries[i].size`.
* Files are stored back-to-back in slot order; `next.offset == round_up(prev.offset + prev.size, 0x800)`
  (no gaps in any of the archives, hence the end of a sub-archive is `base + data_off + round_up(last_end)`).
* Empty slots (`size == 0`) are common: they reserve indices that the game code refers to (e.g. removed or
  console-only content). A slot index is a stable identifier — **never renumber when exporting**.

## 2. Hierarchy of `root.olk`

| # | Absolute base | `count` | `data_off` | Non-empty files | Payload | Newest stamp (UTC) | First impression |
|---|---------------|--------:|-----------:|----------------:|--------:|--------------------|------------------|
| root | 0x0 | 6 | 0x800 | — | — | 2006-04-06 09:07 | directory of the five archives below (entry 0 = stub `olnk` with `count=1`, size 0x800) |
| 1 (`cpudata`) | 0x1000 | 392 | 0x2000 | 264 | 6.1 MB | 2006-03-29 | per-fighter AI scripts + move-list texts (see `root-a1-data-tables.md`) |
| 2 (`cdata`) | 0x625800 | 554 | 0x2800 | 222 | 56.9 MB | 2006-04-06 | UI textures (GS packs), SPU2 sound banks `mmp`, text (see `root-a2.md`, `mmp.md`) |
| 3 (`event`) | 0x3C92800 | 192 | 0x1000 | 90 | 61.4 MB | 2006-02-08 | event scenes: endings, intros (see `a3-scene-package.md`) |
| 4 (`stage`) | 0x7737000 | 838 | 0x3800 | 181 | 237.5 MB | 2006-02-28 | 44 arenas (see `root-a4.md`) |
| 5 (`human`) | 0x159F2800 | 663 | 0x3000 | 617 | 799.2 MB | 2006-04-06 | fighters, weapons, move scripts, motion (see `root-a5.md`) |

The names in parentheses are the development folder names used by the game code (`04-content-tables.md` section 1): the retail build packed
`cpudata.olk`, `cdata.olk`, `event.olk`, `stage.olk`, `human.olk` into one `root.olk`.

Total: 2,639 slots, of which 1,374 are non-empty (+ the stub).

Extract with `python3 -I tools/olk.py extract root.olk <outdir>` → `<outdir>/a<N>/<slot>.bin`.
List one directory: `python3 -I tools/olk.py list root.olk 0x1000`.

## 3. Notes for the remake

* The container is trivial; the work is in the payload formats. Do **not** ship `root.olk`; the remake's asset
  pipeline should convert each slot to engine-native assets once, keeping a manifest `(archive, slot) -> asset`.
* The timestamp of each file is useful to group files by the build step that produced them
  (e.g. archive 5: 0x4434d8a4..0x4434d8e7 — assets built in the final days).
* Archive 3 (stamp 2006-02), 4 (2006-02-28) are older than archives 2/5 (2006-04); consistent with late
  content (guest characters/extra stages) being rebuilt last.
