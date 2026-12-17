# 01 - Boot chain, dongle contents and security

Evidence tags: **[C]** confirmed (reproduced from files in this repository or a primary public source),
**[L]** likely, **[H]** hypothesis. Companion docs: `00-platform-and-media.md` (hardware, CHD, ISO),
`02-executable-analysis.md` (EE code analysis and the "get decrypted code" procedure).
Tools: `tools/ps2mc.py` (card image parser), `tools/romdir.py` (IOP ROMDIR images), `tools/nlz.py` (Namco LZ decompressor),
`tools/entropy_map.py`, `tools/proverb_unpack.py`.

**Scope statement.** This document records what the files show and what is publicly known. **No attempt was made to defeat
the dongle's cryptography** (MagicGate/SECRMAN authentication, the encrypted `boot.bin` blocks, the `SC3AC10.BIN` cipher - the last is now solved, it is only the loader's own stream obfuscation, section 6.2).
`tools/nlz.py` is a plain decompressor for files that turned out to be *compressed, not encrypted*; `tools/sc3ac_crypt.py` removes the loader's stream obfuscation of `SC3AC10.BIN` (section 6.2).

---------------------------------------------------------------------------------------------------

## 1. Summary

```
 power on
   |
   v
 [1] BIOS  r27v1602f.7d (System 246 "rack C", ROM dated 2002-11-19)  - rom0 ROMDIR, 2 MB
       OSDSYS (arcade boot program) loads rom0:SIO2MAN + rom0:MCMAN ("dongleman"), authenticates the card
       (SECRMAN "secrman_for_arcade": SecrAuthCard/SecrAuthDongle/SecrCardBootFile)  and executes  mc0:boot.bin
   |
   v
 [2] mc0:boot.bin  (46,904 B)  - MagicGate-protected ELF ("KELF"-style), partly encrypted, partly readable
       runs at EE 0x01000000, replaces/reloads IOP modules, then starts  SC3LOAD  with the argument "DANGLE"
       (ACLOAD / IOPRP214A on the card are IOP images used in this stage - [L])
   |
   v
 [3] mc0:SC3LOAD  (142,328 B, plain ELF, entry 0x01000008)   <-- fully readable
       reboots the IOP with IOPRP301.246, loads 15 IRX modules (rom + IRXPK246.301 pack), inits GS,
       reads SC3GAME.KEY (dongle) and SC3AC11.BIN (DVD), then picks ONE of
          a) cdrom0:\SC3AC10.BIN;1  (DVD, 2,088,126 B, obfuscated+NLZ, build "B03")   - [C] used when the DVD stamp is newer than the dongle's (section 6.2)
          b) mc0:SC3GAME            (dongle, 2,088,743 B, NLZ-compressed, build "A10") - fallback
       loads it to EE 0x01100000, decodes to 0x00100000 and jumps there ("START PROGRAM")
   |
   v
 [4] game program (flat EE image 0x00100000-0x004e5078 + bss to 0x0055c390, entry 0x00100000)
       reads data via accdvd/acata from the DVD image:  root.olk / bgm.afs / voice.afs / se.afs / movie.afs
       reads from the dongle: PS2AC01/02 (serial / area code), SC3MASTR.BIN, CPUDATA.BIN (NLZ chunks)
```

Key discovery **[C]**: only `boot.bin`'s first ~2.5 KB (MagicGate) and `SC3AC10.BIN` (a simple stream obfuscation, section 6.2) are not plain. `SC3LOAD` is a plain ELF; `SC3GAME` and
`CPUDATA.BIN` and `IRXPK246.301` are merely LZ-compressed (format recovered in section 6 and in `tools/nlz.py`).
The **A10 game executable is therefore recoverable statically**, no emulator needed (doc 02).

---------------------------------------------------------------------------------------------------

## 2. Stage 1 - the BIOS (`r27v1602f.7d`) and how it reaches the dongle

`python3 -I tools/romdir.py list bios/r27v1602f.7d` (abridged; module dates are 2002-10-14 unless noted; the ROM is a 2,097,152-byte image whose data ends near `0x166380`, the rest is zero):

```
ROMDIR   comment: 20021119-163841,rom.conf,rom.bin,hakama@hakama-sun/~/work/arcade/rom/test
SYSMEM LOADCORE BOARDINF EXCEPMAN INTRMANP/I SSBUSC TIMEMANP/I DMACMAN SYSCLIB HEAPLIB THREADMAN VBLANK IOMAN MODLOAD
ROMDRV STDIO SIFMAN SIFINIT REBOOT DECI2* EENULL CLEARSPU APPLOAD IGREETING THPERF EECONF ROMVER XSIO2MAN IOPBTCONF
RDRAM THMON ACDEV("arcade_device_service" 1.01) EESYNC IOPBOOT TESTMODE(0x16a38 B) FILEIO KROMG KROM VERSTR TESTSPU
LIBSD XPADMAN KERNEL(0x15ca8 B, 2002-11-19) EELOAD LOADFILE SIFCMD SIO2MAN SECRMAN("secrman_for_arcade" 1.04)
MCMAN("dongleman" 2.13) MCMANO("mcman_cex" 2.13) CDVDMAN UDNL MCSERV MTAP PADMAN CDVDFSV USBD ILINK ILSOCK OSDSYS LED SSND
SSDATA ESDATA DAEMON("Sec_Checker" 1.01)
ROMVER   0100TZ20000306        VERSTR  "System ROM Version 5.0 03/06/00 T"
```

