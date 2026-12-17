# 00 - Platform and media (Soul Calibur III Arcade Edition, Namco System 246)

Scope: hardware platform, the MAME ROM set, the CHD container and the DVD (ISO9660) layout.
Companion documents: `01-boot-chain-and-security.md` (boot sequence, dongle, encryption),
`02-executable-analysis.md` (EE code, Ghidra procedure). Tools used here live in `tools/`.

Evidence tags used throughout: **[C]** confirmed (reproduced from the files on disk or from a primary public
source), **[L]** likely (strong circumstantial evidence), **[H]** hypothesis (plausible, not verified).
Every command shown was run against the files in this repository; outputs are quoted verbatim unless marked "abridged".

---------------------------------------------------------------------------------------------------

## 1. Hardware platform

### 1.1 What the game runs on

Soul Calibur III Arcade Edition (Namco internal id `NM00031`, product code `SC3100-1-NA`, 2006) runs on the
Namco **System 246 / 256** family: an arcade board built around the Sony PlayStation 2 chipset.
MAME models it in `src/mame/namco/namcops2.cpp` (driver `soulclb3`, parent of `soulclb3a`/`soulclb3b`). The
driver's own legend marks the title as DVD based and as needing "S246+ mode" (System 5/6 class titles).
Sources: MAME `namcops2.cpp` (fetched via WebFetch, summarised by the fetch tool, so treat counts as [L]);
Wikipedia/Arcade Otaku/arcade-projects pages found by WebSearch (listed at the end).

| Item | Value | Tag | Evidence |
|---|---|---|---|
| Main CPU ("Emotion Engine", EE) | MIPS R5900, 64-bit core, 128-bit SIMD registers, 294.912 MHz (MAME configures `R5000LE` at 294 MHz "actually R5900") | [C] public | MAME `namcops2.cpp`; WebSearch result quoting 294.912 MHz; System 256 reportedly 299 MHz |
| I/O CPU (IOP) | MIPS R3000A, ~33.87 MHz (PS2 IOP), runs the `.irx` driver modules | [C] public | Wikipedia (via WebSearch); IRX modules observed in this project (section 1.4) |
| Vector units | VU0 (macro/micro mode, 4 KB code/4 KB data) and VU1 (16 KB/16 KB) | [C] public | MAME comments; Ghidra EE extension models them (`vu0.code`, `vu1.data`, ...) |
| Graphics Synthesizer (GS) | ~147-150 MHz, 4 MB embedded VRAM | [C] public | Wikipedia (via WebSearch) |
| Sound | SPU2, 2 MB sound RAM, 48 kHz | [C] public | MAME `namcops2.cpp` header comment |
| Main RAM | 32 MB RDRAM. MAME maps `0x00000000-0x01ffffff` and notes "32 MB in consumer PS2s, do these have more?" (RAM32/RAM64 add-on boards are mentioned for other boards) | [C] 32 MB mapped, [H] on any larger option | MAME; **this game's own memory map fits 32 MB**: loader at `0x01000000`, game image `0x00100000-0x004e5078`, stack top `0x01fdff00` (see doc 02) |
| BIOS | 2 MB ROM `r27v1602f.7d`, MAME maps it at `0x1fc00000-0x1fdfffff` | [C] | sha1 `f0a74bbc...3528` matches MAME; `romdir.py list` (section 3.1) |
| Security | Boot ROM/program storage lives in a **MagicGate memory-card-shaped dongle** in memory-card slot 1 ("security cart"); a second slot takes an ordinary memory card | [C] public | MAME header comment; arcade-projects.com thread ("dongle is a MagicGate memory card in slot 1; BIOS loads `mc0:boot.bin`") |
| Auxiliary MCUs | System-board MCU (Toshiba TLCS-900 class) handles inputs, JVS and IDE media access; Namco "C448" custom chip | [L] forum/MAME | MAME comment lists "TMP95C061 + C448"; arcade-projects post by "Hydreigon" |
| Media | DVD-ROM (this title); other 246 titles use CD-ROM or HDD. Media is reached through the arcade ATA path (`acata.irx`, `accdvd.irx`), not a stock PS2 DVD drive | [C]/[L] | MAME header; `IRXPK246.301` module list (section 1.4) |

