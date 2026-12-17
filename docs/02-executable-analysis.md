# 02 - Executable analysis (EE code) and the "get decrypted code" procedure

Evidence tags: **[C]** confirmed, **[L]** likely, **[H]** hypothesis. Companion docs: `00-platform-and-media.md`,
`01-boot-chain-and-security.md`. Tools: `tools/nlz.py`, `tools/proverb_unpack.py`, `tools/romdir.py`, `tools/entropy_map.py`,
`tools/ee_ram_compare.py`. Scratch results referenced here were produced in the session scratch directory and can be regenerated
with the commands shown.

## 0. Bottom line

| Code | Where | State | Analysable now? |
|---|---|---|---|
| `proverb.elf` (PCSX2x6 stage-1 stub, 2025) | `pcsx2x6/NM00031/` | **LZMA-compressed**, not encrypted | **Yes** (section 2) |
| `SC3LOAD` (stage-2 loader) | dongle | plain ELF | **Yes** (doc 01 section 4) |
| `SC3GAME` (**game build A10**) | dongle | **NLZ-compressed, not encrypted** | **Yes - full 4 MB EE image, section 3** |
| `boot.bin` | dongle | partly encrypted (MagicGate/KELF) | only fragments (doc 01 section 3) |
| `SC3AC10.BIN` (**game build B03**) | DVD | 16-bit stream obfuscation + NLZ | **Yes - `tools/sc3ac_crypt.py image` (doc 01 section 6.2)**; a RAM dump (section 6) is only a cross-check |
| IOP modules (`IRXPK246.301`, `IOPRP301.246`, `ACLOAD`, BIOS) | dongle/BIOS | plain/NLZ | Yes (`tools/nlz.py`, `tools/romdir.py`) |

**Update 2026-10-16:** no RAM dump is needed for B03 either - its cipher was recovered from `SC3LOAD` (doc 01 section 6.2) and `SC3AC10.BIN` decrypts offline. Both images (A10 and B03) are complete, string-rich EE images that load into Ghidra (section 6.7).

---------------------------------------------------------------------------------------------------


> **Correction (from `03-engine-and-game-flow.md`):** the real `main` of build A10 is **`0x1922e0`** (`while (sc3_frame()) sc3_sound_frame();`);
> `0x100250` is just a syscall stub. Use the symbols in `data/ee_symbols_engine.csv` and `data/ee_symbols_combat.csv` when setting up Ghidra
> (the helper `tools/ee_ghidra.sh` + `tools/ghidra/*.java` automate headless import/analysis of the decoded image).

## 1. Files analysed and how to reproduce

```
python3 -I tools/ps2mc.py extract soulclb3/sc31001-na-a.ic002 OUT/dongle        # 14 files
python3 -I tools/nlz.py sc3game  OUT/dongle/SC3GAME  OUT/sc3game_A10.bin          # -> 4,083,832 bytes, load address 0x00100000
python3 -I tools/nlz.py irxpk    OUT/dongle/IRXPK246.301 OUT/irx                  # 25 IOP modules
python3 -I tools/nlz.py cpudata  OUT/dongle/CPUDATA.BIN  OUT/cpudata              # 30 chunks
python3 -I tools/proverb_unpack.py pcsx2x6/NM00031/proverb.elf OUT/proverb_payload.bin
python3 -I tools/entropy_map.py FILE 4096
```

Checksums of the decoded outputs (for cross-checking): `sc3game_A10.bin` SHA-1 `0923ac5e77b4512cc8eaf6a911ec83b6ab1422c8`; `proverb_payload.bin` SHA-1 `d5c8f03e60a826ebf323da169744202a6447bfb0`.

---------------------------------------------------------------------------------------------------

## 2. `proverb.elf` (24,788 bytes) - header and contents

**[C]** (parsed with Python `struct`; no `readelf` on this machine):

```
ELF32 little-endian, e_type 2 (EXEC), e_machine 8 (MIPS), entry 0x01d0001c, e_flags 0
phoff 0x34, 1 program header, no section headers (shoff 0, shnum 0)
PH0: PT_LOAD  offset 0x60  vaddr = paddr 0x01cfcaa0  filesz 0x6074  memsz 0x6260  flags 7 (RWX)  align 0x10
  -> occupies EE RAM 0x01cfcaa0-0x01d02d00 (top ~3 MB of the 32 MB RAM); the entry 0x01d0001c is file offset 0x35dc = just after the compressed blob
```

Segment layout (file offsets) and entropy (`entropy_map.py`, 1 KiB blocks):

| File offset | Content | Entropy |
|---|---|---|
| `0x0000-0x005f` | ELF header + program header (+ padding) | - |
| `0x0060-0x0077` | 6 x u32 header: `0x001000d8, 0x1, 0x0000bb80, 0x0000330f, 0x00100000, 0x00003548` | - |
| `0x0078-0x35bf` | **LZMA stream**: props `5D`, dict `0x0000c000`, then `00 70 3f d3 20 87 f0 ...`; ends with an end-marker | 7.77-7.84 (looks "encrypted" but is compressed data) |
| `0x35c0-0x6073` | unpacking stub (MIPS code, entropy ~5.2-5.4) | 5.2-5.4 |

The user observation "strings look scrambled/encrypted" is explained: the first 13 KB are an LZMA stream. Hypothesised meaning of the six header words **[H]**: `0x1000d8` entry of the unpacked
code (`0x100000` + `0xd8`), `0xbb80` buffer size (48,000), `0x100000` destination address of the unpacked payload, `0x3548` compressed length (`0x78 + 0x3548 = 0x35c0` = exact stream end - verified).

Decompression (`tools/proverb_unpack.py`; Python `lzma.FORMAT_ALONE` with a synthetic header, unknown-size + end marker): **13,640 -> 47,665 bytes**. Contents of the 47,665-byte payload **[C]**:

| Payload offset | Content |
|---|---|
| `0x0000-0x44ff` | EE code (starts with `addiu sp,sp,-0x20 ; lui v0,0x11 ...`) - the boot stub logic |
| `0x4500-0x4570` | strings: `mc0:SC3LOAD`, `DANGLE`, `rom0:SIO2MAN`, `rom0:MCMAN`, `rom0:SYSCLIB`, `img0:`, `img1:`, `rom0:UDNL` |
| `0x4578-0x4630` | IOP image #0 ROMDIR header (`RESET ROMDIR EXTINFO IOPBTCONF`) + strings `modload`, `LoadModuleByEE`, `loadcore`, `host:`, `KernelTopThread`, `ioman` |
| `0x49a0-0x6807` | IOP IRX (`e_type 0xff80`, `.iopmod`, `.rel.text`, ...) belonging to image #0 |
| `0x6808` | banner **`$Proverb v1.0.3, comm:12cea94`** |
| `0x6830-0x7dae` | IOP image #1: ROMDIR with one file **`FILEIO`** (module `FILEIO_service`, imports sysmem/loadcore/intrman/sifman/thbase/sifcmd/stdio/ioman); EXTINFO comment `20251013,conffile,ioprp.img,@28ccb20e60cb//project`; string `Error:Cannot alloc r/w buffer` |
| `0x7db0-0xb9fc` | an **EE ELF** (GCC 3.2.3, entry `0x000900d8`, one PT_LOAD vaddr `0x90000` filesz `0x2684` memsz `0x45c8`, sections `.text .reginfo .ctors .dtors .rodata .data .jcr .sdata .sbss .bss .comment`); contains `host:` |