* **[C]** `ROMVER` = `0100TZ20000306` (region letter `T` = tool/arcade class, date 2000-03-06) and the emulator reports it as
  `BIOS Found: COH-H System 246 Rack C 20021119-163841` (log line 29).
* **[C]** Arcade-specific modules in the BIOS: `ACDEV` (device `ac0:`/`ac1:`), `BOARDINF`, `SECRMAN` ("secrman_for_arcade"),
  `MCMAN` = **"dongleman"** (a memory-card driver that speaks to the dongle) next to the stock `MCMANO` ("mcman_cex"),
  `DAEMON` = **"Sec_Checker"**, `TESTMODE` (the BIOS's own service menu), `LED`.
* **[C]** The BIOS's arcade boot program (inside `OSDSYS`, strings at ROM offsets `0x14ccc0-0x14ce50`):
  ```
  argc %d  argv %s     -m rom0:SIO2MAN     -m rom0:MCMAN     -x mc0:boot.bin     -time  rom0:LED  -file rom0:SSDATA  rom0:SSND ...
  Boot Program Error  rom0:SIO2MAN  rom0:MCMAN  mc0:boot.bin
  Dongle Driver Load Fail.   Dongle Card Does Not Exist or Is Not Right.   Boot File Not Exit.   Boot File Is Not Right.   open return %d
  ```
  So the BIOS loads `SIO2MAN` and `MCMAN`(dongleman) from ROM, opens **`mc0:boot.bin`** and executes it; the four error strings are
  the failure modes shown on screen. (`loadelf version 3.30` string also present.)
* **[C]** SECRMAN debug strings (ROM offset `0xc950c...`): `SecrAuthCard start`, `SecrAuthDongle start`, `dongle auth 0x60`,
  `dongle auth 0x00 ... 0x14`, `card auth 0x10-0x14/0x60`, `card decrypt 0x40-0x43`, `card encrypt 0x50-0x53`,
  `SecrCardBootFile: Cannot decrypt header`, `SecrDiskBootFile: ...`, `SecrDownloadFile: Cannot get kbit / kc`. These are the Sony MagicGate
  routines (card authentication, KELF header decryption, `kbit`/`kc` key derivation) - the dongle authenticates itself to the board and the
  BIOS decrypts the boot file's header with keys it derives from that exchange.
* **Public knowledge [C, arcade-projects.com thread, via WebFetch]**: the dongle is a MagicGate memory card in slot 1; the BIOS loads
  `mc0:boot.bin`; `boot.bin` is a MagicGate-encrypted ELF with a KELF header and a **non-standard key set** (standard PS2 keys do not
  decrypt it); for Tekken 4 the chain is BIOS -> `boot.bin` -> `TC4LOAD` (argument `DANGLE`) -> `TC4GAME`. SC3AE follows the same
  pattern (`SC3LOAD`, `DANGLE`, `SC3GAME`, below). The same thread reports the keys for this hardware later became known to the
  emulator developers; we do not use or reproduce any key material.

---------------------------------------------------------------------------------------------------

## 3. Stage 2 - `mc0:boot.bin` (46,904 bytes = `0xb738`)

`boot.bin` is byte-identical between `soulclb3` (SC31001) and the PCSX2x6 `NM00031.ps2`; it differs from `soulclb3a` (SC31002) in exactly
**32 bytes at file offsets `0x28-0x47`** (cmp: 32 differences, one contiguous range) - per-card personalisation of the MagicGate header [L].

```
00000000: 0100 0000 0200 0000 0300 0000 0400 0000   <- 1,2,3,4 (u32 LE)
00000010: f8b5 0000 4001 0007 2c02 0000 0300 0000   <- 0xb5f8 = file size - 0x140 ; 0x0140 ; 0x0007 ; 0x22c ; 3
00000020: 2192 bcab 53ba d4d9 0209 63f0 0f90 f23d   <- bytes 0x28..0x47 differ between the two dongles
00000030: 79c6 928d 9fce a501 9038 0e2c 10ec 8e8d   <- high-entropy (encrypted) from here
```

* **[C]** Structure found by walking the file: a **0x140-byte header** (`0x0000-0x013f`, fields above; `0x140 + 0xb5f8 = 0xb738`), followed by an
  **ELF image that starts at file offset `0x140`** (all ELF "file offsets" below are relative to it). Evidence: the file ends with a plaintext
  ELF **section header table of 10 entries** at `0xb5a8-0xb737` (first entry all zero); `.shstrtab` (`0xb3e0` +`0x140` = `0xb520`, size `0x88`) ends exactly at
  the start of that table. Parsed table:

  | # | section | addr | ELF off | size | flags |
  |---|---|---|---:|---:|---|
  | 1 | `.text` (+ `.text.Expand*`) | `0x01000000` | `0x80` | `0xae8` | AX |
  | 2-6 | `.text.ExpandGetSize/.Expand/.ExpandMain/.ExpandSetBlock/.ExpandInit` | `0x01000ae8-0x01000d1c` | `0xb68-0xd80` | small | AX |
  | 7 | `.reginfo` | `0x01000d1c` | `0xb3c8` | `0x18` | - |
  | 8 | `.data` | `0x01000d80` | `0xe00` | `0xa5c8` | WA |
  | 9 | `.shstrtab` | 0 | `0xb3e0` | `0x88` | - |

  Section names visible in the plaintext `.shstrtab` (`0xb521-0xb5a6`): `.symtab .strtab .shstrtab .text .text.ExpandGetSize .text.Expand .text.ExpandMain
  .text.ExpandSetBlock .text.ExpandInit .reginfo .data`. The `Expand*` functions are a Namco "expand" (decompression) helper - consistent with the NLZ
  family used elsewhere on the card [H].
* **[C]** Entropy per 512-byte block (`tools/entropy_map.py`): `0x0000-0x09ff` = 7.36-7.66 bits/byte (indistinguishable from random for 512-byte
  blocks -> **encrypted**: the KELF header plus the first 0x8c0 bytes of the ELF image, i.e. the ELF header, program header and the start of `.text`);
  from `0x0a00` on entropy falls to 3.4-7.1 and **MIPS code/strings are visible**:
  * `0x0a00-0x0b7f`: a run of 16-byte syscall stubs (`addiu v1,zero,N ; syscall ; jr ra ; nop`, N = `0x6c,0x6d,...`) - the standard EE kernel stub table;
  * from `0x0f40` (start of `.data`): text and MIPS code fragments interleaved with ~8-24-byte islands of random-looking bytes (not NLZ: a tolerant NLZ decode attempted at every start offset never gets past 96 bytes);
  * readable fragments (all around `0xa7ed-0xa940`): `replace module`, ` filename:%s`, `iop #`, `mc0:IOPRP`, `ERROR: Can't `, `rom0:SIO2MAN`, `MC`, `... All L...`,
    `COPY_CODE`, `GAME`, `LOADER`, `uff = %x`, `addr:0x%08x "%s" found`, `check copy pro...`, `mc1:SC3`, `Security code`, `after nlz (`, `OPEN FAIL`, `INVALID SIZ...`,
    library tags `PsIIlibkernl1631`, `PsIIlibgraph2100`, `kernl2140`, `rom0:UDNL` fragments.
  Interpretation **[H]**: MagicGate "KELF" files are encrypted in blocks selected by a block information table; here the header/first bytes are encrypted and
  the data section is only *partially* obfuscated. I did **not** try to decode the islands. What the readable fragments tell us about behaviour **[L]**:
  `boot.bin` replaces IOP modules (`replace module`, `mc0:IOPRP...`, `rom0:UDNL`), checks a copy-protection/security code, and then loads the `SC3...` loader.
* **[C]** What the stand-in does (PCSX2x6 `proverb.elf`, section 8) is the *same job in the clear*: strings `mc0:SC3LOAD`, `DANGLE`, `rom0:SIO2MAN`, `rom0:MCMAN`, `rom0:SYSCLIB`,
  `img0:`, `img1:`, `rom0:UDNL`. This tells us what the real `boot.bin` must achieve: reboot the IOP with an image (`rom0:UDNL`) that contains the
  needed modules and start `SC3LOAD` from the card with argument `DANGLE`.
* **[L]** `ACLOAD` (86,561 B) and `IOPRP214A` (91,265 B) on the card are the IOP images that `boot.bin` feeds to `UDNL`:
  ```
  ACLOAD    RESET ROMDIR EXTINFO IOPBTCONF EESYNC2(SyncEE 3.01) EESYNC(DummyIRX 1.01) MCMAN(dongleman 2.14, 82,997 B) REBOOT(RebootByEE 2.01)
            ROMDIR comment: 20001001-175907,conffile.ac,acload.img,hakama@hakama-sun/work/arcade/boot_mc/elfboot/img
  IOPRP214A SIFCMD(2.06) FILEIO(2.07) CDVDFSV(2.16, cdvd_ee_driver) LOADFILE(2.01) TIMEMANI(2.01) ROMDRV(2.01) IOMAN(2.01)
            ROMDIR comment: 20010426-122837,ioprp214.conf,ioprp214a.img,root@DHCP198/local/sce/iop/modules/ioprp214.img.dir
  ```
  The "boot_mc/elfboot" path in `ACLOAD` and the module set (a minimal IOP with only the dongle MCMAN + reboot helpers) fit "IOP image used during card boot".
  Neither is referenced by any plaintext string elsewhere (`grep` in BIOS, `SC3LOAD`, `SC3GAME`, IRX pack: no hit for `ACLOAD`/`IOPRP214`), but `boot.bin` contains
  `mc0:IOPRP`.

---------------------------------------------------------------------------------------------------

## 4. Stage 3 - `SC3LOAD` (plain ELF, 142,328 bytes)

`SC3LOAD` is an ordinary unencrypted EE ELF (compiled with the Sony SDK; `.mdebug.eabi64`; path string `../../prog/sys246/dwmoduleman.cpp`):

```
ELF32 LE MIPS (R5900) EXEC, entry 0x01000008, flags 0x20924001
PH0 MIPS_REGINFO  PH1 LOAD 0x01000000 filesz 0x1d6a4 (R+X)   PH2 LOAD 0x0101d700 filesz 0x4184 memsz 0xce98 (R+W)
.text 0x01000000 (0x1d68c) .data 0x0101d700 .rodata 0x0101f680 (0x21b8) .bss 0x01021980 (0x8c18)  -> image ends at 0x0102a598
```

Strings and what the code does (cross-references found by scanning `lui/addiu` pairs; function addresses are EE RAM addresses) **[C]** unless tagged:

* Launch arguments are compared with `ac0:SC3LOAD`, `DANGLE`, `mc0:`, `ac1:START`, `host0:`, `mc1:` (code at `0x01000e44-0x01000f18`) - the launcher's `argv` selects the
  device prefix/mode (`DANGLE` = launched from the dongle) [L]. Format strings `%s%s`, `cdrom0:\%s.;1`, `cdrom0:\%s;1` build file paths.
* IOP reboot: `IOPRP301.246` (read from the card, `mc0:`), `rom0:UDNL`, `reboot_iop: [%s]`, `reboot_iop2: [%s]`.
  Module list loaded in this order (`0x010011ac-0x010012c4`): `sio2man mcman daemonmain accore fpgajvld acjv acram acsram acmem acmeme actimer acata accdvd accdvde padman`;
  the first two come from ROM (`load module from rom: %s`, `rom0:SIO2MAN`, `rom0:MCMAN`, `rom0:MCMANO`), the rest from **`IRXPK246.301`** (`read_nlzpackfile`:
  an **NLZ**-compressed pack; messages `nlzbuff = %p`, `load module from pack: %s argc=%d`, `search file: %s not found`). Source file named in debug strings:
  `../../prog/sys246/dwmoduleman.cpp` ("Please submit a Problem Report to dwen" = Namco's in-house module manager).
* Linked-in Sony SDK strings: `SceStdio*Sema`, `sceGsDefDispEnv`, `sceGsSyncPath`, `sceCdInit`, `# TLB ...`, `rom0:ROMVER` - standard libkernl/libgraph/libcdvd.
* Key check (function `0x01001460`, `0x350`-byte frame): reads **`SC3GAME.KEY`** from `mc0:` (via `0x01000f30` + open at `0x010084b0`) and **`SC3AC11.BIN`** from `cdrom0:` (`0x01000fc8`),
  passes each to `0x01001d10` (output buffer `0x01021a60`; not analysed further - a neighbouring routine at `0x01001b78` is a CRC-16-like shift/xor loop over a byte string), and returns non-zero/zero.
  A bit-mask in `s4` records which of the two files could be read (1 = dongle key, 2 = DVD key, 3 = both).
* Selection (`0x01001a18-0x01001a64`): `SC3GAME.KEY`/`SC3AC11.BIN` check result non-zero -> **`SC3AC10.BIN`** (opened through the `cdrom0:` path function `0x01000fc8`);
  zero -> **`SC3GAME`** (through the `mc0:` function `0x01000f30`). Then `0x01001690` loads the chosen file; messages `START PROGRAM `, `SORRY, NOT STARTED.`, and the infinite
  loop at `0x01001a80` after a failure. **[L]** (decision logic read from disassembly, not executed.)
* Load/launch (`0x01001690-0x010018dc`): the file is read to **`0x01100000`**; the first dword is the *destination/entry address* (`lw s2,(0x01100000)`, = `0x00100000` for `SC3GAME`),
  `0x010013a0(src=0x01100004, dst=s2)` is the NLZ decoder (section 6) whose return value is the decoded size, caches are flushed (`0x010047a0`, `0x01006790`) and the loader does `jalr s2`.
  **[C]** for `SC3GAME` (verified by decoding it: first dword `0x00100000`, stream consumed exactly). For `SC3AC10.BIN` this is **[C]** after the stream obfuscation is removed (section 6.2); the same loader path is used and
  the same loader path (`0x01100000`) is used.
* The string `VersionA` (`0x0101ff20`) is used by a small routine at `0x01001aa0` (copies it next to two constants into globals at `0x01021a60/0x01021a70`) - purpose unknown [H: on-screen/log version tag].

`SC3LOAD`'s RAM footprint: `0x01000000-0x0102a598` (+ the staging buffer at `0x01100000`, ~2 MB for the compressed image). A RAM dump taken after the game
has started will still contain these regions unless the game reuses them.

---------------------------------------------------------------------------------------------------

## 5. Stage 4 - the game programs and data files

| File | Where | Size | Class | Evidence |
|---|---|---:|---|---|
| `SC3GAME` | dongle | 2,088,743 | **LZ-compressed, not encrypted** (build `A10`, test-mode build date "Mar 22 2006 18:06:33") | `tools/nlz.py sc3game` consumes exactly 2,088,743 B and yields a 4,083,832-byte MIPS image, entropy 5.25 |
| `SC3AC10.BIN` | DVD LBA 150 | 2,088,126 | **16-bit stream obfuscation + NLZ** (build `B03`, DVD revision; decrypts with `tools/sc3ac_crypt.py`, section 6.2) | entropy 7.99-8.00 in every 4 KB block (the XOR stream hides the LZ structure); does not decode with NLZ before decryption |
| `SC3AC11.BIN` | DVD | 27 | opaque, entropy 4.68 over 27 B (key/check value) | |
| `SC3GAME.KEY` | dongle | 27 | opaque | |
| `SC3AC12.BIN` | DVD | 21 | text `SC3100-1-NA-DVD0-B03\n` | |
| `SC3MASTR.BIN` | dongle | 21 | text `SC3100-1-NA-MPR0-A10\n` | referenced by the game as `masterid:%s` (test mode) |
| `PS2AC01` / `PS2AC02` / `PS2AC03` | dongle | 16 / 4 / 22 | per-dongle opaque bytes | game's test mode reads `PS2AC01` ("SERIAL No.:%s", "Serial Open Fail %d") and `PS2AC02` ("areacode:%d"); `PS2AC03` is not referenced by any plaintext string we found [H: used inside `boot.bin`/IRX] |
| `title.txt` | dongle | 50 | text `#PS2 Arcade Title.txt\nMAKER:NAMCO\nTITLE:NM00031\n` | |
| `IOPRP301.246` | dongle | 261,009 | plain ROMDIR image | psalm build 2006-02-13 (`.../sc3ac/sys246/psalm/build/ioprp300.img.dir`) |
| `IRXPK246.301` | dongle | 222,293 | NLZ-compressed pack of 25 `.irx` (571,648 B) | `docs/data/irxpk246_301_modules.csv` |
| `CPUDATA.BIN` | dongle | 894,208 | **30 NLZ-compressed chunks** (per-character CPU/AI data, see doc 02 section 5) | `docs/data/cpudata_chunks.csv` |

* **[C]** `SC3AC10.BIN` and `SC3GAME` are **different builds**: the files share no bytes (`cmp` differs at byte 1) and differ in size by 617 bytes; the DVD copy is the newer
  one (DVD id `B03`, file stamp 2006-04-06 18:07:24) vs the dongle's `A10` (dongle files stamped 2006-03-27 / 2006-04-03). `SC3LOAD` has two code paths for them (section 4).
  This is the mechanism by which Namco shipped a DVD update without replacing dongles - and why MAME lists several DVD/dongle combinations as interchangeable.
* **[C]** The decompressed `SC3GAME` contains the arcade service/test mode, the JVS I/O layer, the SC3 game code, and the CRI ADX/AFS/CVFS middleware (doc 02).
* **[C]** After the game starts it uses **ATA/CDVD IOP drivers** (`acata`/`accdvd`) to read the DVD image; `SC3AC10.BIN` and the four `.afs`/`.olk` family are opened by the game as
  `cdrom0:\...;1` and through its own file list `\FLISTD.TXT` (strings `DVCI:`/`HTCI:` = CRI "CVFS" DVD/Host-image file system, `LoadFile`, `Root1st`, `RootReld`).

---------------------------------------------------------------------------------------------------

## 6. Observed compression and encryption classes (what can and cannot be analysed)

| Class | Files | How to read them |
|---|---|---|
| Plaintext | `SC3LOAD`, `ACLOAD`, `IOPRP214A`, `IOPRP301.246`, `title.txt`, `SC3MASTR.BIN`, `SC3AC12.BIN`, `flistd.txt`, BIOS | ELF/ROMDIR tools, disassembler |
| **NLZ** (Namco LZ, no cipher) | `SC3GAME`, `IRXPK246.301`, `CPUDATA.BIN` (30 chunks), also used by `boot.bin`'s `Expand*` [H] | `tools/nlz.py`; format below |
| **Partially encrypted** (MagicGate/KELF) | `boot.bin` first `0xa00` bytes (+ obfuscated islands) | not analysable without MagicGate keys; not attempted |
| **Stream-obfuscated** (loader's own 16-bit cipher, then NLZ) | `SC3AC10.BIN` (2 MB), and the 27-byte `SC3GAME.KEY` / `SC3AC11.BIN` | **`tools/sc3ac_crypt.py`** - fully offline, section 6.2 |
| Per-dongle opaque | `PS2AC01/02/03`, 32 bytes inside `boot.bin` | n/a |

**NLZ format [C]** (recovered from the disassembly of `SC3LOAD` function `0x010013a0`, then confirmed because three independent file types decode with *exact* consumption and
sane output). Stream = repeated `flag, tokens`: flag byte 0 ends the stream; otherwise bits 0..6 select 7 tokens (1 = literal byte, 0 = 2-byte big-endian reference
`v`: `distance = (v & 0x7ff) or 0x800`, `length = ((v >> 11) & 0x1f) or 0x20`, byte-wise copy), bit 7 is a sentinel. `SC3GAME` = `u32 load_address` + stream; `CPUDATA.BIN` =
`u32 30`, `u32 offsets[31]`, then 30 streams; `IRXPK246.301` = a single stream that expands to `{char name[16]; u32 size; pad to 0x40; ELF}` entries aligned to 0x40.

### 6.1 Statistical observations about `SC3AC10.BIN` (no key recovery attempted)

* **[C]** Whole-file byte distribution is near uniform (`chi2 = 348` on 255 d.o.f. - slightly high; min/max byte counts 7,887 / 8,525).
* **[C]** The byte-equality rate at distance `k` is 0.39 % (= 1/256) for essentially every `k`, **except `k = 28,392` and `k = 56,784`, where it is 1.47 %**
  (30,241 and 30,270 equal pairs vs ~8,157 expected). The 1.47 % figure equals the rate that the *compressed but unencrypted* `SC3GAME` shows at arbitrary distances (1.46-1.49 %).
  Lag test output: `SC3GAME  28391:1.473% 28392:1.479% 28393:1.463% 56784:1.491%` / `SC3AC10.BIN 28391:0.388% 28392:1.468% 28393:0.391% 56784:1.490%`.
* **[C]** The last ~400 KB (`>= 0x1a0000`) additionally contains 8-byte blocks that repeat (350 repeated aligned 8-byte blocks in the file, 0 in the first 0x1a0000 bytes).
* **Resolved (2026-10-16):** the cipher is a byte-wise XOR with the low byte of a 16-bit state machine; the state sequence of this file has an exact period of 28,392 - that is the observed lag. The repeated 8-byte
  blocks are runs of identical compressed bytes. Full description and the offline decryptor: section 6.2.
* `SC3GAME.KEY` XOR `SC3AC11.BIN` (both 27 bytes) is `5188d416bd55f581b649147e3d86c99e880288441ed07a857c1d00` - not constant/zero, so the two are not copies of one value (section 6.2: they are *different* timestamps).

### 6.2 `SC3AC10.BIN` decryption and the key check **[C]** (2026-10-16)

How it was found: the staging buffer `0x01100000` of the running loader still held the file *after* decryption (`u32 0x00100000` + an NLZ stream that decodes to exactly the B03 image) - a known-plaintext pair
(`ciphertext XOR plaintext` is periodic with period 28,392). Then `SC3LOAD` `0x01001d10` (the `FUN_01001d10(ctx, dst, src, size)` called from `0x01001690` with `ctx = 0x01021a70`) was read; it is a plain ELF and contains everything.

```
file    = payload[n] + trailer[11]            n = len(file) - 11
trailer = T0:u16le + tag[9]                    tag[i] = "VersionA"[i] ^ (u_i & 0xff); u_0 = T0; u_{i+1} = ror16(u_i, 5) * 5 + 1   (the 9th byte is not checked)
seed    = k0 ^ ror16(T0, 3)
payload[i] = file[i] ^ (s_i & 0xff);           s_0 = seed;           s_{i+1} = ror16(s_i, 1) * 5 + 1                              (16-bit arithmetic)
accept  = (k1 + sum(payload[i] * k2)) mod 65536 == seed   and the tag matches
```

Constants live in `SC3LOAD`'s `.data` (`0x01021a60` for the key files: `k0, k1, k2 = 0xeb7d, 0xa2f1, 7`; `0x01021a70` for the DVD executable: `0xebd7, 0xa21f, 13`; both followed by the string `VersionA`).
For `SC3AC10.BIN`: `T0 = 0xec0b`, seed `0x9656`. There is **no MagicGate, dongle or per-unit secret** in this layer, and the key files are not keys: decrypted with the first context they are **build timestamps** -
`SC3GAME.KEY` (dongle) = `20060322_180505` (A10), `SC3AC11.BIN` (DVD) = `20060406_180509` (B03). The check `FUN_01001460` decrypts both, `strcmp`s them (`0x010176c0`, an MMI-optimised string compare) and
returns "DVD newer": the DVD executable `SC3AC10.BIN` is started when the dongle has no key, or when the dongle's stamp is older than the DVD's; otherwise the dongle's `SC3GAME` runs [L: strcmp semantics, not executed].
Consequently the A10 dongle + B03 DVD pair of this project always runs **B03**.

`python3 -I tools/sc3ac_crypt.py image SC3AC10.BIN b03.img` writes the flat EE image (base `0x100000`, 4,082,296 bytes; `.text` identical to the live RAM of the running emulator, checksum and tag verified).

---------------------------------------------------------------------------------------------------

## 7. The dongle's memory card image, fully parsed (`tools/ps2mc.py`)

### 7.1 Layout (all three images share it)

```
$ python3 -I tools/ps2mc.py info soulclb3/sc31001-na-a.ic002
layout           : raw 512
version          : 1.2.0.0
page_len         : 512  pages/cluster: 2  pages/block: 16
clusters/card    : 8192  (8388608 bytes)
alloc_offset     : 41  alloc_end: 8135  (8136 allocatable clusters)
rootdir_cluster  : 0
backup blocks    : 0x3ff 0x3fe
ifc_list         : [8]  fat clusters: 32
bad blocks       : []
card_type/flags  : 0x2 0x2b
used FAT entries : 3761 of 8135 (3851264 bytes)
```

Superblock (page 0) **[C]** (raw bytes `00000000`: `Sony PS2 Memory Card Format 1.2.0.0`, then):

| Offset | Field | Value |
|---|---|---|
| `0x00` | magic | `"Sony PS2 Memory Card Format "` |
| `0x1c` | version | `1.2.0.0` |
| `0x28` | page_len / pages_per_cluster / pages_per_block / `0xff00` | `0x200` / 2 / `0x10` / `0xff00` |
| `0x30` | clusters_per_card | `0x2000` (8192) |
| `0x34` | alloc_offset | `0x29` (41 = cluster 8 IFC + 32 FAT clusters 9-40, so the data area starts at cluster 41) |
| `0x38` | alloc_end | `0x1fc7` (8135) |
| `0x3c` | rootdir_cluster | 0 |
| `0x40` / `0x44` | backup_block1/2 | `0x3ff` / `0x3fe` |
| `0x50` | ifc_list[0] | 8 |
| `0xd0` | bad_block_list | all `0xffffffff` (none) |
| `0x150` | card_type / card_flags | 2 / `0x2b` |

Indirect FAT cluster list (IFC) at cluster 8 -> 32 FAT clusters (9-40, 256 entries each) -> cluster chains (MSB of an entry = "in use"; `0xffffffff` = end of chain). Directory entries are the
standard 512-byte records (mode `0x8497` for every file = read/write/exec + file + `0x400` + exists). The root directory spans 8 clusters (2 entries per cluster, interleaved with file
data at clusters 0, 1, 133, 225, 228, 369, 2411, 2668 = the directory chain) and holds 16 entries: `.`, `..` and the 14 files below. Zero orphaned clusters; FAT identical in both dongles.

### 7.2 Directory tree (`tools/ps2mc.py ls`), identical content list in both dongles

| File | Size | First cluster | Created (SC31001 `soulclb3`) | Created (SC31002 `soulclb3a`) |
|---|---:|---:|---|---|
| `boot.bin` | 46,904 | 2 | 2006-03-01 09:28:52 | 2006-03-01 11:39:22 |
| `ACLOAD` | 86,561 | 48 | 2006-03-01 09:28:54 | 2006-03-01 11:39:24 |
| `IOPRP214A` | 91,265 | 134 | 2006-03-01 09:28:55 | 2006-03-01 11:39:25 |
| `title.txt` | 50 | 224 | 2006-03-01 09:28:57 | 2006-03-01 11:39:26 |
| `PS2AC02` | 4 | 226 | 2006-03-27 11:07:15 | 2006-04-03 14:05:45 |
| `PS2AC01` | 16 | 227 | 2006-03-27 11:08:11 | 2006-04-03 14:05:55 |
| `PS2AC03` | 22 | 229 | 2006-03-27 11:08:11 | 2006-04-03 14:05:56 |
| `SC3LOAD` | 142,328 | 230 | 2006-03-27 11:08:21 | 2006-04-03 14:06:06 |
| `SC3GAME` | 2,088,743 | 370 | 2006-03-27 11:08:23 | 2006-04-03 14:06:07 |
| `SC3GAME.KEY` | 27 | 2410 | 2006-03-27 11:08:36 | 2006-04-03 14:06:20 |
| `SC3MASTR.BIN` | 21 | 2412 | 2006-03-27 11:08:37 | 2006-04-03 14:06:21 |
| `IOPRP301.246` | 261,009 | 2413 | 2006-03-27 11:08:37 | 2006-04-03 14:06:22 |
| `IRXPK246.301` | 222,293 | 2669 | 2006-03-27 11:08:40 | 2006-04-03 14:06:24 |
| `CPUDATA.BIN` | 894,208 | 2887 | 2006-03-27 11:08:42 | 2006-04-03 14:06:26 |

Total file bytes 3,833,451 (3.66 MiB of the 8 MiB); the rest of the NAND is erased (`0xff`). Per-file SHA-1, entropy and identity flags: `docs/data/dongle_files.csv`.

```
python3 -I tools/ps2mc.py ls      IMAGE [--spare SPR]       # list
python3 -I tools/ps2mc.py extract IMAGE OUTDIR [--spare SPR]
python3 -I tools/ps2mc.py dump-fs IMAGE OUT                 # 8 MiB de-interleaved data area
python3 -I tools/ps2mc.py dump-spare IMAGE OUT [--spare SPR]
```
(`--spare` is only needed for the data-only `sc31001-na-a.ic002`.)

### 7.3 Spare area

The `_spr.ic002` file is the NAND **out-of-band bytes**: 16 per 512-byte page, 16384 pages = 262,144 bytes **[C]**. Erased pages carry `77 7f 7f` x4 + `00 00 00 00`
(= the PS2 card ECC of an all-`0xff` 128-byte chunk: three bytes for each of the four 128-byte chunks, 4 bytes zero); page 0: `07 34 4b 77 7f 7f 25 71 0e 77 7f 7f 00 00 00 00`.
The page-0 spare of `sc31002-na-a.ic002` equals the first 16 bytes of `sc31001-na-a_spr.ic002`, and the spare of the current `NM00031.ps2` equals `sc31001-na-a_spr.ic002`
byte for byte **[C]**. (I did not implement ECC verification - the 3-byte ECC algorithm is documented publicly but not needed here.)

### 7.4 Differences between `soulclb3` (SC31001-NA-A), `soulclb3a` (SC31002-NA-A) and PCSX2x6's `NM00031.ps2`

* `NM00031.ps2` == `soulclb3/sc31001-na-a.ic002` + `_spr`: **identical data (8,388,608 B) and spare** **[C]** (only the on-disk layout changed after the emulator rewrote the file).
* `soulclb3a` vs `soulclb3`: **25 data pages (of 16,384) and 18 spare pages differ** **[C]**. Pages: `82-86` (root directory clusters 0-1 and `boot.bin` cluster 2 -> timestamps and the
  32 header bytes `0x28-0x47`), `348-349, 532-540, 820-821, 4904-4905, 5418-5419, 16370-16374` (further directory clusters with timestamps; `534`=`PS2AC02`, `536`=`PS2AC01`, `540`=`PS2AC03`).
  Therefore the **only content differences** are:
  1. directory timestamps (SC31002 was created 2006-04-03, i.e. a later production batch; the `boot.bin`/`ACLOAD`/`IOPRP214A`/`title.txt` group is stamped 2006-03-01 on both, but at 09:28 vs 11:39),
  2. `boot.bin`: 32 bytes in the (encrypted) header, 3. `PS2AC01/02/03` contents (per-dongle: `PS2AC01` `6601050466020005 6101040e3f596c54` vs `... 610b01053f575751`;
     `PS2AC02` `1c637d16` vs `136b6307`; `PS2AC03` 22 bytes entirely different).
  Everything else - `SC3LOAD`, `SC3GAME` (sha1 `df45eb98e3...`), `SC3GAME.KEY`, `SC3MASTR.BIN` (`...MPR0-A10`), `IOPRP301.246`, `IRXPK246.301`, `CPUDATA.BIN`, `ACLOAD`, `IOPRP214A`, `title.txt` - is **bit-identical**.
  **[L]** Conclusion: the two ROM sets are two physical dongles (production units 31001 / 31002) of the **same software release A10**; "SC31002" labels a later unit/batch.
  The per-unit files (`PS2AC01` serial-like, `PS2AC02` area/region code, `PS2AC03`) and the MagicGate header bytes individualise them. This matches MAME's statement that discs and dongles are
  compatible in any combination.
* The DVD is the same (`sc31001-na-dvd0-b`) for both sets in MAME.

---------------------------------------------------------------------------------------------------

## 8. PCSX2x6's stand-in for `boot.bin`: `proverb.elf`

(Detailed header analysis is in doc 02 section 2.) **[C]** Evidence that `proverb.elf` is a clear-text replacement for the encrypted `boot.bin` stage:
it is an EE ELF whose payload (LZMA, props `5D`, ~13.6 KB -> 47,665 B, `tools/proverb_unpack.py`) contains the strings `mc0:SC3LOAD`, `DANGLE`, `rom0:SIO2MAN`, `rom0:MCMAN`, `rom0:SYSCLIB`,
`img0:`, `img1:`, `rom0:UDNL`, two embedded IOP images (one `ROMDIR` with a `FILEIO` replacement for `host:`, comment `20251013,conffile,ioprp.img,@28ccb20e60cb//project`),
the banner `$Proverb v1.0.3, comm:12cea94`, and a GCC 3.2.3-built EE ELF (entry `0x000900d8`) - i.e. it authenticates nothing; it just reboots the IOP and executes `mc0:SC3LOAD DANGLE`.
Build date marker `20251013` shows it is a **2025** artefact. Everything after it - `SC3LOAD`, IOP modules, game selection - is the original code from the dongle.
This also means that under PCSX2x6 the dongle's `SC3GAME.KEY`/DVD check still runs; whether PCSX2x6 passes it so that `SC3AC10.BIN` (B03) is used or fails over to `SC3GAME` (A10) is
**answered [L]: the running code is not A10** (live RAM comparison, doc 02 section 6.6), so the DVD build B03 is used.

Observed in the user's `emulog.txt` **[C]**: after `ELF ... proverb.elf ... is executing` the log shows, within ~5 s, `eeloadHook: EELOAD was called with 3 arguments ... 'rom0:OSDSYS' 'BootBrowser'`
followed by `cdvdLoadElf(): Unknown device in ELF path 'rom0:OSDSYS'` / `Failed to read ELF being loaded` and then GS/VSync (`Mode Changed to NTSC`) messages; this repeats in every run (3 runs, 131-874 s of play
time). `sram.bin` stayed all-zero. So it is **not clear from the log whether the game ever reached its own main loop** [H: the EELOAD line is the BIOS soft-reset path after the IOP reboot; verify visually].

---------------------------------------------------------------------------------------------------

## 9. Open questions

1. Exact structure of the protected region of `boot.bin` (KELF block table location, which blocks are encrypted, what the obfuscated islands in `.data` are). Needs the public MagicGate/KELF
   format notes; the key-dependent part is out of scope.
2. ~~Semantics of `SC3GAME.KEY` / `SC3AC11.BIN`~~ - build timestamps compared by `0x01001460` (section 6.2); PCSX2x6 runs B03 (doc 02 section 6.6).
3. Why `SC3AC10.BIN` shows period-28,392 structure (section 6.1) and what `PS2AC03` (22 B) is for.
4. What `ACLOAD`/`IOPRP214A` are actually fed to (only `boot.bin` can tell).
5. ~~Whether B03 differs materially from A10~~ - answered in `10-b03-differences.md` (statically decrypted B03 image compared function by function).

## 10. Sources

* arcade-projects.com thread "Namco System 246 emulation on PCSX2" (post 264138): dongle = MagicGate memory card in slot 1, BIOS loads `mc0:boot.bin`, KELF header, Tekken 4 chain `TC4LOAD`/`DANGLE`/`TC4GAME`.
  https://www.arcade-projects.com/threads/namco-system-246-emulation-on-pcsx2.16482/post-264138
* MAME `namcops2.cpp` (security cart in the memory-card slot; `key` regions): https://github.com/mamedev/mame/blob/master/src/mame/namco/namcops2.cpp
* PS2 memory card format (Sony "Memory Card Format 1.2.0.0", as implemented by `mymc`/PCSX2) - superblock/IFC/FAT/directory entry layouts used by `tools/ps2mc.py`.
* Ghidra "Emotion Engine: Reloaded" README (savestate import, zstd note) - see doc 02.