System 246 vs 256: the 256 is a revised/compact board (higher clock, combined EE+GS chip, HD output per forum
reports) that can run 246 software in a "246 mode"; MAME maps both to the same machine config
(`system256()` calls `system246()`). SC3AE is a **System 246 era title** (works in "S246+" mode on newer boards).
Reported release dates for the platform conflict between sources (2000 vs 2001); irrelevant here.

### 1.2 I/O, test mode, coin / credits (observed from the game's own strings)

The remake needs the arcade behaviours the cabinet exposes. The decompressed game image
(`SC3GAME`, see doc 02) contains the Namco "S246TEST" service/test-mode code and the I/O driver, so these facts are
**observed [C]** (strings in `sc3game_dec.bin`, addresses are EE RAM addresses, base `0x00100000`):

* Test mode title string `SYSTEM246 TESTMODE` (`0x4dafc0`); menu entries (`0x4daf20-0x4dafb0`):
  `EXIT & SAVE`, `DATA CLEAR`, `CLOCK SETTING`, `BOOKKEEPING`, `COIN OPTIONS`, `GAME OPTIONS`, `JVS STATUS`,
  `SOUND TEST`, `INPUT TEST`, `DISPLAY TEST`. The BIOS ROM also contains its own `TESTMODE` module (0x16a38 bytes).
* Input test labels (`0x4dbe70-0x4dbee8`): `Start`, `Service`, `Up/Down/Left/Right`, `Button1..Button4`, `DIPsw`,
  `COIN1:%03d COIN2:%03d` (`0x4dbfc8`).
* Coin/credit UI strings: `INSERT COIN(S)`, `CREDIT(S) %d`, `CREDIT(S) %d/%d`, `INSERT %d COINS`,
  `INSERT %d MORE COINS`, `%d Credit to CONTINUE`; option names `Coin chute1 mechanical value`,
  `Coin chute2 mechanical value`, `Credit mode`, `Coin counter` with values `1 counter`, `2 counters`, `each one`,
  `common` (`0x4d4b68-0x4d5280`, `0x4d55a0`, `0x4da678-0x4da6f0`). Bookkeeping: `COIN1 TOTAL`, `COIN2 TOTAL`,
  `CREDIT SPEND COUNT`.
* Video: test items `JAMMA VIDEO STANDARD`, `VESA Mode`, `Interlace` / `Non interlace`, `Interlace check`,
  `Convergence`, `Color bar`, `Contrast/Bright/SubCont R,G,B` (`0x4daa48`, `0x4db998-0x4dba80`, `0x4dbdf0-0x4dbe28`).
  `JAMMA3V`, `JAMMA0.7V` (`0x4db2d0`) = sync/video level options.
* I/O boards recognised by the JVS layer (`n246Jvio`, strings at `0x4dcd70-0x4dce50`): `NA-JV`, `MINI-JV`,
  `I/O CYBER LEAD`, `ASCA-1`, `ASCA-3`, `ASCA-5`, `TSS-I/O`, `MIU-I/O`, `TMIU-I/O`, `RAYS PCB`, `Jamma I/O`,
  `EM I/O1-01`, `EM I/O1-02`, `FCA-1`, `P-DRIVE PCB`, `DE-JV PCB`, maker strings `namco ltd.`, `SEGA ENTERPRISES,LTD.`,
  `N'paca(PSC) PCB`. Error strings: `n246Jvio Err: Not Connect I/O Board`, `I/O Board %d: Link OK`,
  `%dPlayer-%dSw: %dCoin: %dAnalog`. Firmware check: `jvfirm.bin version= %04X`.
* Start-up legal notice (`0x4dc1b0-0x4dc0e0`): "This game is for use exclusively in JAPAN ..." (generic Namco text) and
  `FIRST POWER ON` (`0x4dc0b8`).