Interpretation **[L]**: `proverb` is a **clean-room replacement for the encrypted `boot.bin` stage** written for PCSX2x6 (2025 build marker). It unpacks itself, reboots the IOP with an
image carrying a `host:` capable `FILEIO` (the emulator's HLE host filesystem), loads SIO2MAN/MCMAN/SYSCLIB, and runs `mc0:SC3LOAD DANGLE` from the dongle image. It contains no game logic and no key material.
It is useful only to know exactly what contract the original `boot.bin` must fulfil. (Source of the name "Proverb": the `$Proverb v1.0.3` banner - the project behind it is not documented in the sources I could reach.)

---------------------------------------------------------------------------------------------------

## 3. The A10 game executable: `SC3GAME` decoded (`sc3game_A10.bin`, 4,083,832 bytes)

### 3.1 Container and load model **[C]**

* `SC3GAME` = `u32 0x00100000` + NLZ stream (format in doc 01 section 6). The loader (`SC3LOAD:0x01001690`) reads the file to `0x01100000`, runs the decoder with `dst = first dword`, flushes caches and does
  `jalr 0x00100000`. Decoding consumes the **entire** 2,088,743-byte file and ends on the terminating zero flag.
* Result = a **flat memory image of the whole program loaded at `0x00100000`** (no ELF headers, no symbols, no section table): `0x00100000-0x004e5078`; `.bss` starts 8 bytes later (`0x004e5080`) and is cleared by crt0 (below).
* NOTE: it is not an ELF, so Ghidra's STABS/`.mdebug` analyzer (EE extension feature) has nothing to work with. Function names must come from strings and library fingerprints (section 4).

### 3.2 crt0 (first 0x3b8 bytes) **[C]** (decoded from the words at `0x100000`)

```
0x100000  nop ; nop
0x100008  30 x  "70000c28 70001428 ..."   = PADDUW $rd,$zero,$zero (MMI) for rd = 1..31  (clears the upper 64 bits of every GPR)
0x100090  32 x  mtc1 $zero,$fN             (clears FPRs)  ;  mthi1/mtlo1 ;  ctc1
0x10011c  bss clear loop:  v0 = 0x004e5080  ...  v1 = 0x0055c390            -> .bss = 0x004e5080-0x0055c390 (487,184 bytes)
0x1001c8  syscall 0x3c  SetupThread(gp = 0x004ecef0, stack = 0x01fdff00, size = 0x00020000, args = 0x004e5180?, root = 0x00100250)
0x1001e4  syscall 0x3d  SetupHeap(heap_start = 0x0055c390, size = -1)
0x1001e8  jal 0x00322ea8   (libkernl_preinit; main = 0x1922e0, `03-engine-and-game-flow.md` 1.1)
```

Practical consequences for Ghidra: **`gp = 0x004ecef0`** (set the register over the whole program before analysis, otherwise `$gp`-relative accesses are not resolved), `.bss` = `0x004e5080-0x0055c390`
(create an uninitialised block), heap starts at `0x0055c390`, main stack top `0x01fdff00` (128 KiB), thread root `0x00100250` (a syscall stub, `syscall 0x23`).

### 3.3 Memory map of the image (code vs data) **[C]/[L]**

Function-prologue scan (`addiu sp,sp,-N`, 7,102 hits; `jr ra`: 11,693 hits) and zero-run scan:

| Range | Content |
|---|---|
| `0x00100000-0x001003b7` | crt0 |
| `0x001003b8-0x0038ca18` | **code** (.text, ~2.67 MB; last compiled function ends at `0x38ca18`) - 4 KiB-block prologue density is uniform 100-290 per 64 KiB, peaks at `0x330000-0x350000` (≈570/430/340: likely the large game-logic/battle files) |
| `0x0038ca18-0x0041bf00` | data/tables: float/int constant tables, VU microcode/DMA lists (`0x70000...` scratchpad pointers appear in `0x100008` table), large zero runs (`0x3941ac` +0x4858, `0x3dd71c` +0x3de94 ...), camera names `AttentionCamera`/`FreeCamera` (`0x399f08`) |
| `0x0041bfcc-0x00422xxx` | English UI strings: mode names, results screens, character/stage/weapon names (section 4) |
| `0x00445c90...` | `StareCamera`, `RetMenu` (misc names) |
| `0x0045f300-0x0045f650` | `SC3`, `SC3LOAD`, `SC3MASTR.BIN`, `SC3AC12.BIN` (the game re-reads the master/disc id) |
| `0x004bdba0-0x004bf3xx` | `No Controller`, `kanji/gt2_kanjifont.vgs`, effect names |
| `0x004bf4c8-0x004bfa48` | **file and archive names, IRX names, developer folder names** (section 4.1) |
| `0x004bfb30-0x004bfe30` | module manager (`dwmoduleman.cpp`, `nlz` pack loader - same code as `SC3LOAD`) |
| `0x004bfe52-0x004c0300...` | effect/stage object names (`Lghtning`, `Spark`, `Sakura`, `Kuroko`, ...) |
| `0x004cfad8` | `arcade level`, `arcade waza`, `ex_arcade level`, `ex_arcade waza` |
| `0x004d4b68-0x004d5280` | coin/credit/bookkeeping text |
| `0x004da030-0x004dcb..` | arena/trophy names, test mode (`SYSTEM246 TESTMODE`, menu, JVS, video, sound, input tests) |
| `0x004dc550-0x004dc9ff` | linked **Sony libkernl/libc** (`SceStdio*Sema`, `# TLB ...`, `SceKerneltopThread`) |
| `0x004dcbb8-0x004dd500` | `n246Jvio` JVS I/O layer, I/O board names |
| `0x004dd528-0x004e0120` | **CRI middleware**: `ADXT/PS2EE Ver.9.44 Build:Feb 28 2005`, `ADXPS2 Ver.2.60`, `CVFS/PS2EE Ver.2.39`, `SRD/PS2EE Ver.2.22`, `DTX Ver.1.10`, `DVCI/PS2EE Ver.2.71`, `HTCI`, `LSC`, AFS (`adxf_*`) error strings |
| `0x004e0120-0x004e5078` | more libs (`host:`, `libpad`, ...) and tail data |
| `0x004e5080-0x0055c390` | `.bss` (not in the file) |

### 3.4 Strings that anchor the reverse-engineering **[C]** (EE addresses in the decoded image)

Complete string dump procedure: `strings -n 6 sc3game_A10.bin` and add `0x00100000 +` file offset. 4,377 alphabetic strings exist above `0x290000`.

* **Game modes/UI (`0x41bfcc-0x4222xx`)**: `STANDARD MODE`, `TRAINING MODE`, `LEGEND MODE`, `RANDOM`, `COSTUME %d`, `Lv.%d`, `TOTAL SOUL POINT`, `LEVEL UP`, `STATUS POINT`, `COMBO DAMAGE`, `COUNTER`,
  `WALL HIT`, `GUARD BREAK`, `BREAK`, `GUARD IMPACT`, `JUST IMPACT`, `CPU EASY`, `CPU NORMAL`, `CPU HARD`, `CPU STAND`, `CPU RANDOM GUARD` (training-mode AI settings, `0x41c576-0x41c59d`),
  `PRESS P2 START`, `PASSWORD`, `REPLAY`, `DESTINED BATTLE`, `NEW RECORD!!`, `SUDDEN DEATH`, `GAME OVER`, `FACE YOUR FATE`, `SAIL OVER THE STORM`, `CHRACTER SELECT` (sic), `Ring Out Prevention`, `Perfect Bonus`,
  `Max Combo Damage`, `Stun Recovery Bonus`, `A COMEBACK VICTORY!`, `VERSUS`, `TIME UP`, `NAME ENTRY`, `SELECT WEAPON`, `Visit http://sc3ac.com to take part in Mobile Conquest and nationwide rankings!` (`0x4201b9`; the online
  ranking/"Mobile Conquest" feature was a web service), characters/stages/weapons seen: `Astaroth`, `Seong Mi-na`, `Yun-seong`, `Soryuju`, `Water Mill Valley`, `Lakeside Coliseum (No Cage)`, `Grand Labyrinth (Darkness)`,
  `Soul Edge & Pistol sword`, `Chinese sword`, `Death scythe`, `Sparta, Ottoman Empire`.
* **Developer/data-folder names (`0x4bf818-0x4bfa48`)** - the source tree of the data set, handy for guessing archive contents: `/master`, `/motion_designer`, `/human_model`, `/stage_model`, per-developer folders
  (names omitted), `/header_labo`, `/effect_header`, `/weekly_usmaster /weekly_jpmaster /weekly_jpdebug
  /weekly_eumaster /weekly_eudebug /weekly_krmaster /weekly_krdebug`, `/localize`, `/chr_header`, `/stage_test`, `/customize`, `/event`, `/human_test`, `/newformat`, `/loschro`, `/legend`, `/weekly`, `/milestone2`,
  and the paths `host0:~/sc3ac/product`, `host0:/sc3ac/product`, `cdrom0:/irx/`, `/data/ps2` (development-host fallbacks).
* **File system layer (`0x4bf500-0x4bf650`)** - read these first: `\FLISTD.TXT`, `%s/%s`, `%s%s/%s`, `mc0:`, `mc1:`, `/root` `root.olk`, `/motinfo` `motinfo.olk`, `/cpudata` `cpudata.olk`, `/cdata` `cdata.olk`, `/event` `event.olk`,
  `/stage` `stage.olk`, `/human` `human.olk`, `bgm.afs`, `movie.afs`, `voice.afs`, `se.afs`, `disk:`, `Root1st`, `RootReld`, `Insd1st`, `LoadFile`, `LL%c%c:%03d`, `X-Fade`.
* **IOP modules the game loads itself (`0x4bf650-0x4bf7e8`)**: `sio2man accore fpgajvld acjv acram acsram acmem acmeme (-p10) actimer acata accdvd accdvde (-p13) acuart mcman padman libsd sdrdrv mcserv daemonmain setrtc nuSound cri_adxi`,
  option string `thpri=39_spucore=2`, IOP images `ioprp250.img` (`250/`) and `ioprp300.img` (`300/`) (two IOP generations supported).
* **Test mode & I/O**: see doc 00 section 1.2. Serial/area/master id readers: `PS2AC01` (`0x4db098`), `PS2AC02` (`0x4db0f0`), `masterid:%s` (`0x4dab18`), `areacode : %d` (`0x4dab08`), `mother_ver : %X`.
* **Network ranking** strings `http://sc3ac.com` (`0x41d4b4`, `0x41e910`, `0x4d6a48`), `Mobile Conquest`.
* Interesting but unrelated: `kanji/gt2_kanjifont.vgs` (`0x4bdcf0`, a Polyphony-style font file reference), `Tim2*` messages (`0x4dc238-0x4dc338`: TIM2 texture library), a developer's signature string (`0x4da1e8`).

### 3.5 Libraries linked in (skip these when reversing) **[C]**

Sony SDK: libkernl (`rom0:UDNL`, `SceKernel*`), libc (`vfprintf`), libgraph (`sceGsDefDispEnv`, `sceGsSyncPath`, `sceGsExecLoadImage/StoreImage`), libcdvd (`sceCdInit`), libpad (`libpad: Module version mismatch`), libmc, SIF RPC;
CRI: **ADXT 9.44 / ADXPS2 2.60 / CVFS 2.39 / SRD 2.22 / DTX 1.10 / DVCI 2.71** (all built 2005-02-28) = the audio-streaming and AFS file system; Namco: `n246Jvio*` (JVS), `s246test*` (test mode), `dwmoduleman` (IRX loader),
`TIM2` loader, a CRI "LSC" component.

---------------------------------------------------------------------------------------------------

## 4. Loading the decoded A10 image into Ghidra (static route, works today)

Ghidra 12.1.4 with the `ghidra-emotionengine-reloaded` extension (installed at `~/Library/ghidra/ghidra_12.1.4_PUBLIC/Extensions/ghidra-emotionengine-reloaded`; language id **`r5900:LE:32:default`**, "Emotion Engine (Play Station 2) R5900 MIPS Core").
Ghidra 12.2 works the same (2026-11-21); the extension is installed per Ghidra version (`~/Library/ghidra/ghidra_<version>_PUBLIC/Extensions`),
and `tools/ee_ghidra.sh` defaults to Homebrew's unversioned `/opt/homebrew/opt/ghidra/libexec` (override with `GHIDRA=`).

1. Produce `sc3game_A10.bin` (section 1).
2. `File -> Import File...` -> choose `sc3game_A10.bin` -> **Format: Raw Binary**, **Language: `r5900:LE:32:default` (compiler `default`)**. In *Options*: *Block Name* `main`, *Base Address* **`0x00100000`**.
3. Before analysing: *Window -> Register Manager* (or *Set Register Values*): `gp = 0x004ecef0` for the whole range `0x100000-0x4e5078`. Create the bss block via *Memory Map -> Add Block*:
   name `.bss`, start `0x4e5080`, length `0x77310` (to `0x55c390`), R/W, uninitialised. Make `0x100000-0x38ca18` R+X, the rest R+W (data).
4. Create entry functions: `0x100000` (`_start`, crt0), `0x100250` (only a syscall stub - see correction below), `0x322ea8` (called from crt0). `Disassemble` at `0x100000`, then run auto-analysis with
   **MIPS-R5900 Constant Reference Analyzer** enabled (it resolves `lui/addiu` string and global references, which is the main source of names here). If the decompiler complains, disable *Decompiler Parameter ID* (extension README tip).
5. Let analysis create strings; then use *Window -> Defined Strings* and jump from the string table (section 3.4) to its xrefs.

Because the code region contains the whole program, Ghidra's *Function Start Search* will find ~7,100 functions (prologue-based).

---------------------------------------------------------------------------------------------------

## 5. Other decodable data on the dongle

### 5.1 `CPUDATA.BIN` - per-character CPU (AI) data **[C]**

`tools/nlz.py cpudata` splits and unpacks it: header `u32 30`, `u32 offsets[31]` (all multiples of `0x80`, last = file size `0xda500`), then 30 NLZ streams; every stream decodes to a **7-section container**
`u32 7, u32 offsets[8]` where the last offset equals the unpacked size (verified for all 30; table `docs/data/cpudata_chunks.csv`). Unpacked sizes 51,936-165,616 B. Observations:

* Section sizes: sections 2, 4, 5, 6 are **constant across characters** (2,320 / 55,552 / 34,880 / 496 bytes in chunks 0-2), sections 0, 1, 3 vary per character (e.g. chunk 0: 16,688 / 8,800 / 368 B).
* Section 0 begins with small-integer records; section 1 (`0x4160` in chunk 0) contains **named AI command scripts**: `cmd_24_G`, `cmd_24_ABK1..3`, `cmd_24_SHAGAMI_CHECK`, `cmd_24_RUN1..9_CHECK`, `cmd_24_A`,
  `cmd_24_A_A`, `cmd_24_1A`, `cmd_24_1A_B`, `cmd_24_2A`, `cmd_24_3A`, `cmd_24_3A_B`, ... (`SHAGAMI` = crouch). The prefix `cmd_24_` is the character id in hex: chunk 0 is char 0x24 = 36 (table below) **[C]**.
* **Every chunk is byte-identical to the command file of `root.olk` a1** (slot `char_id x 8`, `formats/root-a1-data-tables.md` §3), all 30 compared **[C]**.
  The chunk -> char id table is the 30 bytes at B03 `0x4c2680`, read by `FUN_001b1a30` [B03] (char ids, names from `remake/engine/roster.gd`):

  | chunk | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12 | 13 | 14 |
  |---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
  | char id | 36 | 35 | 34 | 9 | 30 | 48 | 1 | 3 | 11 | 23 | 18 | 5 | 21 | 7 | 17 |
  | fighter | Zasalamel | Tira | Setsuka | Hwang | Li Long | Amy | Mitsurugi | Taki | Ivy | Cassandra | Astaroth | Voldo | Raphael | Siegfried | Nightmare |

  | chunk | 15 | 16 | 17 | 18 | 19 | 20 | 21 | 22 | 23 | 24 | 25 | 26 | 27 | 28 | 29 |
  |---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
  | char id | 12 | 22 | 13 | 4 | 2 | 26 | 6 | 20 | 37 | 8 | 15 | 14 | 19 | 38 | 39 |
  | fighter | Kilik | Talim | Xianghua | Maxi | Seong Mi-na | Yun-seong | Sophitia | Cervantes | Olcadan | Rock | Yoshimitsu | Lizardman | Inferno | Abyss | Night Terror |

  These are exactly the 30 fighter ids of the roster. The small chunk 23 is Olcadan's legacy-layout file (`root-a1-data-tables.md` §4).
  The a1 command files of chars 40-42 have no chunk and no roster row: the arcade does not load them **[L]**.
* **Which copy the game loads** **[C code, B03]**. The task COMLOAD `sc3_ai_comload` (0x234fd8, name string 0x4cfc20) reads the dongle file
  through the CPUDATA queue (`FUN_00272f58` / `FUN_00272db0`, the loader task `sc3_cpudata_loader_task` 0x2727d8, chunk from
  `FUN_001b1a30`) when `DAT_0041a1b0` is 0, else `sc3_load_olk_slot(DAT_003dce88, 2, id << 3, ...)`, the a1 copy. The boot task's state 8
  (switch at B03 0x19b2ec) waits for its word `+0x74` to become non-zero and sets `DAT_0041a1b0` when it is negative (a failed dongle
  read [L]); the COMLOAD task 0x234df0 itself falls back to a1 when its dongle read returns a status below 0. The data the AI runs on is therefore the same with and without the
  dongle; the remake reads a1 (`07` section 1.6). This supersedes the earlier reading "the dongle file is the secret-protected AI half [H]".
* Another agent parsed the AI data in more depth (`docs/data/a1_ai_level_tables.json`, `docs/data/a1_commands.csv`); see their format docs.

### 5.2 IOP modules **[C]**
`tools/nlz.py irxpk` extracts 25 IRX (list with `.iopmod` names/versions in `docs/data/irxpk246_301_modules.csv`). They are the original Namco/Sony binaries and can be loaded in Ghidra as `MIPS:LE:32` (IOP is R3000A, not R5900) -
the interesting ones for the remake's input/coin side are `acjv.irx`/`fpgajvld.irx` (JVS), `accore.irx`, `acsram.irx`.

---------------------------------------------------------------------------------------------------

## 6. Getting the *decrypted* B03 code and runtime state from PCSX2x6

Needed for: (a) the DVD build `SC3AC10.BIN` (B03), (b) runtime data structures (character/camera/move state) for analysis, (c) confirming which build the emulator executes.

### 6.1 Preparation (one time)

1. **Savestate compression**: the EE extension's README states Ghidra's zip reader cannot read zstd-compressed PCSX2 savestates. The user's `~/Library/Application Support/PCSX2x6/inis/PCSX2.ini` has
   `SavestateCompressionType = 2` (and `SavestateCompressionRatio = 1`) under `[EmuCore]` **[C]**; value 2 is, in upstream PCSX2, Zstandard **[L]**. Change it to **Deflate64** (PCSX2x6: *Settings -> Advanced -> Savestate*, enable
   *Tools -> Show Advanced Settings* first; or edit the INI while the emulator is closed - value 1 is Deflate64 in upstream [L], verify in the UI). Alternative: leave it, and extract with a 7-Zip build that knows zstd - not tested.
2. Back up the dongle image (`pcsx2x6/NM00031.ps2` is rewritten by the emulator, doc 00 section 1.3).
3. Run the game via `NM00031.acgame`, wait until it is **past boot** (attract mode / test menu), so that SC3LOAD has decoded/decrypted the program into RAM. If the screen never leaves the PS2 browser/black screen, see the "BootBrowser" observation
   in doc 01 section 8 - there may be nothing to dump yet (the log of the user's sessions suggests this).
4. Save a state: default hot-key in this INI is **F1** (`SaveStateToSlot = Keyboard/F1`) -> `.../PCSX2x6/sstates/<serial>.<crc>.01.p2s` (the folder is currently empty).

### 6.2 Dumping EE RAM from the savestate

A PCSX2 savestate (`.p2s`) is a **ZIP archive** with raw memory members; the importer script that ships with the extension names them (`PCSX2SaveStateImporter.java`, constants `MAIN_MEMORY = "eeMemory.bin"`, plus
`Scratchpad.bin`, `vu0Memory.bin`, `vu0MicroMem.bin`, `vu1Memory.bin`, `vu1MicroMem.bin`) **[C]**.

```
7z x  NM00031.<crc>.01.p2s  eeMemory.bin Scratchpad.bin vu0MicroMem.bin vu1MicroMem.bin vu1Memory.bin   # 7-Zip reads Deflate64
ls -l eeMemory.bin     # expect 33,554,432 bytes (32 MiB) = physical 0x00000000-0x01ffffff
```
(`7z l file.p2s` lists the members; an IOP RAM member (2 MiB) and `GS`/`SPU2` blobs are also present - names not verified.)
The PCSX2 Qt debugger can also show/edit memory live (Debug -> Open Debugger, *Memory* tab); I did not verify a built-in "dump to file" function there - the savestate route is the reliable one.
**PINE works and is the easiest route** (verified, section 6.6): `tools/pine_dump.py dump` reads the 3.9 MB program image in 9 batched requests (~1 s) with no GUI interaction.
Save-state members other than the first are compressed (the Python `zipfile` module cannot open `eeMemory.bin`; `unzip` also failed here) - use `7z` or PINE instead.

### 6.3 Which build is running?

```
python3 -I tools/ee_ram_compare.py eeMemory.bin sc3game_A10.bin            # compares 0x00100000-0x0038ca18
```
* identical -> the emulator is running the dongle fallback (A10); you already have this code statically.
* many differing blocks -> B03 is running; `eeMemory.bin[0x100000:0x4e5xxx]` **is the only readable copy of the DVD build** - use it as the Ghidra program. Expect the same layout (crt0, `gp`, bss),
  so reuse the settings of section 4 (verify `gp` by decoding crt0 again; the addresses may shift).

### 6.4 RAM ranges to carve and what they hold

| EE address | Size | Content |
|---|---|---|
| `0x00100000-0x004e5078` (A10; B03 may be slightly larger) | ~3.9 MB | **program image** (code + initialised data) |
| `0x004e5080-0x0055c390` | 487 KB | `.bss` (live game state/globals); heap begins at `0x0055c390` |
| `0x0055c390-0x00ffffff` (approx.) | ~10 MB | heap (dynamic allocation: models, motion data, working buffers) - use Ghidra "listing" only for pointer tracing |
| `0x01000000-0x0102a598` | 170 KB | `SC3LOAD` (stage-2 loader) - still resident unless overwritten |
| `0x01100000-0x012fffff` | ~2 MB | staging buffer holding the compressed `SC3GAME`/`SC3AC10.BIN` as read from disk |
| `0x01cfcaa0-0x01d02d00` | 25 KB | `proverb.elf` segment (PCSX2x6 stub) |
| `0x01fbff00-0x01fdff00` | 128 KB | main thread stack |
| `0x70000000-0x70003fff` | 16 KB | EE scratchpad (`Scratchpad.bin`) |
| VU0/VU1 micro/data memory | 4+4 / 16+16 KB | animation/skinning/render microcode (`vu1MicroMem.bin` is the interesting one) |
| IOP RAM (2 MB), GS VRAM (4 MB) | | separate savestate members (not part of `eeMemory.bin`) |

Hint: the first u32 pairs at `0x00100008...` (`0x70000c28`, ...) are *instructions* (PADDUW), not pointers.

### 6.5 Import into Ghidra

Important detail from reading `PCSX2SaveStateImporter.java`: it **replaces only memory blocks of the existing program that are writable and not executable** (`block.isWrite() && !block.isExecute()`), plus scratchpad/VU blocks
by name (`scratchpad`, `vu0.data`, `vu0.code`, `vu1.data`, `vu1.code`) and dumps any RAM above the highest block into a `.other` block. So:

* **Option A (simple, recommended for B03/code)**: extract `eeMemory.bin` and import *it* as Raw Binary (`r5900:LE:32:default`, base `0x0`, whole 32 MiB; split later) or, better, `dd`/Python-slice the program range and import that at its address
  exactly as in section 4. Code-containing blocks are *not* refreshed by the script, so code must be loaded as a normal import.
* **Option B (data refresh on top of option A / the A10 program)**: after importing the A10 image (section 4) with the **data** range marked non-executable, run *Script Manager -> ghidra-emotionengine -> PCSX2SaveStateImporter* and select the
  `.p2s`: it overwrites the writable non-executable blocks with the runtime contents, which gives live `.bss`/tables for pointer chasing. It needs the `.p2s` openable by Ghidra (hence the Deflate64 requirement). Do not mark the code block writable-nonexecutable.

---------------------------------------------------------------------------------------------------

### 6.6 Live PINE run on the user's setup (2026-10-15) [C for the observations, L for the build verdict]

Procedure: `EnablePINE = true` in `PCSX2.ini` (backup kept), launch `PCSX2 pcsx2x6/NM00031.acgame`, wait ~40 s, then
`python3 -I tools/pine_dump.py info` (status Running, title `Soul Calibur III - Arcade Edition`, id `NM00031`) and
`python3 -I tools/pine_dump.py dump 100000 4e5080 ram.bin`; `PINE: New client` appears in `emulog.txt`.

Observations:
* The game **does reach its own executable**: after `proverb.elf` the log shows `ACJV::START`, then `UpdateVSyncRate: ... SDTV 480p` at ~21 s (the game switched GS mode), no `OSDSYS` reset; the program image is 4 MB of live code (14,960 function prologues vs 14,959 in A10).
* The RAM image **is not A10**: the code is identical to A10 only up to ~0x19b31c (apart from address constants) and shifted/different after it (498,033 of 668,294 code words differ); the `SOULCALIBUR` string sits at 0x4c0c3c instead of A10's 0x4c123c (data 0x600 lower).
  `tools/ee_ram_compare.py` reports `NOT the A10 SC3GAME image`.
* A build-id table at `0x48d120` holds `SC3100-1-NA-MPR0-A10` and `SC3100-1-NA-DVD0-B03` (the A10 image has neither string at that place), so the running build is the **DVD build B03** [L: the DVD file read was not traced].
* The game is idle-stable: between two dumps 55 bytes changed in 0x4c0000-0x4e5080 (attract/logo screen; the scene was not inspected).

Consequences: the decrypted B03 code is readable now (dump = `ram.bin` at base 0x100000; import as in section 7). A10 and B03 are **different compiles** (not a patched A10), so addresses in `ee_symbols_*.csv` do not carry over beyond ~0x19b31c; porting symbols needs a function-level alignment (match by instruction-shape hashes ignoring immediates).

### 6.7 B03 <-> A10 function alignment and the B03 Ghidra project (2026-10-15)

*The consolidated, remake-oriented list of differences is `10-b03-differences.md`; this section keeps the method and the first findings.*

Tools: `tools/fn_align.py` (alignment, symbol porting), `tools/ghidra/SC3Setup.java` (now parametric), `tools/ghidra/SC3Symbols.java` (apply names), `tools/ee_ghidra.sh import|apply|run`.
Outputs: `data/b03_function_map.csv` (A10 -> B03 function addresses), `data/ee_symbols_b03.csv` (all A10 symbols with their B03 address). Ghidra projects (not in git, regenerable): `work/ghidra/a10`, `work/ghidra/b03`
(program `sc3game_B03.bin` = the statically decrypted `SC3AC10.BIN` image, doc 01 section 6.2; named functions applied; a third project `work/ghidra/sc3load` holds the loader `SC3LOAD`).

**B03 memory layout** [C]: image base `0x100000`; `gp = 0x4ec8f0` (A10 `0x4ecef0`, from the `SetupThread` call in crt0); `.text` ends at `0x38c460` (A10 `0x38ca18`); `.bss` = `0x4e4a80`, size `0x77310`;
entry `libkernl_preinit` = `0x3228e8` (A10 `0x322ea8`); `root` thread stub `0x100250` unchanged. Import: `SC3_SETUP_ARGS='38c460 4e4a80 77310 4ec8f0 100000,100250,3228e8' tools/ee_ghidra.sh import <image> <dir>`.
Auto-analysis finds 9,049 functions (A10: 9,047).

**Method.** Each function is reduced to a *shape* (opcode and register fields; every immediate, branch offset and jump target masked) so that the shifted address constants do not matter. Functions with a unique identical
shape are anchors (longest order-consistent subsequence); the gaps between anchors are filled by sequence similarity (>= 0.80), then a weak pass (>= 0.35) pairs rewritten functions. Data addresses are voted from
`lui`+`addiu/lw/sw` pairs at identical positions of matched functions.

**Result** [C]: 9,048 of 9,051 A10 functions matched (6,549 unique-shape, 2,495 same-shape-but-not-unique, 4 weak; both lists were first completed with 4 entry points that auto-analysis misses). Check: the `jal` targets of matched functions agree with the map for 99.97 % of the edges (exact) / 97 % (similar); 208 of 209
symbols port (`sc3_main` `0x1922e0` -> `0x1922e0`, `sc3_cpudata_loader_task` `0x272da0` -> `0x2727d8`, ...). Function address deltas (B03 - A10): 0 up to ~`0x19b31c` (1,677 functions), then mostly -`0x5c0` (3,125), -`0x4e8` (1,674), -`0x5b8` (1,550), with small groups +`0x40` / -`0x28`; **-`0x600` for all data and bss** (every one of the 4,913 mapped data addresses). 1,302 functions differ only by such shifted constants; no other immediate differs in shape-identical functions except two spots (below).

**B03 is A10 with ~15 functions changed and the load-time balance patches removed** (the rest of the 9,000 functions are the same code):

| A10 function | B03 | Change |
|---|---|---|
| `0x1e28c0 sc3_patch_byte` + the tail of `0x1e28e8 sc3_fighter_load_state_machine` (2,740 B) | state machine 1,492 B, `sc3_patch_byte` gone | **balance patches removed** - confirms `06` section 7 (dead on the DVD data) [C] |
| `0x1d72b0 sc3_fighter_task_1st` | `0x1d7288`, +8 B | the **landing handler** (airborne state `+0x2385` flag 21 set, vertical velocity sum `+0x4484 + +0x4474 <= 0`, one of the ground pass's probes in the list at `0x429ac8` touching (B03 address: slots 5, 1, 0x15, 0x11 = contact entries 4, 3, 2, 1 of the block `+0x1f30`; the test is `0x1c9748`; not a move id list, see `06` 8.0.3): snap `+0x4424` to the ground height `+0x4374` when within 2 m, clear flags 0x12/0x15, call `0x1df360` (the root samples of clip players 0..3 restart)) is **skipped while `fighter+0x23a2 == 1`**, i.e. status flag 0x32 = the fighter is over a ring-out void triangle (`06` section 5) [C for the guard, L for the names "landing"/"airborne"]: no landing on the pit |
| `0x1de698` (the ground pass, `06` 8.0.3: `+0x4424` the height, `+0x4470/+0x4478` horizontal speeds with x0.7 decay) | `0x1de678`, +24 B | the last call `0x1c7680(fighter+0x1180, fighter+0xb94)` (the leg pass, `06` 8.0.6: the weapon slots into their parents' frames, the height lift, the lean, the leg IK, the pose blend) is skipped when `fighter+0x23a3 != 0` (**flag 0x33 = ringed out**) [C]: a rung-out fighter keeps the pose the evaluator built (`10` G2) [corrected 2026-12-07: "ground/stage collision response ... the fighter falls freely and is no longer pushed back onto the stage", a reading of the call's name] |
| `0x1b41e0 sc3_motion_step` | `0x1b4220`, -108 B | **two per-character, per-move special cases removed** (same code otherwise; the clip-rate blend at `+0x41a4` is identical, only laid out differently): in A10, *Yun-seong* (fighter id `0x1a`, `fighter+0x2320`) on the first frame (`record+0xc == 0`) of motion `0x116` called `0x1e3dc8(fighter, 0)` (clears the 32-float time-warp table `+0x2018`, `+0x2098 = 0`, copies `+0xb98 -> +0x20a0`), and *Nightmare* (`0x11`) at motion `0x171` called `sc3_set_value(fighter, 9, 0, 0xf)` (resets the reaction-state selector, value 9) [C] |
| `0x19b278 sc3_scene02_update_setup`, `0x19b9e8`, `0x19d990 sc3_hud_credit_prompts` (+36 B), `0x25dca8`, `0x261a30`, `0x26ff98`, `0x273148` | | UI / attract / credit / ranking screens: a stats list skips row 5 (`0x26ff98`), a mode-dependent branch on `+0x39bc` (`0x261a30`), `byte & 0xff` clamp (`0x19b9e8`), a new call signature (`0x273148`) |
| `0x269f48` | `0x269950` | additionally stores `8` into `param_1 + 0x23` |
| `0x272da0 sc3_cpudata_loader_task` | `0x2727d8`, +16 B | CPUDATA loader tweak |
| `0x2fb0a8` -> `0x2faaf0` | | round-result tally (counters `+0x18/+0x1c/+0x20`): B03 counts result codes 10/11 as draws (details in `10-b03-differences.md`) |
| `0x30aaa8` | `0x30a4e8` | call for id `0x7d6`: arguments `(3, 0x16)` -> `(4, 6)` |

Data: compared on the **statically decrypted** B03 image (doc 01 section 6.2): 333,690 of 352,634 `.data` words are identical, 15,171 are relocated pointers, and only the build-date string differs (`Mar 22 2006` -> `Apr  6 2006`, `0x4db3b8`). All combat constants compare equal. (Live-dump comparisons earlier showed run-time state in addition; the cold comparison supersedes them.)
GS packet buffers, timers `0x398a04`) and the compile-date string (`Mar 22 2006` -> `Apr  6 2006` at `0x4db3b8`; the DVD file stamp is 2006-04-06). All documented static combat constants compare equal. Caveat: runtime-initialised
data cannot be compared against a static A10 image; a cold-boot B03 dump would remove this blind spot.

Consequence for the remake: the A10 analysis (docs 03-09) applies to the DVD build. The gameplay-relevant code deltas are all removals or ring-out guards: no landing while over the void (`+0x23a2` = status flag 0x32, not a new field), no stage collision response after a ring-out (`+0x23a3` = flag 0x33), the two A10 special cases in `sc3_motion_step`, and the removal of the patches.

## 7. What to look for first (ordered)

1. **File I/O wrappers** - from strings `root.olk`, `bgm.afs`, `\FLISTD.TXT`, `Root1st/RootReld/Insd1st`, `LoadFile`, `LL%c%c:%03d` (`0x4bf4d8-0x4bf648`); xrefs lead to the archive loader that reads the **olnk** containers (documented
   by the data agents) and the ADX/AFS layer (`adxf_*`, `0x4dd528-0x4de000`). Then follow the CVFS/DVCI layer (`cvFsOpen/cvFsReqRd`, `0x4dea19+`) to the reads of `cdrom0:` through the ACcdvd IOP service (`accdvd`, `0x4da200-0x4da318`).
2. **Archive/file table of the game**: functions that consume `root`, `motinfo`, `cpudata`, `cdata`, `event`, `stage`, `human` (the `.olk` names) - their callers show which sub-archive holds characters, moves, stages and events.
3. **Frame/game loop**: `main` at `0x1922e0` (crt0 first calls `libkernl_preinit` `0x322ea8` at `0x1001e8`) -> look for the vsync wait (`sceGsSyncV`/`WaitSema`/VIF1 DMA) and the thread creation (`delete thread %d` string at `0x4da790` gives the thread-teardown code);
   `SetupThread` root at `0x100250`. The Namco "Jvio" frame layer (`n246Jvio boot`, `... mother start v_blank`, `... run main loop`, `0x4dcbc8-0x4dcc78`) polls inputs each v-blank - the single best place to find the per-frame input state.
4. **Game-state machine**: mode strings (`STANDARD MODE`, `TRAINING MODE`, `LEGEND MODE`, `VERSUS`, `DESTINED BATTLE`, `REPLAY`, `NAME ENTRY`, `CHRACTER SELECT`, `STAGE %d`, `GAME OVER`, `TIME UP`, `SUDDEN DEATH`) lead to the screen/mode dispatcher and the
   round/match flow.
5. **Move/motion data parsers**: start from the HUD/training strings (`COMBO DAMAGE`, `COUNTER`, `WALL HIT`, `GUARD BREAK`, `GUARD IMPACT`, `JUST IMPACT`, `Ring Out Prevention`) and from `motinfo.olk`/`cdata.olk` consumers - hit/guard/impact handling and the
   per-character move tables are reached from there. Cross-check structure sizes with the unpacked `CPUDATA` sections (section 5.1: AI command names like `cmd_24_3A_B` correspond to move inputs).
6. **AI**: the `CPU EASY/NORMAL/HARD/STAND/RANDOM GUARD` strings (`0x41c576`) and `arcade level`/`arcade waza`/`ex_arcade level/waza` (`0x4cfad8`) -> the AI level/technique selection; the consumer of the 30-chunk `CPUDATA.BIN` is the loader that reads `mc0:CPUDATA.BIN` (find the `mc0:` string at `0x4bf520`).
7. **Rendering/VU**: the camera objects (`AttentionCamera`, `FreeCamera`, `StareCamera`), `sceGs*` library code, VU1 microcode in `vu1MicroMem.bin` (dump) for the skinning/lighting pipeline.
8. **Skip**: Sony libs (`SceStdio*`, TLB, vfprintf), CRI ADX/CVFS/SRD (documented behaviour), the `n246Jvio` JVS layer and the `s246test` menu code when you only care about gameplay.

Naming hints in Ghidra: since there are no symbols, create labels from the `.c`/`.cpp` file-name strings (`jpfont.c` `0x4da438`, `fnt.c` `0x4db4d0`, `dwmoduleman.cpp`) and the error-string prefixes (`adxf_`, `cvFs`, `dvCi`, `htCi`, `srd_`, `LSC_`, `n246Jvio`, `s246test`).

---------------------------------------------------------------------------------------------------

## 8. Other executables, briefly

* **`SC3LOAD`** - plain ELF; entry `0x01000008`; see doc 01 section 4. Loads in Ghidra with the normal ELF importer (the STABS analyzer will find `.mdebug.eabi64` data).
* **`boot.bin`** - `0x140`-byte header + ELF with plaintext section table; first `0xa00` bytes encrypted; `.text` 2.7 KB with the NLZ "Expand" helpers, `.data` 42 KB partly obfuscated. Do not expect to disassemble it without the MagicGate key set (doc 01 section 3).
* **BIOS** - `romdir.py extract bios/r27v1602f.7d OUT` splits all modules (`KERNEL`, `EELOAD`, `OSDSYS`, `SECRMAN`, `TESTMODE` ...); EE-side parts load as `r5900`, IOP modules as `MIPS:LE:32:default`.

## 9. Open questions

1. ~~Which build PCSX2x6 executes~~ - B03 [L], and the game passes the loader (section 6.6). Still open: that the code was read from `SC3AC10.BIN` on the DVD (not traced), and which scene was on screen.
2. ~~Whether B03 differs from A10 in game logic~~ - section 6.7: ~15 functions differ, the balance patches are removed. `fighter+0x23a2/+0x23a3` are status flags 0x32/0x33 (ring-out void triangle / ringed out), `sc3_motion_step` differs by two removed special cases (table above). Open: a function-level diff of the UI functions (`0x19d990`, `0x25dca8`, `0x261a30`).
3. ~~Character index -> `CPUDATA` chunk mapping and the meaning of the 7 sections~~ answered: `formats/root-a1-data-tables.md` 1.1, 1.3 and 3.2 .. 3.8 (some field semantics [L] / [H]).
4. ~~Exact entry/`main` semantics~~ answered: `0x322ea8` is `libkernl_preinit`, `main` is `0x1922e0` (`03-engine-and-game-flow.md` 1.1).
5. The role of the 0x70000xxx table at `0x100008`: are they intentionally in the instruction stream (clearing GPRs) - **[C]** by decoding: PADDUW $rd,$0,$0, yes.

## 10. Sources

* Ghidra Emotion Engine: Reloaded README and `PCSX2SaveStateImporter.java` (local, `~/Library/ghidra/.../Extensions/ghidra-emotionengine-reloaded`).
* arcade-projects.com PCSX2 System 246 thread (boot.bin/KELF/TC4LOAD) - https://www.arcade-projects.com/threads/namco-system-246-emulation-on-pcsx2.16482/post-264138
* PS2 kernel syscall numbers (`0x3c SetupThread`, `0x3d SetupHeap`) - standard Sony EE kernel ABI used by every PS2 crt0.