* PCSX2x6 maps the cabinet to a "JVS device mode 2" with the layout name `SoulCal` (`ACJV: layout for NM00031: SoulCal`,
  from `emulog.txt`); the control scheme is therefore JVS (standard Namco JAMMA(B)/JVS I/O) [C].
* The cabinet keeps ranking/bookkeeping data in 32 KB battery SRAM (`ACSRAM`, `sram.bin` in the emulator is exactly
  32,768 bytes; all zero in the supplied copy; the game initialises it on its first boot: after one session under PCSX2x6 v0.2.22
  (2026-10-17, saved at exit, "ACSRAM saved to sram.bin") 30,628 bytes are non-zero, header `SC3\0` at +4 [C]; game strings
  `sram check pssed`, `ALL SAVE DATA was INITIALIZED!!`, `FILE INSUFFICIENT ERROR1/2` live at `0x4da960-0x4da9e8`).
  The game also references the second memory-card slot (`mc1:` at `0x4bf528`, `0x4bfc28`) [C]; one forum report says SC3AE has no
  card save system [L].

### 1.3 Emulation environment already present in the repository

| Item | Value | Evidence |
|---|---|---|
| Emulator | `/Applications/PCSX2-v0.2.22.app` = PCSX2x6 v0.2.22 (fork of PCSX2 for Namco 2x6), savestate version `0x9a590000` | `emulog.txt` lines 2-3 |
| BIOS identified by emulator | `COH-H System 246 Rack C 20021119-163841` (same timestamp as the ROMDIR comment of `r27v1602f.7d`) | `emulog.txt` line 29; section 3.1 |
| `NM00031.acgame` | INI: `[game] name=Soul Calibur III - Arcade Edition, gameid=NM00031, platform=246`; `[data] subdir=NM00031, elf=proverb.elf, dongle=NM00031.ps2, mediasrc=NM00031.iso, media=DVD` | file contents |
| Per-boot log | `ACGAME: jvsmode=(derived from gameid) -> JVS device mode 2`, `ACENV: ata_img: .../NM00031.iso`, `HLE Host: Set 'host:' root path to .../NM00031` | `emulog.txt` lines 38-76 |
| Side files | `bios/r27v1602f.nvm` (1,024 bytes, all `0xff`), `bios/r27v1602f.mec` (4 bytes `0a 02 04 01`), `NM00031/sram.bin` (32,768 bytes of zero) | `xxd` |
| Savestates | none yet (`sstates/` empty); `SavestateCompressionType = 2` in `PCSX2.ini` (see doc 02 for why this matters to Ghidra) | `PCSX2.ini` line 60 |
| Data folder (macOS) | PCSX2x6 keeps its own `~/Library/Application Support/PCSX2x6` (stock PCSX2 2.8.2 in `.../PCSX2` cannot open an `.acgame`: "Unable to identify the ISO image type"). A fresh install looks for the dongle in its `memcards/` folder ("requested dongle image does not exist!"; a copy of `pcsx2x6/NM00031.ps2` there keeps the repository file untouched) and has `EnablePINE = false` (PINE slot 28011). Launch: `PCSX2-v0.2.22.app/Contents/MacOS/PCSX2 -batch -- <abs path>/pcsx2x6/NM00031.acgame`; the unsigned app needs its quarantine flag removed by the user first | `emulog.txt`, 2026-10-17 |
| Tick pacing seen through PINE | On 2026-11-25 the emulator ran about 53 game ticks a second in bursts (median gap 6.5 ms between ticks): a capture that waited a fixed 3 ms after the counter moved kept 118 of 300 frames, one that re-reads until two reads in a row agree with the counter unchanged (`tools/motion_capture.py` `settle`) kept 299 (median 1.8 ms). The batched reads cost about 0.5 ms for both fighters, 0.3 ms for the AI block (both brains), 0.1 ms for the other globals | PINE timing, `tools/README.md` (`motion_capture.py`) [C live] |

Important operational finding **[C]**: the memory card file `pcsx2x6/NM00031.ps2` **is rewritten by the emulator**
("Memory card 'NM00031.ps2' was saved", log lines 121/..., and its size/layout changed during the session: first
`McdSlot 0 ... [7 MB, Formatted]`, later `[8 MB, Formatted]`). The file's SHA-1 changed during this analysis
(`c0cc483a...` -> `ef57f5c8...`) because its internal layout changed from "8 MiB data + 256 KiB spare" to
"interleaved 528-byte pages"; the *data* is bit-identical to MAME's `sc31001-na-a.ic002` (section 4.2).
Keep a pristine copy of the dongle image (the MAME set `soulclb3/` is the reference).

### 1.4 Arcade IOP drivers (what the cabinet-specific hardware looks like to software)

`IRXPK246.301` on the dongle packs 25 IOP modules (full table: `docs/data/irxpk246_301_modules.csv`; produced by
`tools/nlz.py irxpk`). The `ac*` modules are Namco's "arcade" drivers; their roles below are inferred from the
embedded `.iopmod` names [L] (names are confirmed, roles are the natural reading).

| Module | Size | `.iopmod` name / version | Presumed role |
|---|---:|---|---|
| `accore.irx` | 6,528 | Arcade_Core 1.01 | arcade board core service (`ac0:`/`ac1:` devices) |
| `acjv.irx` + `fpgajvld.irx` | 1,792 + 160,384 | Arcade_JV 1.01 / "FPGA/JV Loader" 1.01 | JVS I/O interface; `fpgajvld` is large -> probably carries an FPGA bitstream [H] |
| `acata.irx` | 11,968 | ATA/ATAPI_driver 1.01 | IDE/ATA access to the media (DVD/HDD) |
| `accdvd.irx`, `accdvde.irx` | 36,032 + 6,784 | CD/DVD_Compatible (/EE) | presents the ATA media through the standard `cdrom0:` / `sceCd*` API (`accdvd:thread:rpc_*` strings seen in `SC3LOAD`) |
| `acmem.irx`, `acmeme.irx`, `acram.irx`, `acsram.irx` | 2,688 / 6,016 / 4,800 / 1,408 | Arcade_Memory_Access (/EE), Arcade_Ex_Memory, Arcade_SRAM | extra RAM and the 32 KB backup SRAM |
| `actimer.irx`, `setrtc.irx` | 2,880 / 17,472 | simple_timer, (no name) | timer / real-time clock |
| `acuart.irx`, `zsuart.irx` | 6,528 / 5,696 | UART_driver, ZSUART_TEST | serial ports (LED boards etc.) [H] |
| `mcman.irx` | 83,776 | **dongleman 2.15** | replacement MCMAN that talks to the dongle (the BIOS has the same `dongleman` module) |
| `daemonmain.irx` | 10,240 | **Sec_Checker 1.01** | security check daemon (also in BIOS as `DAEMON`) |
| `mcserv`, `padman`, `mtapman`, `sio2man` | 7,424 / 45,824 / 10,880 / 6,208 | standard Sony modules (padman 4.33, sio2man 2.04) | memory card server, pads, multitap, SIO2 |
| `libsd`, `sdrdrv`, `nuSound`, `cri_adxi` | 28,672 / 9,216 / 18,048 / 75,200 | Sound_Device_Library 3.03, sdr_driver 4.01, NU_SOUND, CRI_ADX_Driver 9.44 | audio: SPU2 + **CRI ADX** streaming (matches the `bgm.afs`/`voice.afs` files) |
| `panicsys.irx` | 3,520 | System_Panic_Reporter | fatal error screen |

---------------------------------------------------------------------------------------------------

## 2. MAME ROM set layout

`soulclb3.zip` (TorrentZipped) contains exactly three files; `sys246.zip` the BIOS. The game also needs the
DVD CHD (`sc31001-na-dvd0-b.chd`, section 3). **[C]** values below were hashed locally and agree with the MAME driver
source (WebFetch of `namcops2.cpp`).

| File (in zip) | Size | SHA-1 | MAME region / offset | What it is |
|---|---:|---|---|---|
| `soulclb3/sc31001-na-a.ic002` | 8,388,608 | `6bb2d31cb669336345b5508bcca56936ea97c04a` | `key` @ `0x000000` | Dongle NAND data area, 16384 pages x 512 B, **no spare bytes**; PS2 memory card image (section 4) |
| `soulclb3/sc31001-na-a_spr.ic002` | 262,144 | `13bc6a3688985c0cd9900b063824a4af691a1b31` | `key` @ `0x800000` | The dongle's NAND **spare area**: 16384 pages x 16 B (ECC + marker bytes), see 4.3 |
| `soulclb3a/sc31002-na-a.ic002` | 8,650,752 | `01e628344b2cde2edbda9ffea53af6a63e3bddf1` | `key` @ `0x000000` (size `0x840000`) | A **second dongle**; data **and** spare interleaved as 16384 x (512+16) bytes (the standard `.ps2` card layout) |
| `sys246.zip` -> `r27v1602f.7d` | 2,097,152 | `f0a74bbcaf801f3fd0b7002ebd0118564aae3528` | `bios` | System 246 rack C BIOS (PS2 ROMDIR image); CRC `2b2e41a2` |

* MAME region sizes: `bios` `0x200000`, `key` `0x840000` (= `0x800000` data + `0x040000` spare, "ROMREGION_ERASE00"),
  `dvd` = CHD disk image. The suffix `ic002` is the chip position label (IC002) of the dongle's 8 MB NAND flash on the
  dongle PCB; the `_spr` file is the same chip's out-of-band area [L]. Public statements: dongle = "8 MB NAND flash" (WebSearch).
* Variants in the driver [C, via WebFetch summary - the two fetches disagreed on `soulclb3b`, so [L]]:
  `soulclb3` = SC31001-NA-A key + NA-B disc; `soulclb3a` = SC31002-NA-A key + NA-B disc; `soulclb3b` = SC31002-NA-A key + NA-A disc
  (an older DVD `sc31001-na-dvd0-a`, **not** present here). MAME legend `@` = "multiple DVDs/dongles are compatible in any combination".
  Our local evidence agrees: the dongle files are interchangeable between 31001 and 31002 except the per-dongle bytes (doc 01 section 6).
* The disc name `sc31001-na-dvd0-b` matches the id file on the DVD: `SC3AC12.BIN` = `SC3100-1-NA-DVD0-B03\n`
  (`DVD0`, revision `B03`) while the dongle's `SC3MASTR.BIN` = `SC3100-1-NA-MPR0-A10\n` (`MPR0` = master program, revision `A10`).
* `cfg/` contains MAME config files only (`default.cfg`: audio effect chain Filters/Compressor/Reverb/Equalizer;
  `soulclb3.cfg`, `___empty.cfg` empty). They carry no game data.
* Re-packaging check: all three `.ic002` files and the BIOS carry the TorrentZip timestamp `1996-12-24 23:32`.

---------------------------------------------------------------------------------------------------

## 3. The DVD: CHD container -> raw image -> ISO9660

### 3.1 CHD structure (`chdman info`)

```
$ chdman info -i sc31001-na-dvd0-b.chd
chdman - MAME Compressed Hunks of Data (CHD) manager 0.289 (unknown)
File Version: 5
Logical size: 4,012,509,184 bytes
Hunk Size:    4,096 bytes
Total Hunks:  979,617
Unit Size:    512 bytes
Total Units:  7,836,932
Compression:  lzma (LZMA), zlib (Deflate), huff (Huffman), flac (FLAC)
CHD size:     1,285,620,775 bytes
Ratio:        32.0%
SHA1:         b46ee35083f8fcc091ce562951c55fbdbb929e4b
Data SHA1:    92dc2eb22b7a4ca76bed44a3521a4d5910d1ed8b
Metadata:     Tag='GDDD'  Index=0  Length=36 bytes
              CYLS:115249,HEADS:2,SECS:34,BPS:512.
```

(`chdman info -v` adds the per-codec hunk statistics: 4,613 uncompressed, 550,317 "copy from self" (dedup, 56.2 %),
202,113 LZMA, 20,266 Deflate, 201,886 Huffman, 422 FLAC.)

* **[C]** It is a CHD **v5 hard-disk** image (metadata tag `GDDD`), *not* a CD/DVD-typed CHD: geometry
  115,249 cyl x 2 heads x 34 sectors x 512 B = 7,836,932 sectors = 4,012,509,184 bytes. MAME mounts it as an IDE disk
  (`DISK_IMAGE_READONLY("sc31001-na-dvd0-b", ..., SHA1(b46ee350...))` in the driver).
* **[C]** Both hashes `chdman info` prints are fields of the CHD v5 header, not hashes of the file: `SHA1` is the header's
  overall SHA-1 (offset 84; chdman's "Overall SHA1 verification" checks it), the value the MAME driver lists; `Data SHA1`
  is the header's raw-data SHA-1 (offset 64), the SHA-1 of the payload. The file's own SHA-1
  (`shasum -a 1 sc31001-na-dvd0-b.chd` = `4f96ca5728b2bd4c35feaf97dcdbd1760b300835`) is neither and changes whenever the
  CHD is recompressed, so it identifies nothing; check a CHD by its header fields or by the SHA-1 of the extracted image
  (header bytes read directly, 2026-11-29; corrected: the earlier text called the `SHA1` line the file's own SHA-1).
* Hunk = 4,096 B = 8 sectors; unit = 512 B sector.
* **[C]** `chdman verify -i sc31001-na-dvd0-b.chd` -> `Raw SHA1 verification successful! Overall SHA1 verification successful!`
* **[C] Conversion to a raw image** (works, tested):
  ```
  chdman extracthd -i sc31001-na-dvd0-b.chd -o NM00031.iso      # (extractraw was not tested)
  shasum -a 1 NM00031.iso   # 92dc2eb22b7a4ca76bed44a3521a4d5910d1ed8b  == "Data SHA1" above
  ```
  The `NM00031.iso` already present in `pcsx2x6/NM00031/` has exactly this SHA-1, so it is a lossless raw dump.
  (`extractcd`/`extractdvd` expect CD/DVD-typed CHDs and were not used; this one is typed as a hard disk.)
* Re-creating a CHD from the ISO (`chdman createhd`, with the same hunk size/geometry) was not attempted.

### 3.2 ISO9660 layout (`tools/iso_list.py`)

Raw image = 1,959,233 sectors of 2048 bytes (4,012,509,184 B). The ISO9660 volume itself ends earlier:

```
$ python3 -I tools/iso_list.py pcsx2x6/NM00031/NM00031.iso --csv docs/data/iso_file_table.csv   (abridged)
volume id      : SC31001-NA-DVD0B
system id      : ''
volume sectors : 1956048 (4005986304 bytes)
image size     : 4012509184 (1959233 sectors)
tail after ISO : 6522880 bytes (3185 sectors) starting at LBA 1956048
publisher/preparer/app: FOXBURNER | FOXBURNER |
created        : b'1970010109000000\x00'
```

* **[C]** Volume id `SC31001-NA-DVD0B` (Joliet SVD carries the same name in UCS-2). System id and application id empty;
  publisher and preparer both `FOXBURNER` (mastering tool string). Creation/modification date in the PVD is zeroed
  (`1970-01-01`), file records carry real build dates (2005-03-25 ... 2006-04-06; GMT offset byte `0x24` = +9 h, i.e. JST, the times printed in the CSV are the raw local times).
* **[C]** Descriptors: PVD sector 16, Joliet SVD (escape `%/@`, level-1 UCS-2) sector 17, terminator sector 18; path
  tables sectors 19-22 (L at 19/21, M at 20/22), root directory at LBA 23 (ISO) and 24 (Joliet). Sectors 25-149 are zero.
* **[C]** **Tail after the volume end**: 3,185 sectors (6,522,880 bytes) from LBA 1,956,048 to the end of the image, **all zero**
  (checked: 0 non-zero sectors). It is geometry padding from the CHD (disk size rounded up to whole cylinders: 115,249 x 68 sectors).
  There is no hidden data in it.
* **[C]** Files (15, all `;1` versions; full table in `docs/data/iso_file_table.csv`):

| LBA | Byte offset | Size (bytes) | Name | Notes |
|---:|---:|---:|---|---|
| 150 | 307,200 | 2,088,126 | `SC3AC10.BIN;1` | game program build B03 (stream-obfuscated + NLZ; decrypts offline, doc 01 section 6.2) |
| 1170 | 2,396,160 | 27 | `SC3AC11.BIN;1` | 27-byte binary, high entropy; DVD-side counterpart of the dongle's `SC3GAME.KEY` |
| 1171 | 2,398,208 | 21 | `SC3AC12.BIN;1` | text `SC3100-1-NA-DVD0-B03\n` (disc id) |
| 1172 | 2,400,256 | 113 | `FLISTD2.TXT;1` | file list (CRLF), see below |
| 1173 | 2,402,304 | 2,048 | `MOVIE2.AFS;1` | AFS archive with 22 slots (`AFS\0` + count `0x16`), no payload ("empty" AFS) |
| 1174 | 2,404,352 | 622,075,904 | `BGM2.AFS;1` | CRI AFS, background music |
| 304,922 | 624,480,256 | 212,305,920 | `VOICE2.AFS;1` | CRI AFS, voices |
| 408,587 | 836,786,176 | 4,814,848 | `SE2.AFS;1` | CRI AFS, sound effects |
| 410,938 | 841,601,024 | 1,162,592,256 | `ROOT2.OLK;1` | main data archive ("olnk"); documented by the data agents |
| 978,610 | 2,004,193,280 | 113 | `FLISTD.TXT;1` | identical to `FLISTD2.TXT` |
| 978,611 | 2,004,195,328 | 2,048 | `MOVIE.AFS;1` | identical to `MOVIE2.AFS` |
| 978,612 | 2,004,197,376 | 622,075,904 | `BGM.AFS;1` | identical to `BGM2.AFS` |
| 1,282,360 | 2,626,273,280 | 212,305,920 | `VOICE.AFS;1` | identical to `VOICE2.AFS` |
| 1,386,025 | 2,838,579,200 | 4,814,848 | `SE.AFS;1` | identical to `SE2.AFS` |
| 1,388,376 | 2,843,394,048 | 1,162,592,256 | `ROOT.OLK;1` | identical to `ROOT2.OLK`; ends at LBA 1,956,047 = last sector of the volume |

* **[C] Two copies of every data file.** The five payload files (+ `FLISTD`, `MOVIE`) exist twice, first as `*2.*` (LBA 1,172-978,609) then
  as the plain-named copy (LBA 978,610-1,956,047). Content was compared: SHA-1 of the ranges is identical
  (`bgm` `bdfcd487...`, `voice` `dc393ce2...`, `se` `8427383a...`, `root` `7b8b3e0e...`); `flistd`/`movie` identical byte for byte.
  `FLISTD.TXT` content (CRLF): `\root.olk \movie.afs \bgm.afs \voice.afs \se.afs \root2.olk \movie2.afs \bgm2.afs \voice2.afs \se2.afs`,
  i.e. it lists both copies in that order. **[H]** purpose: the game picks the copy (`Root1st`/`RootReld`/`Insd1st` strings
  at `0x4bf630-0x4bf648` in the game image) to keep reads on the outer/inner DVD zone or for redundancy; the game string table
  also contains `\FLISTD.TXT` (`0x4bf500`) and the file-list cache messages `DVCI: ... Total %d files`.
* **[C]** SC3AC10.BIN starts at **LBA 150** (byte offset 307,200) - the customary 2-second (150 sector) lead-in offset of
  PS2/DVD mastering. The arcade loader opens it as `cdrom0:\SC3AC10.BIN;1` (string `cdrom0:\%s;1` in `SC3LOAD`).
* Size accounting: one copy of the data = 2,001,791,089 bytes (`BGM`+`VOICE`+`SE`+`ROOT` = 2,001,788,928 plus 2,048 + 113); two copies +
  `SC3AC10/11/12.BIN` (2,088,174 B) = 4,005,670,352 B of file data inside a 4,005,986,304 B volume (the rest is sector padding/descriptors).
* The game binary also references archive names that are **not** files on this DVD: `motinfo.olk`, `cpudata.olk`, `cdata.olk`,
  `event.olk`, `stage.olk`, `human.olk` (`0x4bf548-0x4bf5d8`, next to `root.olk`). They are most likely the logical names of the
  sub-archives inside `root.olk` (the data agents' olnk analysis found 5 sub-archives) - [H]; check against their olnk document.
* The small files extracted earlier into the scratch directory (`SC3AC10.BIN` ... `se2.afs`) were re-compared against the
  ISO bytes: all byte-identical (SHA-1 `8d13c49f...` for `SC3AC10.BIN`, `05b8e2a0...` for `SC3AC11.BIN`, `235c80bf...` for `SC3AC12.BIN`).

### 3.3 Reading files from the ISO without a mount

```
python3 -I tools/iso_list.py <image.iso>                 # list
dd if=NM00031.iso bs=2048 skip=150 count=1020 | head -c 2088126 > SC3AC10.BIN   # extract by LBA from the CSV
```

---------------------------------------------------------------------------------------------------

## 4. The dongle image (summary; details in doc 01)

* The dongle is an **8 MB PS2 MagicGate memory-card-format NAND**: 16384 pages x (512+16) bytes, 1 KB clusters.
  `tools/ps2mc.py` auto-detects the three on-disk layouts that occur here:
  * `soulclb3/sc31001-na-a.ic002` - 8,388,608 B, data only (+ `_spr` file separately);
  * `soulclb3a/sc31002-na-a.ic002` - 8,650,752 B, 528-byte interleaved pages;
  * `pcsx2x6/NM00031.ps2` - originally 8 MiB data followed by 256 KiB spare (as in MAME's `key` region), **now** 528-byte interleaved after the
    emulator re-saved it.
* The 8 MiB data area of `NM00031.ps2` equals `sc31001-na-a.ic002` bit for bit, and its spare area equals `sc31001-na-a_spr.ic002`:
  ```
  python3 -I - <<E   # (excerpt of the check that was run)
  A=ps2mc.MC('soulclb3/sc31001-na-a.ic002','soulclb3/sc31001-na-a_spr.ic002'); N=ps2mc.MC('pcsx2x6/NM00031.ps2')
  A.data==N.data -> True ; A.spare==N.spare -> True
  E
  ```
  So **the emulator is using the `soulclb3` (SC31001-NA-A) dongle**.
* Contents of the card (14 files, 3,833,451 bytes ~ 3.66 MB of 8 MB): see `docs/data/dongle_files.csv` and doc 01.

## 5. Open questions for this document

1. Why every data file is duplicated on the DVD (zone placement vs. redundancy)? Needs a look at the game's `Root1st/RootReld` logic.
2. Exact System 246 vs 256 RAM/clock options on the *original* cabinet - public sources disagree; irrelevant for the remake.
3. MAME's `soulclb3b` pairing (older NA-A DVD) cannot be checked, the disc is not in the repository.

## 6. Sources (public, used as data)

* MAME `src/mame/namco/namcops2.cpp` - https://github.com/mamedev/mame/blob/master/src/mame/namco/namcops2.cpp (WebFetch summary)
* Wikipedia, "Namco System 246" (found via WebSearch; direct fetch returned 404) - https://en.wikipedia.org/wiki/Namco_System_246
* Arcade Otaku wiki, "Namco System 246/256" - https://wiki.arcadeotaku.com/w/System_246 (WebSearch snippet; fetch blocked)
* arcade-projects.com, "Namco System 246 emulation on PCSX2" - https://www.arcade-projects.com/threads/namco-system-246-emulation-on-pcsx2.16482/post-264138
* PCSX2x6 news coverage - https://www.generationamiga.com/2026/07/07/pcsx2x6-brings-ps2-arcade-emulation-to-pc-with-major-compatibility-boost/
