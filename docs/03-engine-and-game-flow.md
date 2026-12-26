# 03 - Engine structure and game flow (EE executable, build A10)

Static analysis of `sc3game_dec.bin` (A10, load address `0x00100000`). Tooling and reproduction: Ghidra 12.1.4 headless project built by
`SCRATCH/work_engine/ghidra_scripts/SC3Setup.java` (code/data/bss blocks, `gp = 0x4ecef0`), 9,047 functions found; helper scripts `tools/ee_*.py`.
Function names are our own (`sc3_*`), listed with confidence in `docs/data/ee_symbols_engine.csv`. Evidence tags: **[C]** confirmed (code read + data), **[L]** likely, **[H]** hypothesis.
The fighting core (input, move VM, hit detection, damage, AI) is in `06-combat-logic.md` / `07-fighter-state-and-move-system.md` (other agent); content tables are in `04-content-tables.md`; rendering/audio/UI in `05-rendering-audio-ui.md`.

---------------------------------------------------------------------------------------------------

## 1. Program structure

### 1.1 Startup chain [C]

```
0x100000 crt0 (clear GPR/FPR upper bits, clear .bss 0x4e5080-0x55c390, SetupThread(gp=0x4ecef0, stack 0x01fdff00, 128 KiB), SetupHeap(0x55c390, -1))
   -> jal 0x322ea8  sc3_libkernl_preinit     Sony libkernl/libc glue: 2 semaphores "SceKernelLibc"/"SceKernelLibcEh", kernel syscall patches
                                                (RFU116_SetSyscall tables at 0x48dde0/0x48ed20/0x48e598/0x48ed90: timer/TLB replacement code copied to 0x80074000-0x80076000),
                                                0x323440 libc timer (INTC 0xb = TIMER2 handler 0x323b58), 0x31a7a8 creates "SceKerneltopThread" (priority 1)
   -> jal 0x31a020 FlushCache(0); static constructors; crt0 `ei`
   -> main(argc, argv) = 0x1922e0 sc3_main   (argc = word at 0x4e5180, argv = 0x4e5184)
```

`0x100250` (reported in doc 02 as "main-thread root") is only a 1-instruction syscall stub (`syscall 0x23`) and **not** the main entry [C].

`sc3_main` (`0x1922e0`) [C]:
```c
sc3_libc_init();                       // 0x36ad78 one-shot
sc3_main_pre_init(argc, argv);         // 0x192360: DAT_00419d7c = 0 (language), DAT_0039bfa4 = 0, build dev-host path table (0x152ea8: host0:~/sc3ac/product or cdrom0:/irx/ ...)
if (sc3_system_init()) {               // 0x12d1d8  (returns 0 on failure)
    sc3_main_post_init(argc, argv);    // 0x192398 (empty in A10)
    while (sc3_frame() == 1)           // 0x12db20  one iteration = one video frame: tasks, display list build, GS kick, flip, wait
        sc3_sound_frame();             // 0x279cf8  sound-engine per-iteration update (volume fades etc.)
}
return 0;
```

The **language word** `DAT_00419d7c` (B03 0x41977c, an s16) has no other writer in B03 (all references of the image; no pointer to it
in the data) [C code, 2026-11-21], so the arcade always runs language 0.  Its readers: the motion scripts' query 27 (language != 0: the
a3 scenes' choice of a fade-in, `formats/motion-commands.md` 4 "misc") and query 0x43 (language == v, which no script calls),
`FUN_00199f28` (language 0 turns the value 2 it stores in `DAT_0041a730` into 1) and six functions that pass `9 + language` as the first
argument of a loader (B03 `FUN_00174c00`, `FUN_00201ba8`, `FUN_002b3748`, `FUN_002bb0a0`, `FUN_002bbe48`, `FUN_002c26d8`).  That
argument selects no resource [C code + disassembly, 2026-11-22; corrected: earlier "what resource 9 is: not read"]: it is the request's
channel label (section 4), which only names the loader task (the first `%c` of `LL%c%c:%03d`: `9`) and enters the handle's check nibble
(`FUN_0014faf8`), while the read takes the archive and slot from the next arguments.  The loads: the name entry's `NameEntr` task
(`FUN_002b3748` through `FUN_00205d20`) a2 slot 0x1e (0030, the stone-wall screen), a `RankMana` child (`FUN_002bb0a0`) a2 slot 0, a
`ResuMana` child (`FUN_002bbe48`) a2 slot 0x15c + the roster index of the human's fighter (0348 .. 0374, the parchment illustrations; 10
for an id off the roster), the init of a task kind no code creates (`FUN_002c26d8`, vtable B03 0x4b6ef0) a2 slot 0x15b (0347), and the
start-up's `InitOLK` task (`FUN_00201ba8` -> `FUN_00152a90`) the `root.olk` directory, keeping the label at its `+0x78`, which nothing
reads.  `FUN_00174c00` (at the attract / game resets `FUN_001923a0`, `FUN_00192590`, `FUN_00199cb8`) hands it (or 0 when `DAT_003dce38` is
set) to the setters of the 24 channel words 0x3dce3c .. 0x3dce9c, but the setter `FUN_00174db8` is three instructions that store 0 to
both halfwords and drop the value, so every channel word is 0.

### 1.2 `sc3_system_init` (`0x12d1d8`) [C structure, L details]

In order: `0x14f2e8` IOP/GS bring-up (IOP reboot with `IOPRP301.246`, load the 22 IRX modules (1.5), SIF init, `GS_PMODE` and the ten DMA channel pointers via `0x3610c8(n)`, VIF/VU setup); `0x12d180` (reset of the frame state);
allocate **0x321a0 bytes** frame/view context (`DAT_00398a10`) and the main **task manager** (`FUN_00129438(buf, 0, 0x200)` -> `DAT_00398a0c`, mirrored in scratchpad `0x70000034`); `FUN_0012af18/0012b070` display environment; camera/view contexts
(`DAT_003941b0` camera object, `DAT_003941b4` display-mode object); `FUN_0012cbd8` GS framebuffer set-up (`0x6c00`, `0x7200` = FBP words for the two frame buffers); sound (`FUN_001505f8`: libsd/`nuSound`,
`FUN_002795d8` sound engine init) ; **file system** (`0x150670`, section 4); coin/JVS layer (`FUN_00202d00`); **frame-timing calibration**: it enables TIMER0 (INTC 9, handler `0x12d140`, `REG_RCNT0_MODE = 0x82`) and counts timer ticks across 256 vertical blanks
(`REG_RCNT3_COUNT` = hblank counter) to derive `DAT_0039bfcc` (ticks per field).

Frame rate constants set there (`DAT_00399558 == 1` = 50 Hz PAL, else NTSC; display-mode byte `DAT_003941b4[0x75] == 2` = interlaced frame mode):

| | NTSC (default for the arcade) | PAL (`DAT_00399558 == 1`) |
|---|---|---|
| refresh `DAT_00399578` | **59.94** | 50.0 |
| frame time `DAT_0039956c` | 0.01668335 s | 0.02 s |
| lines | `DAT_00399584` = 0x20d (525), visible `DAT_00399582` = 0x1e0 (480) | 0x271 (625) |
| "vsync per second" byte `DAT_0039955f` | 0x3c (60) | 0x32 (50) |

So the game logic runs **one step per video field/frame at 59.94 Hz (all frame counts in the data are 1/60 s)** [C]. `DAT_00399560` is a vsync-per-update divisor (1 = 60 updates/s; the code supports 2 = 30 Hz updates, used when `DAT_0039bfa8 == 1`).
The frame function waits with the TIMER0/HBLANK counter until the target hblank count, then flips the display (`REG_GS_CSR = 0x100` clears the vsync flag; `FUN_00361958` = `sceGsSyncV`-like). Frame interlace/field toggling uses `DAT_003995ab`.

### 1.3 Threads, interrupts, DMA [C/L]

* Only **one game thread** (the crt0 main thread, 128 KiB stack at `0x01fbff00-0x01fdff00`). Additional threads are created by libraries: `SceKerneltopThread` (`0x31a7a8`, kernel helper thread, priority 1), the CRI ADXT/ADXPS2 threads and the SIF/libpad RPC helpers. The game itself uses **no preemptive threads** - all game logic is a cooperative task tree (section 2).
* INTC handlers (`AddIntcHandler`): cause **2** (VBLANK start) handler `0x150648` -> `FUN_00332a00(0); EI` (CRI/ADX vsync service; registered in the file-system init `0x150670`), cause **9** (TIMER0) handler `0x12d140`, cause **0xb** (TIMER2) libc timer `0x323b58`.
* DMA: the frame function programs VIF1/GIF paths directly (`REG_VIF0_ERR/VIF1_ERR = 7`), scratchpad `0x70000000` holds the **DMA packet cursor and per-frame globals**: `0x70000000` packet write pointer, `0x70000020+4` **current task pointer**, `0x70000028/0x30/0x38` task-list cursor, `0x70000034` task manager, `0x70000040` constant 0x50.

### 1.4 IOP modules [C]

IOP image `IOPRP301.246` from `mc0:` (the dongle; `0x153088`), then the module pack `IRXPK246.301` (NLZ-compressed, `0x153150`, loader `0x153518 read_nlzpackfile` / `0x153728 load module from pack`) with the table at **`0x39ec98`** (12-byte rows `{name, args, arglen}`) loaded in this order:

`sio2man, accore, fpgajvld, acjv, acram, acsram, acmem, acmeme "-p10", actimer, acata, accdvd, accdvde "-p13", acuart, mcman, padman, libsd, sdrdrv, mcserv, daemonmain, setrtc, nuSound, cri_adxi "thpri=39_spucore=2"`

(`ioprp250.img` = older IOP image variant also supported, `250/` vs `300/` directories; `rom0:SIO2MAN / MCMAN / MCMANO` are the fallback BIOS modules used while rebooting.) Development builds can load the same modules from
`host0:~/sc3ac/product/.../irx/` (format `%s%s%s/irx/%s`).

### 1.5 Memory map and allocators [C]

* Program image `0x100000-0x4e5078`, `.bss` to `0x55c390`, heap from `0x55c390` (`SetupHeap`), stack `0x01fdff00` top, scratchpad `0x70000000`.
* `FUN_001a4d38` allocates **one 23.7 MB arena** (`FUN_00148228(0x16b2800)` = `sc3_malloc`, allocator object at `0x39bf60`/`FUN_0014f628`), aligns it to 0x800 and stores the base in `DAT_00422384`.
  `DAT_0041ad94 = 0x92df00 - base` is kept as the size figure of the first pool.
* `FUN_001a4ec8(profile)` = **`sc3_mem_profile_select`**: carves that arena into **named pools** (`FUN_001a4e38(pool, name, address, size)`; each pool has `NO_DATA`/size/start/cursor, `FUN_001a4eb0` resets the cursor). Profiles used (pool names are real strings at `0x4c2070-0x4c2158`):

| profile | used by | pools (name @ arena offset, size) |
|---|---|---|
| 0 | boot/system | SYSTEM_DATA +0, 0x32000; COMMON MOTION +0x32000, 0x290000; TEXT_DATA +0x2c2000, 0x41800; REG_PIC +0x303800, 0x46800; MODE DATA +0x34a000, 0x1000; INIT VAR +0x1570000, 0x119000 |
| 1 | menus / attract | NORMAL_DATA +0x34b000, 0x1060000; CROSSFADE +0x1570000, 0x119000; READ_TEMP +0x13ab000, 0x1c5000; plus small pools |
| 4 | **battle** (scenes 0xb/8) | MODE DATA; **two player pools** HITBONE 0x14800 each, MODEL 0x232000 each (+0x502000 / +0xa63000), MOTION 0x32f000 each (+0x734000 / +0xc95000); EFFECT +0x34b000, 0x18e000; STAGE +0xfc4000, 0x410000; READ TEMP +0x13d4000, 0x1c5000; CROSSFADE |
| 5 | story/ending style (NORMAL(ENDING)) | 4 x MODEL 0x254300 (+0x76cc00 ...), NORMAL(ENDING) 0x253c00, EFFECT, STAGE 0x410000, EVENTWORK 0x40000 |
| 8 | event/ending | MODEL 0xbb5000, NORMAL DATA 0x320000, STAGE 0x1c2000 |
| 9, 10 | VS/legend variants | MODEL 0x232000 x2, MOTION 0x32f000 / 0x5bf000, STAGE 0x200000 / 0x180000 |

The **per-player data blocks** are 0x1e180 bytes at `0x3dd980` and `0x3fbb00` (pointers in `DAT_0041b310/0x41b314`), see the combat docs.

**B03 at run time** (three PCSX2x6 savestates: attract bout, menus, a game over) **[C values, L free]**: the arena base
(`DAT_00422384`, B03 `0x421d84`) is `0x7d6800`, so the arena ends at `0x1e89000`. Other heap blocks follow up to about
`0x1ef8000`. From there to the main stack's bottom (`0x1fbff00`) the RAM is zero in all three states except a few pages
(`0x1f3a000`, `0x1f3e000-0x1f50000`, `0x1f5c000`, `0x1f64000`, `0x1f8e000`); the largest zero run is `0x1ef8000-0x1f3a000` (264 KiB).
That run is not free in every flow: a Standard and a training session with a capture hook at `0x1f05000` died on its overwritten
code (2026-12-23) [C live; the writer is not known]. The hooks (`tools/pad_script.py`) use `0xb0000..0xf6000`, below the game's image at
`0x100000`: `0xac000..0x100000` is zero in the 61 save states checked, and attract, Standard and training sessions ran with the hook
there [C live]. PCSX2x6 saves 128 MiB
of EE RAM; above 32 MiB it is zero except the last page (`0x7fff000`, GIF-like packets), so the game does not use it, but
whether the emulator maps it for the EE is not checked.

---------------------------------------------------------------------------------------------------

## 2. Task system and scenes [C]

### 2.1 Tasks

Everything (loaders, HUD elements, effects, fighters, stage, cameras) is a **task object** in a priority-sorted tree/list owned by the task manager (`DAT_00398a0c`, scratchpad `0x70000034`):

* `FUN_00128bb0(parent, flags, priority, name, a, b, c)` = **`sc3_task_create`**; `name` is a short debug string (`"CHRSLJOB"`, `"STG_MDL"`, `"MODESELECT"`, `"EventCtrl"`, `"ScriptManage"`, `"RankMana"`, `"ResuMana"`, `"NameEntr"`, `"LoadFile"`...). It links the node (flags `+0x0c` u16, priority `+0x20`, parent `+0x08`, depth `+0x0f`, state `+0x0e`: 1 = new, 2 = init, 3 = run, 4 = kill; object vtable pointer in `+0x4c`, the last three arguments are the init/update/exit functions for function-style tasks).
* `FUN_00128500(manager)` = **`sc3_task_run`**: walks the list once per view/pass, executes `vtable[+0xc]` (init), `[+0x10]` (update), handles pause/priority bits (`flags & 0x400/0x800/0x1000/0x4000/0x8000`), kill requests (`state 4` -> `FUN_00129310`). The current node is published in scratchpad `0x70000020+4` and read by almost every update function as `DAT_70000020._4_4_`.
* Rendering tasks add their draw commands to the GS packet buffer while running, so **one pass of the task tree = logic + display-list generation for that frame** (`sc3_frame` runs the tree for each of up to 5 view contexts, `DAT_00399553 < 5`).

### 2.2 Scene manager (game flow state machine) [C]

A **scene** is a task with init / update / exit functions plus an id. The scene table is at **`0x41b5b8`**, 16-byte rows `{u32 id, init, update, exit}`, **23 rows** (no `-1` terminator: it is followed by the text bank at `0x41b728`).
API (all [C]): `FUN_00199e40(id, delay)` = **`sc3_scene_goto`** (store next id in `DAT_0041ad0c`, fade/delay `delay` frames then terminate the current scene task, which makes the manager start the next one),
`FUN_00199e70(id, delay)` = `sc3_scene_start` (immediate: remembers previous scene `DAT_0041ad10`, sets current `DAT_0041ad08 = id`, looks the row up with `0x19ae78` and creates the scene task with `FUN_00129338`).
`DAT_0041ad08` = **current scene id** (used everywhere, e.g. HUD switch in `0x19d990`), `DAT_0041ad10` = previous scene id.

Scene table (init/update/exit addresses; role derived from strings, loaded files and transitions; **roles are [L] unless stated**):

| id | init / update / exit | role | evidence / next scene(s) |
|---:|---|---|---|
| 0x01 | 19af68 / 19afa0 / 19b1a0 | **boot loader**: select text bank by language (`DAT_0055bd55`: 0 ja, 1 en), load font + language files from a2 (`cdata` slots 17/18 + 9-15), memory profile setup, start sound | -> 0x02 [C] |
| 0x02 | 19b1c0 / 19b278 / 19b270 | **system setup screen** ("SETUP %3d STATUS(%d)", "TTL: SOULCALIBUR III", "S/N: %s"): waits ~180 frames for IOP/JVS/dongle, loads a2 slot 6 | -> 0x31 (clock error), 0x32 (battery error), else 0x1d |
| 0x0d | 19b618 / 19b720 / 19b718 | **NAMCO logo** (a2 slot 0x30 = `namco` logo, 240 frames; its lines and the narrator's line: "The logos and the title" below) | -> 0x1d (goto delay 0x1e, `05` 3.3) [C] |
| 0x34 | 19b908 / 19b918 / 19b910 | "Produced by NAMCO" card (240 frames) | -> 0x24 |
| 0x1d | 19ca28 / 19cac8 / 19cbb0 | **CRI ADX logo** (a2 slot 0x2e = 46, 181 frames: the goto once its frame is past 0xb4) | -> 0x24 (goto delay 0x3c) [C] |
| 0x24 | 19c8a8 / 19c938 / 19ca20 | **Project Soul logo** (a2 slot 0x60 = 96, 180 frames) | -> 0x06 (goto delay 0x1e) [C] |
| 0x35 | 19ccf0 / 19cd10 / 19cd78 | generic 100-frame delay scene; target in `DAT_0041ad84` (set by `FUN_0019ccc0`) | -> arbitrary |
| 0x31 | 19cd80 / 19ce08 / 19cf38 | **"CLOCK ERROR / PRESS START"** (RTC not set; text 140) | -> 6 / 0x1d |
| 0x32 | 19cf40 / 19cf98 / 19d120 | **"BATTERY ERROR / PRESS START"** (text 141/142) | -> 6 / 0x1d |
| 0x06 | 19bad0 / 19bb20 / 19bf20 | **Title / attract master** screen (stage 50 = a4/0778, whose models are the logo, under a fixed FreeCamera; "©1995 1998 2002 2003 2005 NAMCO LTD.,ALL RIGHTS RESERVED." (the string 0x4c0b70 [B03], the sign a backslash in the system font), the namco logo of the system font, the credit overlay; 660-frame timer after which the attract bout starts; "The logos and the title" below) [corrected 2026-11-24: earlier "scrolling title"] | -> scene 8 with the attract bout (mode 9, B03 `FUN_0019d150`, 2.4) [C; corrected 2026-11-22: earlier -> 0x0a], coin -> 0x0e / 0x07 |
| 0x0a | 19b9e8 / 19ba90 / 19bab0 | **attract ranking screen** (memory profile 4, the stage `DAT_00419c88` as background, update B03 `FUN_00285be8`, exit `FUN_002864e8`): one of six ranking tables a pass, 2.4 [C code; corrected 2026-11-22: earlier "attract demo battle sequence"] | -> 0x0d [C] |
| 0x0e | 19cbb8 / 19cc00 / 19cc98 | **player-join/"press start" detection**: after 30 frames checks start button (`FUN_0019f5d0`) -> 0x10 (or starts game via `0x19d720` in mode 0x11) | -> 0x10 |
| 0x10 | 19bf80 / 19c150 / 19c858 | **password / barcode screen** ("Passwd" task, Legend-mode register/load), also the generic "back to menu" hub | -> 0x0a |
| 0x07 | 2942b0 / 294358 / 2943b0 | **MODE SELECT** (task `MODESELECT`: STANDARD / TRAINING / LEGEND / VERSUS menu; memory profile 4) | -> 0x0b |
| 0x0b | 265620 / 265c20 / 266178 | **battle loader**: tasks `CHRSLJOB` (loads both fighters: a1 command/AI data, a5 model/motion/voice, see 04) and two `STG_MDL` tasks (the select's 3D background, the a2 slot `0x26+n`'s `STGMDL` under its `STGLGT` lights, and the arena's a4 `STAGE VMD` once the stage is picked: 04 2.2.2 "The 3D background") [corrected: earlier "stage a4 + a2 stage-environment"]; loads a2 slot `0x26+n`; when ready -> 0x08 | -> 0x08 (`FUN_00199e70(8,0)`), abort -> 0x07 (or 0x29 in mode 0x18) |
| 0x08 | 1a7138 / 1a73b8 / 1a7360 | **battle** (round loop): HUD tasks `Point`, `Frame`, `Timer`, `Trophy`, `Karman`, `STAGE LIGHT`, per-frame fighter/hit/camera tasks (`FUN_001a7e30`, `FUN_001a8898`, `FUN_001a9110`) | -> 0x0b (next battle), 0x10 (game over, phase 9), 0x2f / 0x36 (Standard ending, training and Legend end), 0x0a (end of the attract bout), 0x07 (versus) [C, 2.6; corrected 2026-11-22: earlier "0x07 / 0x0d (continue / game over)"] |
| 0x36 | 30a868 / 30a9b8 / 30aa68 | **result / ranking manager** (task `ResuMana`; also `RankMana`, `NameEntr` = NAME ENTRY, result bonuses, Soul Points, level up; B03 0x30a2a8: kind 0 Standard with `RankStan`, 1 training with `RankTrai`, 2 Legend with `RankKarm`, 2.6) | -> 0x10 [C for the exit edge at 0x30aa68] |
| 0x11 | 201b90 / 201b98 / 201bb8 | trivial return-to-title helper (`0x201bc0` -> goto 0x11 after resetting the mode block) | -> 0x06 |
| 0x25 | 1d42f0 / 1d4318 / 1d4560 | **DIGEST MODE** demo overlay ("D I G E S T   M O D E" text) | -> any |
| 0x2f | 1fffe8 / 200200 / 200360 | **staff roll / event end** (loads a2 slot 303 = credits script, 304 = logos (the startup logos' sheet), 305 .. 316 the roll's pictures; 2.4.1 "The staff roll") | called from the `EventCtrl` task (0x28e530); -> 0x36 in mode 1, 0x2e in mode 0xf, else 0x10 (B03 `FUN_00200338`; start skips it, the button `0x40` in mode 0) [C] |
| 0x14, 0x21, 0x23 | 19bf48.., 19c860.., 19af38.. | empty placeholder scenes (stubs) | - |

Ids that are **referenced by `sc3_scene_goto/start` but have no row** in the A10 table: 0x15, 0x16 (`0x1ad448`, `0x265c20` in mode 0x16), 0x29 (battle end in mode 0x18), 0x2d, 0x2e (`0x200820`), 0x30 (battle in mode 0x14): they belong to console-only modes (story, Chronicles, event/"mission" scenes) whose code is still linked but
which cannot be reached in the arcade configuration [L].

### 2.3 Game mode variable [C]

`DAT_00419d1e` = **current game mode**, set by `FUN_0019f678(mode, param)` (`sc3_set_game_mode`, which also resets the match globals, HUD blocks and starts mode-specific init: `0x1a` -> `FUN_002f9c50`, `0x1b` -> `FUN_002fe588`).
The mode-select screen (scene 7, task `MODESELECT`, update `FUN_00293be8`) stores **three items** in a table at `0x468cc0` (`{mode id}` at +0, description text id at +0x10):

| menu position (x = 156 + 164*n px) | mode id | description text (text id -> 1-based string) | meaning |
|---:|---:|---|---|
| 0 (left) | **0x1b** | `0x6000006` = "Fight through 8 battles ... Legend Character" | **LEGEND MODE** (HUD `BATTLE %d`, `FINAL BATTLE`, `VS LEGEND!!`, Soul Points, level up) |
| 1 (centre, default highlight) | **0x01** | `0x6000004` = "Fight through all 9 stages as quickly as possible" | **STANDARD MODE** (HUD `STAGE %d <stage name>` / `FINAL STAGE`) |
| 2 (right) | **0x1a** | `0x6000005` = "Practice under various conditions for %d seconds" (formatted with the operator training time `DAT_0055bd5e`) | **TRAINING MODE** (HUD `SET MOVEMENT`, `START BUTTON + lever` opponent control, CPU EASY/NORMAL/HARD/STAND/RANDOM GUARD) |

Left/right (`0x800`/`0x400` pad bits) moves the highlight (wrapping 0..2); a start/button press (`pad & 0x3a0`) after 30 frames commits: `DAT_00419d1e = table[sel]`, `FUN_0019f678(mode, 0)`, then `FUN_0019d720(2, player)` starts the first battle (scene 0xb). A second player pressing start during a game triggers `FUN_002941c0` (scene 7 helper at +0x77 frames): `mode = 0x0d` (**VERSUS**), both fighter blocks reset, `FUN_0019d720(2, -1)`.
Attract modes **[C]**: **9** = the attract demo bout (every second one; the others are B03 `FUN_0019ef88`'s rotation, 2.4.1) (`FUN_0019f0a0`: P1 = FUN_002ffd60's pick, P2 = a random other fighter
(`27 x` a float draw, until FUN_001e7528 accepts it), costume `DAT_0041a7bc % count`, `FUN_001b16c0(2, 1, 9, ...)`, scene 8;
FUN_001b16c0 stores the sub-mode 2 in `DAT_00419d1c`, the fighter ids in `fighter+0x2320` (`0x3dfca0` / `0x3fde20`) and in the
mode block `0x5237e4..0x5237f0` (P1 id, costume, -, P2 id, costume, -, stage), and for mode 9 the bytes `+0x22c6` := 1 / 2;
the bout itself is directed by FUN_001a7538, `09` 9.1), **10** = a
**demonstration** of one fighter (`FUN_0019f238` = B03 0x19f278: fighter from the rotation table `0x422098[DAT_0041a7c4]`, costume
`DAT_0041a7c8 %` count, `FUN_001b16c0(5, 1, 10, ...)`, scene 8; the `EnbuWind` task blows gusts from its weapon swings, `formats/model.md`
5.6), **dead code in the arcade** (the console's attract plays it, "The demonstration on the console" below) [C code + capture,
2026-11-21; corrected: earlier "the attract demonstration"]: `FUN_0019f238` has no
caller and no pointer to it (B03 all-refs), and a 25-minute PINE watch of the attract saw only the modes 1 and 9 (B03 from boot,
2026-11-21: the mode `DAT_00419d1e`, the stage words `DAT_00419c88` / `0x419c8c` / `0x419c90` and the pool `*0x41b21c` with its first
0x1000 bytes, all 85 records, read every 50 ms for 1500 s: modes 0, 1 and 9 only, mode 1 running the intro on stage 50 and mode 9 the
bouts on the stages 2, 4, 9, 20, 21, 24 and 25; the pool pointer was set to a heap block whose bytes stayed zero).  Its
**per-fighter record** is 40 bytes at `id x 40` in the `MODE DATA` pool `*0x41b21c` (`FUN_001d4568`; id 0x38 reads 0xe's, and an entry
whose `+0` is 0 or whose fighter `FUN_001e7528(id, 3, 1)` rejects falls back to entry 0) [C code]: `+0` the length in frames
(`FUN_001d4780`: `DAT_00419d30` = `+0` / dt, the frame step `DAT_00398f70` = 1.0: Zasalamel's 1660 run 27.7 s on the console) [C
code + capture; corrected: earlier "in seconds"], `+4` the stage (`FUN_001d4620`; -1: the fighter's home stage as mode 10 gives it), `+8` the
BGM (`FUN_001d4688`: -2 the stage's track, -1 a fade-out over 30 frames, else that track; volume 0.42), `+0xc` 1 where the fighter has a
demonstration, `+0x10 / +0x14 / +0x18` the place x, z and the facing (turns) mode 10 stands the fighter at (`FUN_001e3818`, after the
camera director's mode 0x11) [C capture: every demonstration's first frame; corrected: earlier "the motion it starts"] and `+0x1c / +0x20 /
+0x24` mode 0x10's (`FUN_001d4808`).  The battle phase 0x14 (`FUN_001ab390`, `06` 1) reads it for the battle kind 5 (P1) and kind 0 (the human player's fighter
`DAT_00419dd0`, `FUN_001af6c8`) [C code]; no arcade bout reaches phase 0x14: B03's battle start has no branch on the mode and sends
every kind-0 / 5 bout to phase 6, where the console's `FUN_001a4bb0` sends mode 10 to 0x14 [C code; corrected: earlier open].
The table itself is on the arcade DVD: a2/0534 (1600 bytes, 40 records; record 0's length 10000) is byte for byte the console's
a2/0531, whose bytes the console's pool holds while its attract plays the demonstrations [C data + capture
`console_enbu_2.json`]; no arcade code loads it (the 37 calls of `sc3_load_olk_slot` below) [C code].  The pool's only writer, `FUN_00193738` (from `FUN_00193c28`,
which runs only when the pool's word 0x41d is set), loads a console mission's scenario container into it, so in the arcade the pool and
every record stay zero [C code + capture].  The container lies at the `READ_TEMP` pool's cursor (B03 `0x41ab40`, field +0x28 of the
pool 0x41ab18): its chunk 0 (debug label シナリオデータ, "scenario data") goes to the pool's start, the chunk `0x4c0710[language]`
(2, 3, 3, 6, 4, 7, 5, 8, 3; テキストデータ, "text data") after it, registered as text bank 0xd [C code, B03, 2026-12-08].  No arcade
code puts a file there: of the 37 calls of `sc3_load_olk_slot` the a3 ones load at the pool's start (phase 0x17's at the cursor of
`NORMAL_DATA`, B03 0x41a7c0), the others into their own pools, and the two generic load tasks (`FUN_001a62a8`, `FUN_00278b60`) serve the fighters' files and the sound banks [C code]; no
a1 / a2 container has its layout (chunk 0 and the language chunks filled) [L: a structural search], so the scenario data are not on
the arcade DVD [L].  The a3 scenes such a scenario plays are there, the martial-arts demos among them (`formats/a3-scene-package.md`
3.3 "The martial-arts demos": 0xa1, Kilik vs Xianghua).  **0x10 is never stored** by the A10 code (all 15 stores of `DAT_00419d1e` read: constants 1, 9,
10 (the dead starter above and `FUN_001d4620`'s store and restore), 0xd, the mode-select items 0x1b / 1 / 0x1a and copies of the previous
mode `DAT_00419e4c`), so code that tests for 0x10 is dead in this build.

**The demonstration on the console** [C code, SLUS_212.16 of the "Deluxe" image (`../formats/a3-scene-package.md` 3.3); C capture
`work/captures/console_enbu_2.json`, 2026-12-10: `tools/console_capture.py patch --step2` (the step chooser `FUN_0019a5a0` returns 2,
nothing else changed) and `demo`, 23 demonstrations and 8 exhibitions].  The console's attract (`FUN_0019a5b8`, after each pass of its title)
cycles `DAT_004ee01c % 3`: 0 the scene 0x1e, the console's movie player (its scene table at 0x4ee7d8 gives 0x1e and 0xc the same
functions `FUN_00199260` / `FUN_00199368` / `FUN_001994d8`; in 0x1e it plays movie 4 of `movie.afs` and goes to scene 0x31 after it),
which the arcade cannot play: its DVD has no `movie.afs` (`SC3AC10.BIN`, `root.olk`, `bgm.afs`, `voice.afs` only); 1 a bout
(`FUN_0019c2f0(0)`: game mode 0xd, battle kind 1, the rotation fighter `DAT_004ed998` of 27 against a random other, costumes the
rotation's laps; then the rotation steps `(rand & 0xf) - 1` times, as after the exhibition); 2 **step 2**, which plays by its index `DAT_004ed9a0` either the exhibition (index 0: `FUN_0019c2f0(1)`, game
mode 0x13, battle kind 1, Kilik 12 vs Xianghua 13 in the costumes `DAT_004ed99c` (the rotation's laps) % their counts, the a3 scene 0xa1
in `DAT_004ed888`, scene 8 after 0x1e frames; then the rotation steps `(rand & 0xf) - 1` times) or a demonstration (1 .. 3: `FUN_0019c510`,
the fighter `0x4eeaf8[index]` of [0xc, 0x24, 0x23, 0x22], so Zasalamel, Tira and Setsuka in turn, the costume `DAT_004ed9a4 % count`,
`FUN_001afa00(4, 1, 10, F, k, 1, 0, 0)`, scene 8).  So the console's attract shows four step-2 pieces, one a cycle: Kilik and
Xianghua's exhibition, then the katas of Zasalamel, Tira and Setsuka.  `FUN_0019c510` is the console's only set-up of mode 10 (the
five calls of `FUN_001afa00`: the attract's two, two of mode 0xf in `FUN_002b4ea0`, one of 0x16 in `FUN_00399200`) [C code], although
MODE DATA has demonstration records (`+0xc` 1) for 25 fighters (ids 1 .. 8, 0xb .. 0xf, 0x11, 0x12, 0x14 .. 0x17, 0x1a, 0x22 .. 0x26)
and the arcade DVD has the kata of each of them (the small KH11 file after the fighter's pack; Olcadan's 659 after his 658, Abyss
Zasalamel's 657 through the remap) [C data]: no other kata is reached by the attract [C code].  The others belong to the console's
theatre (below) [C capture; corrected 2026-12-25: "L: by the console at all", then "not captured, its menu's start not traced"].  The step's
costume count `FUN_001e74b0` is min(the fighter's variants, 2), so the attract's laps show the first two costumes in turn [C code + C
capture: k 0, 1, 0, 1, 0, 1, 0; corrected 2026-12-25: the port took the arcade's count of up to 6, `GameFlow.console_costumes`].  The remake
plays every one of them with `--console-attract=all`, the release build's default (`EnbuDemo.all_fighters`, `GameFlow.demo_fighters`: after the exhibition the
console's three, then the other 22 in id order), an option beyond the console, whose own list has those three alone [C code: the index 0 .. 3], and `--demo-reel` plays
the exhibition and the 25 back to back from the start, each end starting the next piece after the scene change's 30-frame dim,
with no other attract bout and no NAMCO logo, title or ranking screen between them (`GameFlow.demo_reel`, a remake option; Left / Right
end the playing piece for the one before or after it, wrapping both ways, `GameFlow.reel_step`; the load before each skipped,
`BattleLoad.quick`, below; the credit overlay's lines, which the game
shows over a demonstration, not drawn over the reel's pieces, `GameFlow.overlay`, its starts still taken): each runs to its record's length
with nothing unported and P1 at its record's place (`test_enbu_demo.gd`, `SC3_ENBU_ALL=1` to the end), drawn as the
console's three are (renders of Mitsurugi, Kilik, Abyss and Olcadan, 2026-12-10); all 25 are checked against the console's theatre (below;
Lizardman's as 0x38 on the console's files, `make console-assets`; without them his own, tail and all).  Olcadan keeps his id in mode 10 (`FUN_001a1568`: no random pick), so his 858 frames play his own kata 659, **with no
weapon**: the theatre gives him the weapon word -1 and its shots show him sitting empty-handed [C code + capture + shots; corrected 2026-12-25: the port
gave him the attract's weapon 1, WEAP 577, "L that the console's theatre shows the box too"].  That file is a wooden box with an owl
painted on it, 12 triangles of 0.42 x 0.48 x 0.43 m, the same box in all eight files of his group 576 .. 583 [C data, 2026-12-11]: a
stand-in no mode shows, since a bout draws the pick's group (w 7, `04` 2.2.1); Abyss plays Zasalamel's kata on his own model (`formats/animation.md` 2.4).  Each step advances the index (`FUN_0019c4d8`: past 3 back to 0, `DAT_004ed9a4` counts
the laps); `FUN_0019c480` starts it at 0 and advances it `rand % 100` times.  `FUN_001afa00` writes the set-up block `0x5fccf0`: per side
the fighter id, the costume and a weapon word `max(w, -1)` (the demonstration's P1 1, the exhibition's -1: the costume's), and in mode 10
the sides' `+0x20c6` (the arcade's `+0x22c6`) 0 and 2: P1 a human, P2 none.  The demonstration's fighter wears weapon 1 whatever its
costume: the console's weapon words `+0x2156` / `+0x2158` and last WEAP index read 1 in every demonstration, 0 in the exhibitions [C capture; the console's
fighter words from `+0x2150` lie 4 bytes before the arcade's: C code, the set-up `FUN_001dda68` writes the weapon there], and the shots show Zasalamel's second weapon.  The battle start
`FUN_001a4bb0` skips the load-time shows of the modes 7 / 10 / 0xf / 0x10 / 0x13 and sends the kinds 0 / 4 by mode: 8 to phase
1, 10 to 0x14, 0x10 to 0x15, 7 to 0x1b, the rest to phase 6; the exhibition (kind 1) goes to its event phase (the console's 0x16, B03's
0x19), which the capture shows on the first frame after the load: the kinds but 0 / 4 leave the load by phase 1 and the match reset
(`FUN_001acb98` -> `FUN_001aedd8`, the arcade's `FUN_001aeef8` -> `FUN_001b0e20`: the leash, the round set-up `FUN_001af1a0(0)` with each
side's `FUN_001e1ed8`), so the scene's motions run on each fighter's own KH11, not on the VS set-up's common one [C code, SLUS
`FUN_001a4bb0`'s state 2; C capture: both sides at motion 0 frame 0 as phase 0x16 starts, then the scene's records 4572 / 4594].
**The load** [C capture: every demonstration's phase 0 in
`console_enbu_2.json`, 2026-12-10; corrected: earlier "skips the load-time poses"]: the VS set-up poses the fighter in mode 10 as in a
bout's load (the profile 2 and its counter): P1 on the common KH11 (a5/0000 chunk 0) plays that table's motion 0, whose VS pose is 4
then 9 for Zasalamel and 6 then 11 for Tira and Setsuka (query 0x59 on the fighter record's female byte, `04` 2.3; the poses' clips
0x1402, 0x1353 and 0x13eb, 120, 80 and 120 frames, one a frame, then the next pose), and the kata starts only at phase 0x14's frame 0
(record 0 of the fighter's own KH11); nothing is drawn of the fighters through the load (`+0x2334` / `+0x2338` 0 on both sides), and at
phase 0x14's frame 0 both sides read 1, side 1 too, which has no model (`+0x2340` 0).  The picture over the load is the load task's VS
picture with NOW LOADING, which it draws in the modes 7 / 10 / 0x10 / 0x13 ("The screen" below) [C code; no shot of the load was taken].
The load runs 140 .. 166 frames, the counter up to 137 / 159 / 161 for Setsuka / Tira / Zasalamel and the same on every lap
of every capture (six to eight each) [C capture `console_enbu_2.json`, 2026-12-11 and again 2026-12-25].  The task's floor is the arcade's
[C code, 2026-12-25: `FUN_001e9ac0` steps as B03's `FUN_001eae28`: state 0 leaves at step 0x28, state 1 counts two a step until it is past
0xf5], since the counter alone is shorter: it stands at 0 until the fighter's files are in, 23 .. 29 frames after the fighter's words change;
from that change to phase 0x14 Setsuka's load takes 162 / 163 frames, Tira's 189 and Zasalamel's 192, on each lap the same [C capture];
that the two longer ones wait for their files [L] [corrected: earlier "shorter than the arcade's floor", "open: the console task's own floor"].  The remake runs the same with `--now-loading` (`BattleLoad.quick_screens` off: 173 frames on the arcade's task;
`test_enbu_demo.gd`); by default it skips that screen in the modes 10 / 0x13 (`BattleLoad.quick`, a remake choice: its files are in
before the bout, so the wait would load nothing): no picture, no NOW LOADING, the task's floor gone, the load's end at the stage's
slot-8 read (about 11 frames), and the end's 60-frame cross-fade brings the bout in from black; Zasalamel's clip 0x1402 has 118 frames in the arcade's a5/0000, 120 on the console [C
data; the console's own file not read].  Phase 0x14 (console `FUN_001a86a8` = B03 `FUN_001ab3d0`) at its frame
0 fades the music (0.469 over 30 frames), sets the sliders, starts the world, stands the fighter at its record's place and facing, starts
the record's music (volume 0.42, slider 0.6) and the camera director's mode 0x11: the first camera track of the fighter's small KH11 file,
the one after its pack (`sc3_motion_slot`'s s4 + 1 in mode 10, `04` 2.2), on sub-camera 3; its motion script there is the kata.  The world
task runs one-sided (`FUN_001dd818` [B03]: only P1's stage push, slide, root and feet, the midpoint at its body point, the distance 0, no
ground pass for id 0x18 in mode 10; `06` 8) and the feet task in the phases 0x14 / 0x15 steps only the human side's feet and returns
before the statistics and the AI.  From the length less 120 frames the picture fades to white (`FUN_001a5d38(1, 1, 1, 1, 0x78)`); at the
length the scene goes to the NAMCO logo (`sc3_scene_goto(0xd, 0)`), as after the exhibition.  Captured: the phase frames and the clip
frames run 59.9 a second (one a frame), Zasalamel's kata changes its record every 500 frames (0 .. 3), and the lengths are the records'
(1660, 1720, 1820).  The remake plays it (`remake/engine/enbu_demo.gd`, the viewer's `--demo[=ID]`, and the arcade's attract with
`--console-attract`, `GameFlow.console_step`; on without the flag in the release build, there with every fighter's
demonstration, `--console-attract=all`): on all 19 runs of the three fighters in the capture (retaken 2026-12-25, 1,320 .. 1,820 frames
each) P1's place is the capture's (99th percentile at most 0.9 mm, 10 mm in reads inside the write) and the drawn eye with the camera
shake within 5 um, 2 mm in one torn read; a run enters the phase on an odd or an even frame counter, on which the shake turns (`05` 3.2
"The shake"), so the port plays each demonstration on both; `remake/tests/test_enbu_demo.gd` with `SC3_ENBU_CAPTURE` [C port] [corrected:
earlier "99th percentile at most 0.14 where the track cuts": it was the port's track, a frame ahead of the kata and its shakes, `05` 3.2
"The frame's order"].  The caption DEMONSTRATION under the picture, in turn with the start line, is the credit overlay's (2.4 "The
credit overlay", text 0x148), which the port draws under `--console-attract` and the viewer's `--demo` leaves out [corrected 2026-12-25:
"not ported, its drawer is not identified"].  Not ported: the selector task `FUN_00223be0`, the counter
`FUN_001ab338`, `FUN_0027d8b0` and the word `PTR_DAT_0039b570 +0x158` of the phase handler.  Read since [C code, 2026-12-25]: the counter
(`FUN_001ab338` / `FUN_001ab380`) counts the demonstrations of the console's theatre (kind 0) alone; the selector `FUN_00223be0` is the
theatre's camera choice and dies at once outside the director's mode 0x11, `DAT_00443418` staying 0; `FUN_0027d8b0` asks the sound driver
for an effect (`FUN_00353200(2)`) only with `DAT_00437954` at 1; `+0x158` = 1 is the render context's switch of the shadow volumes, on in
every bout.  None of them changes a demonstration on the arcade's code path.

**The console's theatre** [C code + capture, 2026-12-25; `console_theatre1.json` .. `console_theatre3.json`, `tools/console_capture.py patch --pad`,
`demo --pads --unlock`].  The museum's Exhibition Theater plays the demonstration of a fighter the player picks: the character select
(L1 / R1 the costume), the weapon select, the load, the kata, the select again (`FUN_00315468`'s item 2 -> `FUN_00311358(menu, 0xb, 10, 0)`
-> `FUN_0019c980(10, 0)`: game mode 10 with the battle kind 0, where the attract's is 1).  What may be picked is in the unlockables' states
(4 bits each at `*0x5045d0`, 5 new, 6 owned): the museum's halls 0x53 .. 0x57, the fighters' katas 0x2cc .. 0x2f0.  START opens its menu:
LOOP, CHARACTER, CAMERA (NORMAL / FREE / AUTO), OPTIONS, CHARACTER SELECT, RETURN TO TITLE.
* **At a kata's end** phase 0x14's step `FUN_001a86a8` goes by LOOP `DAT_004ed9aa`: 0 NO leaves; 1 TYPE A plays the same fighter again; 2 TYPE B
  draws one of the list CHARACTER `DAT_004ed9ab` (ALL, TYPE A .. D), the counters s16[128] at 0x5fc6c8 holding back the last ones (a
  pick sets his to 10, each draw takes 1 off).  There a fighter 0xe becomes **0x38**, the Lizardman without a tail, whose weapon
  holds the severed one (`formats/a3-scene-package.md` 3.3 "The tail comes off").
* **The costume and colour**: a counter per fighter % min(his variants, 2) (`FUN_001a8610` / `FUN_001a8658`), then + 8 half the time, the
  colours of EDIT COLOR 1 / 2 (`formats/model.md` 1.2).  **The weapon** is a random one he owns (`FUN_0019eb20`), Olcadan's -1: none.
* **All 25 fighters with a record were captured** (46 runs, Lizardman in all four k) and the port's demonstrations equal them: the stage, the
  length, P1's place, the drawn eye with its shakes and the weight words (`test_enbu_demo.gd`, `SC3_ENBU_CAPTURE`).  Only P1's height is off, by 2 .. 39 mm in
  the runs of 0x04, 0x08, 0x0c, 0x0d, 0x0f and 0x24: the modified image wears other bodies there; with that image's bodies in
  place of the arcade's the port's places in all seven runs are within 0.7 mm at the 99th percentile, against 2 .. 34 mm with the
  arcade's [C data + check, 2026-12-25: the CHAR slots 45, 92, 93, 125, 137, 153 and 287, converted onto a copy of the project].  The select's and the theatre's own screens are the console's and not ported.
Other values seen in the code: **0x0d (13) = Versus** (HUD `CHAMPION %d WIN(S)`, `CHALLENGER`, `VERSUS CONTINUE? %d`); the values 3, 0x04, 7, 8, 0x0f, 0x10, 0x11, 0x12, 0x13, 0x14, 0x16, 0x18 that the code compares against are **never stored** in the A10 build, nor in B03 (its 15 stores of `0x41971e` read 2026-11-24: the same constants and copies; FUN_0019f6a0 [B03] gets 1 or `DAT_0041a0c8` in a mode-6 branch, FUN_001b1700 [B03] the current mode, 9 or 10) [corrected: 3, 7 and 8 were not listed] (see above:
`sc3_start_battle` 0x19d720 and the other mode setters only re-store the current mode), so their branches (0x12/0x13 memory profiles 3/4 in `0x1a7138`,
0x18 -> scene 0x29, 0x14 -> scene 0x30, which are not in the arcade scene table, the 0x11 "press start to join" test) are dead code inherited from
other builds [C for the stores, L for "other builds"]; 9 is the attract bout above, 10 the dead demonstration.
(`DAT_00419d28` = course/phase of the mode, `DAT_00419d20` = stage/battle counter (`STAGE %d`), `DAT_00419d0e` = battle result code, `DAT_00419d1c` = battle kind (FUN_001b16c0: 0 normal, 1, 2 attract bout, 5 demonstration (dead, above), 6 attract set-up; kinds 1 / 2 start the fighters closer, `06` section 2.3).)


**Standard-mode stage route** (`FUN_001a1a28(stage_override)`, `sc3_next_stage`): battle number `n = min(DAT_0041a6dc, 9)` (1-based stage counter shown as `STAGE %d`); n = 8 -> stage id 4 (Ostrheinsburg Castle), n = 9 (final) -> stage id 0x0b (Indian Port); otherwise the stage stored for that battle (`DAT_00523538[n]`, set once per run), else the **home stage of the opponent** (struct field +0x12 via `FUN_001dfdb8`), else a random stage `0..24` that is valid (`FUN_001ea6e8`), not stage 4/0xb and not yet used in this run (`DAT_00523500[stage]` counters). Other modes: Training (0x1a) returns -1 (stage chosen in the select UI), Legend (0x1b) uses `FUN_0026b040` / the legend challenger table.  **In Standard (mode 1) this route's result is discarded** [C code, B03, 2026-11-22; corrected: earlier read as the Standard route]: the first battle (the select's confirm, `FUN_00264ac8`) and every next one (`FUN_001acce8`) take `FUN_002fde10(opponent)` = the opponent's home stage (`sc3_fighter_home_stage`, `04` 2.3), or stage 0x19 (Chaos) against a Legend boss (`DAT_0041a1f0`); the ladder is `04` 2.2.3.

### 2.4 Attract / credit flow [C edges, 2026-11-22; L where marked]

```
power on -> 0x01 -> 0x02 (setup/IO check) -> [0x31 clock error | 0x32 battery error] -> 0x1d CRI ADX -> 0x24 Project Soul -> 0x06 TITLE
TITLE (660 frames) -> attract bout (scene 8, mode 9, at most 2400 frames) -> 0x0a ranking screen (900 / 2100 frames) -> 0x0d NAMCO -> 0x1d -> 0x24 -> 0x06 ...
coin/start while in attract -> 0x07 MODE SELECT (STANDARD / TRAINING / LEGEND, 2P VERSUS join) -> character select (task job in 0x07/0x0b: text ids 0x173, COSTUME %d, and 0x175-0x17c, 1-based: the costume-change hint (loaded as a flag and never shown; the key guide's texts are 0x6000007 / 8, `04` 2.2.2), EXTRA COSTUME %d, `%s SELECT STAGE`, SELECT CHARACTER, SELECT WEAPON (unused), `%s SELECT STAGE`, RANDOM, the random texts)
-> 0x0b battle load -> 0x08: phase 6 stage intro -> 7 entrances -> 1 round intro -> 2 fight -> 3 round end -> (0xa reload -> 1 ...) -> 5 match end
-> (win) next battle (FUN_001acce8, scene 8 stays) ... Standard cleared: ending (a3 event 0x4b / 0x4c, phase 0x19, EventCtrl) -> 0x2f staff roll -> 0x36 results -> 0x10 -> 0x0a
training / Legend end: 0x36 results -> 0x10 -> 0x0a
lose in Standard: phase 8 CONTINUE? (text 185, 10 counts) -> credit + start: phase 0xa -> 7 -> 1, the same opponent (CHARACTER CHANGE AT CONTINUE on: 0x0b select); count out: phase 9 GAME OVER -> 0x10 -> 0x0a
versus: the loser's VERSUS CONTINUE? count runs in the credit overlay; 0x07 select for the next match, or the champion's interrupted game resumes
```
`FUN_0019d720(mode, player)` = **`sc3_start_battle`** (select profile 4, init both fighter blocks via `FUN_0019e9e0`, `FUN_0019f678`, then `sc3_scene_goto/start(0xb)`).
The overlay `FUN_0019d990` draws the coin/credit/join/stage prompts every frame for each player (`PUSH START`, `PRESS P1/P2 START`, `INSERT COIN(S)`, `CHALLENGER`, `CANNOT JOIN`, `PLEASE WAIT`, `TO JOIN IN`, `STAGE %d %s`, `FINAL BATTLE`, `BATTLE %d`, `VS LEGEND!!`, `CHAMPION %d WIN(S)`).

### 2.4.1 The match end, continue, game over and the attract loop (2026-11-22) [C code; B03 addresses, A10 in brackets]

The B03 globals are the A10 ones minus 0x600 (mode `DAT_0041971e` [0x419d1e], phase `DAT_00419728`, phase timer `DAT_0041972c`,
phase length `DAT_00419730`, result `DAT_0041970e`, battle counter `DAT_00419720`, run battle `DAT_0041a0dc`, battle count
`DAT_0041a0e0`, winner / loser side `DAT_0041971a` / `1b`, battle kind `DAT_0041971c`).  **The phase table** (B03 0x422990
[0x422f90], `06` 2): 0 nop 0x1a9208; 1 the round intro 0x1aa910; 2 the fight 0x1aae50; 3 the round end 0x1abba8; 4 the K.O. replay
0x1ac380 (and 0x1f); 5 the match end 0x1ade70; **6 the stage intro 0x1a9788; 7 the entrances 0x1a9d30** (both below; corrected
2026-11-22: earlier "a stage text of the table 0x4c26c0 [L]" and "the winner's poses [L]"); **8 the continue countdown 0x1ae378; 9 the
game over 0x1ae680**; 0xa the reload 0x1a9410 (below); 0x13 0x1ae7f8; 0x14 0x1ab3d0; 0x16 / 0x19 the event control 0x28db38; 0x17 0x1ae800; 0x18
0x1aedb8; **0x1c Night Terror's ring-out return 0x1aa140; 0x1d its restart 0x1ac068** (`06` 2, corrected 2026-11-23: 0x1d was
read as mode 0x12's restart); 0x1e 0x19d598.  **The memory profile** `DAT_00419d02` [0x419702] (FUN_001a8b10, which keeps the old
one in `DAT_0041a668`) [C code, 2026-11-23]: 0 outside the battle (the system scenes), 2 while a battle loads (FUN_001a7138's
set-up, the reload FUN_001acca8; 3 / 4 for the modes 0x12 / 0x13), 1 once its files are in (FUN_001a7e30); the battle's code
reads 1 as "running" and 2 as "loading" (sc3_fighter_ready's mode-2 branch, the CPU step's skip, Miser's weapon slot); the port
runs profile 2 through the battle load (below, `engine/battle_load.gd`) and 1 after it (corrected 2026-11-23: earlier "the port loads
before the bout and runs in profile 1").

**The result code** (`sc3_round_end_decide` 0x1af988 [0x1af948], `06` 2.1, once a side holds the rounds to win): modes 1 / 2 / 4:
4 (a loss, `DAT_0041a0f8` = the loser's side) when the winner is not the human, else 3 (a win, `FUN_001a3988`), 5 (cleared) when
`DAT_0041a0dc + 1 > DAT_0041a0e0`; versus 0xd: the winner becomes the champion, result 1 (5 under EVENT MODE `DAT_0055b765`, which phase 5 ends in phase 9, the game
over, `04` 5.1 "EVENT MODE's readers"); mode
0xb -> 0x10, 3 / 0x19 -> 0xe, training 0x1a -> 5; Legend 3, 4 or 5.  A 3 advances `DAT_0041a0dc`.  In the attract bout (battle
kind not 0) the decision stops at once with winner 0 / loser 1.  **Phase 5** (`sc3_phase5_handler`) plays the victory camera and
lines (`FUN_001ad9b0`: the scene `06` 2.1 "The victory scene", the camera `05` 3.2 "Mode 10") and at its end dispatches on the result (`FUN_001ad488`): 0 / 10 -> phase 0xa (next round); 1 (versus,
`FUN_001ad1b8` sets the champion and challenger, then `FUN_001af708`): `DAT_00419844` < 4 -> scene 7, == 5 -> `FUN_001a22e0` and the
next battle; 2 -> scene 7; **3 -> the next battle** `FUN_001acce8`; **4 -> phase 8 in mode 1**, the next battle in Legend, else
phase 9; **5 -> mode 1: the ending** (below), modes 0x1a / 0x1b -> scene 0x36; 0xe / 0x15 / 0x17 -> phase 0x1e; 0xf -> 0x13; 0x10 -> `FUN_001ace88`; 0x13 / 0x14 -> scenes 0x16 / 0x15; any
other -> phase 9.  `FUN_001b0e60` resets a match (result 0, `FUN_001a0868`, `FUN_001b1060` x 2, `FUN_001b1168`).
**The versus match end** [C code, 2026-11-22]: `DAT_00419844` is the start kind, `sc3_start_battle`'s first argument (2 from every
start; `sc3_match_state_reset` sets 0), and only the result-1 dispatch reads it.  `FUN_001ad1b8` (results 1 / 2) makes the loser the
computer's side (`+0x22c6` = 1, `+0x39bc` = 0) with a continue offer (`+0x39b4` = 1, the count of `FUN_001ae248`, which runs in the
credit overlay as `VERSUS CONTINUE? %d`) and the winner the player object `DAT_004197d4`.  When the champion kept the cabinet it sets 5 if
the champion had been interrupted in a game of its own (the mode `DAT_0041984c` that `FUN_001a20d8` saved at the challenge is not 0xd),
else 0; when the challenger won it sets the result 2, `DAT_0041984c` = 0xd and 0.  So **0 .. 3 -> scene 7, the mode select** of the
winner, now the champion (`sc3_scene07_init_modeselect` has no versus case [C code, 2026-11-23; corrected: earlier "the character
select of the next versus match"]; a versus select that follows a new challenge confirms the champion's side at once, `04` 2.2.2
"The side states"), and **5 -> `FUN_001a22e0`: the interrupted game resumes**: the
mode, the fighter block `+0x46c8 .. +0x4e98` copied back from 0x419860, training's battle `DAT_00419850` (`FUN_0019f688`) or Legend's
battle `DAT_00419854` (`FUN_003011e8`, `FUN_00301c68`), a saved 0xd becoming 1, then its next battle `FUN_001acce8`.  The value 1
(`FUN_0019e7f8` with its second argument set) has no caller that passes it.  Before the dispatch `sc3_round_end_decide` (mode 0xd)
counts the win in the winner's versus record (`FUN_001e59c0`: the wins `+0` and the streak `+6` up by one, the 32-byte list `+8`
shifted, the beaten fighter's id first, Inferno's copied fighter `+0x2322` for Inferno; `05` 4.4) and arms the VS name entry for
the winner (`FUN_001a2668`: the result record, a place in VS by the wins, mask 2); the Standard game over arms it for the human too
(`FUN_0019bf88`, the scene-0x10 loader, in mode 1 unless the match code `DAT_0041970e` is 5: the loader itself sets it to 5 for the
pictures `DAT_00522ad8` 1 .. 4, a cleared run's, and to 0 for the default one, GAME OVER, so only a lost run's human enters the name
here [C code, 2026-12-25; the port entered a cleared run's too, `test_versus.gd` `_vs_entry`]).
**The ending** (result 5 in mode 1) [C code, 2026-11-22; corrected: earlier "the chunk 0x4c20f0 of `DAT_0041ab3c`" without its
source]: the round-end phase 3 loads it beforehand: at its frame 80 in battle 9 (`DAT_00419720`), while the human fighter has no
round-result code `+0x39d8` (`06` 2.1), `FUN_001a7e10` loads **a3 slot 0x4c "ラスボス２死亡" (last boss 2 dies) when the final
opponent `DAT_0041a1ef` is Night Terror 0x27, else a3 0x4b "新ラスボス死亡登場" (the new last boss dies)** (`formats/a3-scene-package.md`
appendix A: two motion clips and eight camera tracks each) into `DAT_0041ab3c` (handle 0x523198).  The dispatch waits for that load
(`FUN_001a5b70`), sets the event id `DAT_0041a0a0` to the same slot (the motion scripts' query 4004), gives both fighters the file's
chunk named イベントモーション ("event motion") as motion slot 3 (`FUN_001e2ed8`), sets up the event control (`FUN_0028e330`) and goes to
phase 0x19; `sc3_eventctrl_task_update` (0x28db38) plays the scene until its script ends or the human side presses Start, then
scene 0x2f (the staff roll) and 0x36.  **The arcade plays no character ending** (a3 0x01 .. 0x25): these two boss-death scenes are
its Standard ending [C code; L that no other a3 scene plays: the other loaders `FUN_00199238`, `FUN_001945b8`, `FUN_00196318` and
phase 0x17 `FUN_001ae800` run for the modes 0xf / 0x12 / 0x13 or the console mission pool, which the arcade never stores or fills, 2.3].

**The ending's scene** (phase 0x19) [C capture + C code, 2026-11-24; `work/captures/ending_standard1.json` by `tools/ending_capture.py`: a Standard run's last
battle on free play, Zasalamel (id 36) against Abyss (38), 736 records of the phase's frames 5 .. 741; corrected: earlier "the scene player is
not ported", a text screen of 600 frames]: the controller `sc3_eventctrl_task_update` [B03 0x28db38, task `EventCtrl`] is driven by the phase's
frame counter `DAT_0041972c`.  **Frame 0**: the bus 4 slider to 0.9 in a frame (`FUN_002785d8(0.9, 4, 1)`) and the BGM stopped
(`FUN_0027d4d0`).  **Frame 1**: the event block's tasks are created (`FUN_0028e590`: the update task, priority 0, vtable 0x4b4d90;
`FUN_0028f950`: the after task, priority 0x15e, vtable 0x4b4d58), `DAT_0041a0a2` = 0, the event byte `+0x13` = 1, `FUN_001ddb90` (`DAT_00419710` = 0:
the world's tasks end, so the two fighters' objects stand at the origin without pushing each other apart; the clips' root x / z place
them, the scene flag 8 keeping the root slot's translation, `formats/animation.md` 2.2) and the event control's init
(`FUN_0028e648`): the block's clock `+0` = 0, the previous clock `+4` = -1, the time `+8` = 0, the step byte `+0xd` = 5 (the clock is in 1/300 s: 5 a frame),
the bytes cleared, the 16 camera tracks' pointers `+0x34` (chunks 2 .. 17 of the a3 file), the event id (`DAT_0041a0a0` = 0x4b, 0x4c against
Night Terror; the motion scripts' query 4004), and for each fighter bank 3 = the file's chunk 1 (`FUN_001e2ed8(f, 3, chunk)`, the MOTION pack: the clips
0x3000 .. 0x3003), the place (0, 0, 0) and facing 0 (`FUN_001e3188(0, 0, 0, f)`, `FUN_001e3250(0, f)`), the side words `+0x20 / +0x28 + 2 side`, the
draw flags and motion 0x1000 (`FUN_001e6058(f, 0)`, as the entrances and the victory pose start it).  **From frame 1** (the capture: the
event clock / 5 equals the phase frame in every record) the update (`FUN_0028efb8`, task priority 0) runs the script from its top once a
frame while the running flag `+0x10` is 1: with the fighters ready (`FUN_0028f590` -> `FUN_0028e488`: `set_flag(f, 0x1e, 1, 4)` on the human's fighter, the block's `+0x1c` = fighter 0 of the script,
`sc3_mscript_start(0, script)`); the script is the a3 file's chunk 0 at `u32(chunk + 4)` (header 'EVt' magic 0x74564587, 72 bytes).  The after task
(`FUN_0028f9a0`, only while the flag is 1) then sets the previous clock to the clock, advances the event camera's frame
(`FUN_00224940`: + `DAT_00398f70` = 1.0, clamped to the last frame: the eye holds there; not in a frame whose script called 4014) and adds the step byte to the clock and 1 to the time.
**The fighters' step of frame 1 runs between the first update and the first after**: the clip chain of Zasalamel's pack 0656 (0x1000 -> `CALL_SCRIPT` 0x104a
-> query 4004 = 75 -> `NEXT_MOTION` 0x1161 -> `CALL_SCRIPT` 0x104b -> `CALL_SCRIPT` 0x1061 -> query 62 (the side) and the event window
query 4001(0) -> `NEXT_MOTION` 0x1162 (clip 0x3002, the computer's) / 0x1163 (clip 0x3003, the human's)) needs the window "the script time 0 lies in the
step from the previous clock to now", which holds in that one step alone (-1 .. 0) and is gone after the first after task; the clips then play
from phase frame 1 (the clip's time = the phase frame - 1 in every record) [C capture; L that the controller and the update task both run before the fighters,
as the training task, priority 0, does].  **The shipped scripts** (a3 0x4b and 0x4c are equal in code): at 0 `4008(0, 1)`, `4008(1, 1)` (the draw flags of the human's and
the computer's side shown), `4013(0)` and `4014(0)` (camera track 0, the camera flag `+0x14` = 1 and the time `+8` = 0); at 390 `4008(1, 0)` (the computer's
side hidden); at 500 `4006(120, 0)` (a 120-frame fade to black: `ScreenFade.start` to the colour, rate 1/120, the level 1.0 at the script's frame 622,
held; the fade's mode holds two more frames, then ends); at 740 `4017` (the end flag `+0xf`).  **4008 is not a motion command**: `FUN_001e1c20(f, on, -1, -1)`
writes the draw flags `+0x2334` (the body), `+0x2338` (the weapon) and `+0x233c` (in the select scene; the `-1`s mean "as `on`"), which the fighter's model task
(`FUN_001e1878`) then rewrites every frame, `+0x233c` = 1 in a battle scene of the modes 0, 1 and 5 on, whatever the command set: the captured hidden side has
(0, 0, 1) [C code + capture].  **The end**: the script's `4017` of its frame 740 (phase frame 741) sets `+0xf`; the controller sees it at frame 742 (from frame 2 its end check runs
before the update): both tasks' state byte `+0xe` = 4 (killed), the BGM fades out in 2 frames (`FUN_0027d5e8(-1, 0, 2, 1)`), `DAT_0041a0a0` = -1 and
`sc3_scene_goto(0x2f, 0x1e)`: the staff roll after 30 frames, the picture dimming over the bout's last frame, which the fade to black has made black; the human side's Start
(`DAT_00398494` bit 0x8000) ends it the same way from frame 2.  The battle phase word stays 0x19 until the next match reset (the credit prompts: CANNOT JOIN).
**In the remake**: `engine/ending_scene.gd` (`EndingScene`: the event block, the script's commands through `Bout.on_event`, the camera track on
sub-camera 3 alone with the clamp, the model task's `+0x233c`), `RoundFlow.ending_step` / `ending_starts` / `arm_ending` (phase 0x19 from `next_round` when the human wins the last battle,
the fighters' step of frame 1 after the init through `Bout._step_fighters`), `FighterMotion.PACK_EVENT` and `FighterPose.BANK_EVENT` (bank 3), the viewer's
`_arm_ending` / `BoutCameras._ending_camera` (`BoutSetup.ending`, `GameFlow.standard_bout`), the converter's `ending_0075.glb` / `ending_0076.glb` (`tools/sc3_gltf.py` `ending_gltf`);
`GameFlow._ending_done` then goes to the staff roll.  Checked frame by frame against the capture (event clock and bytes, both fighters' five clip players, draw flags,
position, the screen fade's mode, rate and level, the sub-camera's eye; `SC3_ENDING_CAPTURE`, `tests/test_ending.gd`): equal in every record but one block of four
records of `ending_standard1.json` (61, 121, 201, 504), where the capture's reads straddle a frame (the PINE reads of a record are not one instant: the eye or the clock of the frame before, a clip or the
fade one step on); in `ending_abyss2.json` and `ending_nightterror1.json` (2026-12-25) every word equals but the clock or the eye of four and three records, which hold the frame before's exact values and are right again in the next record: the reading, not the scene [L].  Six of the eight such records of the three captures fall on a cut of the camera track (61, 121; 181, 271, 401 in 0x4c), where the springs' reset makes the game's frame long, two (84, 126 of `ending_abyss2.json`) do not; the drawn view is read a frame early in 15, 11 and 71 records, scattered, never more than 4 in a row.  Another human fighter's pack routes the event id 75 / 76 to its own motions (the port plays what the VM resolves): every roster fighter as the human plays the scene to its end
with the human on the scene's clip 0x3003 and the opponent on 0x3002 / 0x3004, no command or query unported (`tests/test_ending_fighters.gd`, `SC3_ENDING_ALL=1`, 2026-11-25) [C code]; the game routes the same in the three runs captured: Zasalamel (`ending_standard1.json`) and Taki (`ending_abyss2.json`) against Abyss in 0x4b, Mitsurugi against Night Terror in 0x4c (`ending_nightterror1.json`; the run's score is written before the last battle, so that its pick is Night Terror) [C capture, 2026-12-25; corrected: "[L] ... Zasalamel, whose run alone is captured"]; the springs' reset at the camera track's cuts is ported (2026-11-26, `EndingScene.spring_resets` / `cut_window`): the
event update FUN_0028efb8 [B03] sets the reset request (fighter `+0x22a0`, FUN_001e8f60) of each side whose word `+0x20 + 2 i`
has bit 0 and not bit 1 on a frame whose script set a track (`+0x14`) or whose time `+8` lies in a cut's window of the event
track (FUN_00224d18 [B03]: the slot's track `+0x74`, cut count u16 `+0x48`, cut frames u16 `+0x4a ..`; window
`cut + 1 - DAT_00398f70 < t <= cut + 1`); bit 1 calls `sc3_fighter_ready` instead (no shipped command sets it); the scene's start
motion 0x1000 (FUN_001e6058) requests it too through the fighter's reset (`tests/test_ending.gd` `_spring_resets`) [C code; not
compared with a capture].

**The staff roll** (scene 0x2f: update `sc3_scene2f_update_staffroll` 0x1ffd18, init `FUN_001ffb00`, layout `FUN_001ffef8`, the per-frame
script `FUN_00200338` [A10 0x200200 / 0x1fffe8; B03 addresses]) [C code + C capture, 2026-11-24; corrected: earlier a placeholder of 1800
black frames (`GameFlow.STAFF_FRAMES`)]: the credits scroll up a black screen over a slide show of twelve pictures, the namco logo
between the last lines, a translucent box behind each line.  **Files**: a2 slot 303 the script, 304 eight logo sprites (the sizes
`DAT_004c8848`: 352 x 48, 116 x 48, 96 x 64, 64 x 64, 224 x 48, 0 x 0 (a 240 x 72 picture that is never shown), 160 x 160, 96 x 32), the
pictures 305 .. 316 (0x131 ..; 0x13d in the modes 0x15 / 0x16, 0x149 in mode 0xf) of 640 x 448 (`formats/root-a2.md`); the music 0x67 at 1.0
(`05` 5.1).  **The script** is a list of records {u16 kind, u16 size (the next record at size & 0xfffe), the payload}, a kind 0 ends it: 1 a name
(centred, small font), 2 a heading (medium), 3 a sub-heading (small, palette index 9 or the style of the last kind 4), 4 a style, 5 a skip of
`value` lines (0: 20), 6 a gap, 7 a role (medium, x 0.85; the palette 0xf of an all-capital role, 7 / index 9 once a lower-case letter follows
at most one capital), 8 two strings about x = 320, 9 two names at x = 200 and 440, 0xa the length (seconds), 0xb the layout's end (`value` +
256 high), 0xc the title line, 0xd the start (seconds), 0xe the tail (seconds), 0xf the rest, 0x10 a logo (its sprite at `value`); the shipped
script holds 1, 2, 3, 5, 6, 7, 0xa, 0xd, 0xe and 0x10 only [C]; the other kinds follow the code [L].  **The layout** (`FUN_001ffef8`)
counts 20 per row (the skip's `value` or 20, a logo's height + 20) and divides what the length x scroll (`DAT_004e4b04` = 2.0 pixels a
frame) leaves by the number of gaps: the shipped script gives start 60, length 5340 (89 s), tail 300 (5 s), gap 47, rest 59 [C capture]
(`DAT_00398f5f` = 60 frames a second).  **The frame** (`FUN_00200338`, float32 arithmetic: the clock `+0x74` + 1.0, the quotients and
products rounded toward zero): the lines' origin is y = 480 - (t - start) x 2 over the length, then fixed; a line (a text through the
system font's `$s` / `$m` strings, `StaffRoll.FMT_*`, 0x4c85b0 ..) is drawn while -20 < y < 480; its shadow is the same string in `$b3`
(subtractive) at (+0.5, +3) with the colour 0x60ffffff; the box is the text's advance + (20, 8), `FUN_00126b50` (a fan of 18 vertices, type 5, and
a strip of 34, type 4, to the outline: the radius 6, black, alpha 0.875 at the centre and half of it at the rim, 0 outside; GS blend 0x44), at
depth 0.2 (the logo's 1.0, its box 1.2 with a margin of 12 and the radius 16, the pictures' 2.0 and up: nearer is smaller).
**The slide show**: the first picture is due start + 600 frames, then every (length - 600) / 13 = 364.6153564453125 frames; two slide tasks
(`FUN_002013a8`, states: wait, read the picture's file, make its sprite (`FUN_001fe840`), wait, fade out, wait 4, ...) alternate; the sprite
(`FUN_001fe628`, mode 3) fades in over 240 frames (the alpha byte count x 255 / 240), its depth drifts +0.005 a frame (an older picture lies
behind a newer one), and half a step before the picture after next is due the older one is told to fade out over 240 frames (command 5) and
is killed (`FUN_00201600`).  A picture's read takes the DVD's time: 5 frames in the capture (7 once, the last picture, the same 288288
bytes: the emulator's jitter [L]); the port waits 5 (`StaffRoll.LOAD_FRAMES`, `load_delay` for a replay).  **The end**: Start's edge of the
player (`DAT_00398494`, 0x8000, 0x40 in mode 0) while start < t < start + length sets the skip flag and fades the picture
(`FUN_001a5d38(0, 0, 0, 1, 60)`) and the music (`FUN_0027d5e8(-1, 0, 60, 1)`) out; 61 frames on the scene goes on; the roll's own end
(t > start + length + tail = 5701, 95 s) stops the music (`FUN_0027d4d0`) and goes on: mode 1 `sc3_scene_goto(0x36, 0x1e)` (the results), mode 0xf
scene 0x2e (delay 0x3c), any other scene 0x10 (0x3c); mode 0 sets the console's own flag (`DAT_0041a0a2`).  [C capture, 2026-11-24:
`work/captures/staff_roll1.json` (`tools/staff_capture.py`: the game sent from the title to scene 0x2f by data writes only (`sc3_scene_goto`: `DAT_0041a70c` <- the scene and the calling scene task's dead byte `+0x25`, the task `DAT_0041a724`; `DAT_0041a720` is the manager task `FUN_00192768`, whose death stops every scene change), 96.8 s, 22060
polls, ten window shots, since 2026-12-25 fourteen save states with their pictures in `work/captures/staff_shots1/`): `StaffRoll` equals the game on every polled field (the clock, the schedule, the
slide tasks' states, each sprite's position, depth, alpha, mode and fade counter, the logo) over the poll's frame +-1, 18846 records,
0 differences, and the schedule's `next` / `gone` change at the exact clocks (reads 660, 1025, 1390, 1754, 2119, 2484, 2848, 3213, 3577,
3942, 4307, 4671; fade-outs 1207 .. 5218, 365 apart) (`SC3_STAFF_CAPTURE`, `tests/test_staff_roll.gd`); rendered with `StaffView` the
port's frames at the shots' clocks (20, 300, 700, 1500, 3000, 4500, 5330, 5380, 5420, 5600) equal the game's pictures, lines, logo and
fades, the text rows' mean brightness within 5 % at 3004 (so the boxes' alpha is the byte / 255, not the GS's / 128, and a sprite's
alpha byte 255 is opaque: [C] on the shots).  The pictures and logos are art for a 16:9 screen, widened 1.2444 times on a 4:3 one
(`05` 4.2) [corrected 2026-12-25: on the fourteen pictures the frames then agree within 2 levels in the median].]  [L: the logo box's seventh float (0.5), the kinds 4, 8, 9, 0xb, 0xc and 0xf (absent from
the shipped script), the logo 5; the ending's own a3 scenes before the roll are phase 6.]  In the remake: `engine/staff_roll.gd`
(`StaffRoll`: the model, one `step` a frame; `assets()` reads `select/staff_roll.glb`, `tools/sc3_gltf.staff_gltf`: `extras.sc3_staff`
script, logos, pictures), `game/staff_view.gd` (`StaffView`: pictures, logo and boxes on the arcade's picture layer, the texts the
flow's `scene_draws`), `GameFlow._staff` (the music, the fades, the exit: the results 30 frames after the end or Start's 60).  The
exits of the other modes (0x10, 0x2e) are not reached by the arcade's flow.
**The next battle** `FUN_001acce8` stays in scene 8: the opponent from `FUN_001a1318` (mode 1: `04` 2.2.3; the modes 3 / 8 / 10 /
0xd / 0xf / 0x10 / 0x19 / 0x1a: none; 7: 0x25; 0x12: 1; Legend `FUN_002ffc80` / `FUN_002ff970`; any other a random fighter
`FUN_001a0ee8`), loaded by `FUN_001d66f8`; the stage `sc3_next_stage(-1)`, **replaced in mode 1** by the opponent's home stage
(`FUN_002fde10`, `04` 2.2.3) and in Legend by `FUN_002ffd88`.
**The Legend run** (mode 0x1b) [C code, B03 addresses, 2026-11-24; corrected: earlier the class 0x4bc590 was read as a
course screen between the battles]: the whole run is scene 8's.  The select's exit (`FUN_00264ac8`, the curtain) starts scene 8 at
once, as in mode 1.  Each battle's opponent comes from `FUN_001a1318` (`FUN_002ffc80`, `FUN_002ff970`, then the battle-start copy
`FUN_00301050`: the run record to 0x5409c0, a record battle's table record to 0x5409e8 (else that copy cleared and, for battle > 1,
`FUN_00300ee0` books the last record battle's change in the board's statistics 0x455980), the flags `DAT_00540a28` 0).  The battle
load (`FUN_001a7e70`, at its counter's frame 0) creates the intro `FUN_001a6b20` in mode 0x1b (`FUN_002bb7e8`, class 0x4d74a8:
both sides' Lv `FUN_003004d8` and four stats `FUN_002ff1d0` as two Diagrams; the overlay's `BATTLE n` is the credit task's word,
`04` 2.2.2) and the help window "helpwnd" (class 0x4c1c08, vtable 0x4bc4d8; training's 0x4bc3e8 in mode 0x1a; `05` 4.6), then opens the
curtain and fades in (`FUN_001f1bf8`, `FUN_001a5d38(-1, -1, -1, 2, 0x3c)`, `FUN_001a7d08`) when the reload set `DAT_005231b8`;
the reload `FUN_001a8b50` itself creates the bout's `KARMANBO` (the bonus messages and the combo bonus of the soul points, `FUN_002fcb20`, `06` 12.2).  The round end gives 3
(the human won, `DAT_0041a0dc` + 1) or 4, 5 for battle 8 (`DAT_0041a0e0` = 8; `FUN_0019bf68(1)`); **phase 5** (`sc3_phase5_handler`)
then runs, at its frame 0 and before the victory scene, `FUN_003003e8`, the soul points `FUN_00301740` and **the result task** `FUN_002bb758` (the result manager of kind 2 with
the init `FUN_002bc4f8`; its `RankKaBa` is BATTLE RESULT, the status points, the change screen and the name entry, `04` 2.2.2), waits
for it (`FUN_002bc650`) while no challenger's window runs (`DAT_0041974c` 0), and dispatches (`FUN_001ad488`): 3 -> the next battle
`FUN_001acce8`, 4 -> `DAT_0041a0dc` + 1 and `FUN_001acce8`, 5 -> scene 0x36 (the summary, `RankKarm`), then scene 0x10.  The class
0x4bc590 (`ARENASEL`, init 0x306738, step 0x306cc8, which polls a pick and starts scene 8) is created only by `FUN_00307d08` and
polled by `FUN_00307d80`, and neither has a caller in B03 (no call, no jump, no pointer in the image or the reference list): dead
code.  **The resumption** after a versus the champion won (`FUN_001a22e0`, result 5 of the versus end): `FUN_001a20d8` had kept
`DAT_00419854` = `DAT_00419720`, the battle the reload loaded; `DAT_00419720` = `DAT_0041a0dc` = that battle, `FUN_003011e8` (the run
record back from 0x5409c0, its fighter and variant those of the human block's `+0x2368` / +0x236a when they differ; a kept table
record written back at its fighter's index `FUN_002ffc08`, the copy cleared and the flags 0; the battle's 0x48 bytes of soul-point
rows at 0x540a0c + 0x48 n cleared), `FUN_00301c68(0, 1)` (the human enters again), then `FUN_001acce8`.  So a challenge in a
battle's result screens loses that battle's EXP and table change and plays it again.
**In the remake** (`GameFlow.legend_begin` / `legend_intro` / `legend_bout` / `legend_next` / `legend_done`, `_keep_game` /
`_resume` with `LegendRun.backup` / `restore`, `game/legend_flow.gd`): the flow is in scene 8 from the select's exit to battle 8's
result, its bouts are the arcade's (the overlay's `BATTLE n` / `FINAL BATTLE` / `VS LEGEND!!` from `GameFlow.legend_words`, the
challenger's window over the bout or the Legend screens, which stand meanwhile), the summary scene 0x36's; the intro is the
bout's load (`engine/legend_load.gd` `LegendLoad`, `engine/load_help.gd` `LoadHelp`) and the result screens phase 5's RankKaBa /
KaSUpDo (`engine/legend_result.gd`, `engine/legend_change.gd`), drawn as in the game (`05` 4.6), the versus pick stands for
`+0x2368` [L], `FUN_00300ee0`'s bookkeeping is not ported (out of scope).
**The battle load** [C code, A10 addresses; C on the captures `load_standard1.json` / `load_attract1.json` / `load_wait1.json`,
2026-11-23]: scene 8's init sets the memory profile 2 (`FUN_001a8b10(2)`): the counter `DAT_00419d04` [0x419704] at -1, the battle
phase 0, the HUD off, both fighters hidden, and the loading task (`FUN_001eb210`, class 0x4c4d68, step `FUN_001eb310`) of the kind
`DAT_0042a5f8` [0x429ff8] (`FUN_001eb1f0`): 1 with a boss on either side (Inferno 0x13, Abyss 0x26, Night Terror 0x27,
`FUN_0022c5e8`), 2 in the modes 10 / 0x10 / 0x13, no task in 0xf, else 0.  While the profile is 2, scene 8's step (`FUN_001a7e30`'s
case 2) holds the phase at 0 every frame and runs the counter from the first frame both fighters are ready (`sc3_fighter_ready`'s
profile-2 branch, A10 0x1d60c8: `+0x5350` = 5, then for Olcadan 0x25 his model task's (`+0x22d0`) `+0x28` >= 4, with the task kind 1
ready, else the model task's state >= 4 and `+0x5354` = 5): at 0 the set-up (the placement `FUN_001a7b58`, the
stance, the director's mode 4, the wind root) and the jingle `FUN_001a7cc8` (in a player's bout: the on-memory BGM 0x149 at the
level 0.63, or in the modes 1 / 0x1b with `DAT_0041a7f0` the stream 0x17c; `05` 5.1 "The battle's BGM"); at 8 the system
sound 0x1c (`FUN_0027ca38(0x1c, 0)`); at 0x47 entry 1 of the player's opponent's own bank (`FUN_0027d1b0(0, f, 1)`: the computer's
fighter `DAT_00419dcc`, or with `DAT_00419d12` set the incumbent `DAT_00419dd4`'s opponent `+0x22cc`; `05` 5.3); at 0x5b both
fighters' eyelids shut (`FUN_001d4168(f, 0)`).  The two sounds need a player's bout without the lock (`DAT_00419d1c` = 0,
`DAT_00419d4c` = 0) outside the modes 7 / 10 / 0xf / 0x10 / 0x13, versus with the task kind 1 and Legend with `DAT_0041a7f0`; the
fighters show and the eyelids shut outside the same modes and, in mode 1, without a boss.  **The task**: state 0 runs 41 steps (its
step 0 starts the screen's sprite sub-task 0x4c4d70, below); state 1 counts two a step and from its step 163 on checks the
stage's ready count `DAT_00419c9c` >= 3, no lock, both fighters' files (`+0x2340`, `+0x5360` = 5 or phase 0x17) and, in the modes 1 /
0x1b with `DAT_0041a7f0`, the end of the stream 0x17c while the counter is at most 0x13e; state 2 sets the state word
`DAT_0042a5f4` to 2, then to 3 once the stage is in (`FUN_001ea5d0`) and camera slot 8's flag `+0x8c` is set (`FUN_00224458`; the
modes 10 / 0x10 / 0x13 `FUN_0028e958` instead) and `FUN_001a1d28` holds, setting both fighters' `+0x4424` = 20.0 outside mode 0x13,
then exits (word 0, kind -1).  The scene step ends the load at the first frame the word is 0 or at least 3 (the lock holds it): the
intro flag off, both fighters shown, profile 1 with the counter at -1, phase 6 (`sc3_battle_start`) for the battle kinds 0 / 5, else
phase 1.  In a frame the scene step runs before the task.  **Captured** (a Standard battle and an attract bout): the counter starts
20 / 31 frames into the load and passes 0x47 and 0x5b, the word is 2 at the task's step 165 and 3 at 171 (camera slot 8's flag comes
5 frames after the ready count goes 3 -> 5, which it does in the frame of the word 2: the stage loader runs after the loading
task in a frame [C capture, both files; C live 2026-12-11]), phase 6 / 1 at the load's frame 172.  Two later captures
(`tools/intro_capture.py`: `intro_standard3.json`, `intro_attract1.json`, 2026-12-23; the counter from frame 16 / 51) hold every one of
their 172 frames as the port runs them: the counter, the state word, the stage's ready count and the phase
(`test_battle_load.gd`, `SC3_LOAD_CAPTURE`) [C capture].  A read inside the tick shows the phase time -1 and the counter one on (0 while a
fighter is not ready): the step counts first and puts -1 back after [C code].  The stage's node-record tasks
are born and run from step 165, the stage model is drawn (its transform stream run) from 171 (`formats/stage-geometry.md` 3.1
"The stage's clocks in a battle load").  **The port** (`engine/battle_load.gd`, run by
`RoundFlow.step`; the viewer starts a game-flow bout with it, but the attract's and a continue's) has its files in before the bout: the fighters are ready at
frame 0, so the counter is the task's frame; the stage loader waits for the state word as the game's, after the task in a frame
(state 5 at step 165), and the cameras' read into slot 8 takes its 5 frames, so the word is 3 at the task's step 171 and the
battle goes on at frame 172, as in the game [C on the test `test_battle_load.gd`; corrected 2026-11-24: "frame 167, 5 frames
before the game's" before; corrected 2026-12-11: the loader ran before the task, its state 5 at 166].  The viewer holds the
stage's tasks until the loader's state 5 (`BattleLoad.stage_in`) and the model's draw until the word 3 (`BattleLoad.stage_shown`;
`BoutViewer._stage_clock`, `tests/test_stage_clock.gd`; corrected 2026-12-11: the whole stage ran from the load's frame 0).  The counter's frame 0 stops each
present side's sounds (`FUN_0027c7e0(side, 2, 0)` [B03]: its groups, voice stream, sequences and lip sync), which the port has
no need of: each bout is a new viewer scene whose players start empty.  Not modelled: `FUN_0012ac70` (class
0x4bd4b0), which makes the bout's camera task, with its flag `DAT_00398f51` (the port's bouts run that order throughout: `05` 3.2 "The
frame's order" [corrected 2026-12-24: "the render task"]) and `0x398f5c`, and at the end the sound driver's mode `FUN_0027d8b0` (`FUN_002731e0(2)` when
`DAT_00437954` is 1) and the bus 1's FX send `FUN_002799a8` (the stage's reverb depth / 100, else 0.1): the port has neither
the GS / IOP plumbing nor an FX model [C code, B03].  It plays the system sound 0x1c at 8 (`RoundFlow.key_system`, the system bank
`05` 5.3; ported 2026-11-23), entry 1 at 0x47 and shuts the eyelids at 0x5b, and plays the music: the level 0 at the set-up, the
jingle or the stream 0x17c at counter 0, the stage's track at the end (`Bgm`, `05` 5.1; ported 2026-11-23; the stream wait reads
`Bgm.busy`), and the VS set-up with the lift (below); the attract's bouts load too and go on to phase 1, whose frame 0 gives
the demo its infinite life (2026-11-24; corrected: earlier "the port's attract bouts skip the load": they started in the fight and
never had it).  Not ported: the sound resets.
The stage's load task (B03 0x1e9850 -> FUN_00223da0 -> FUN_00223e18) also loads the bout's intro camera track, the a4 file after the
stage's, in scene 8 when `DAT_00419702` is 0, 2 or 3, without asking whether the slot holds one, and `sc3_olk_read` (0x151518) never
returns from a file of size 0.  Seven of the 65 stage files have no track after them (0449, 0456, 0463, 0495, 0660, 0674, 0688): a bout
forced onto one of them stays on the load screen [C code; C state for 0449 and 0660: loaded with a neighbour's track lent to their
slot, both stages play], so the arcade never picks them for such a bout [L].
**The screen** [C code, 2026-11-23; corrected: earlier "the loading screen's sprite 0x2a" and "the BGM start `FUN_001ebb38`"]: the
task's creation `FUN_001eb210` calls `FUN_001ebb38(-1)`, which loads a **VS picture** (a2 slot 0x35 = a2/0053, a 640 x 448 T8
texture: the VS emblem on a pillar between two arches; in mode 1 battle 9 (`DAT_00419d20`) 0x47 = a2/0071 and battle 8 0x48 = a2/0072,
two darker variants; in mode 0x1b 0x47 when `DAT_0041a7f0` is set; else 0x35) into the pool `DAT_0041b1e4` (`sc3_load_olk_slot`
archive 3, unless that slot is already in, `DAT_0041a688`); the state 0's step 0 starts the sprite sub-task 0x4c4d70 (init
`FUN_001eb768`: sprite 0x2a of that pool, centred at (320, 224), scale 1, z 10.0, colour 0xffffffff; it is art for a 16:9 screen,
drawn 1.2444 times as wide on a 4:3 one, `05` 4.2 [corrected 2026-12-25]), the picture, which lives with the task.  State 1 draws `FUN_00192280(608.0, 400.0, 0)` = `FUN_00191e70(2, ..)`: text 0x600014c NOW LOADING right-aligned on
(608, 400), pulsing with (sin(0.02 t turns) + 1) / 2 (`05` 4.1 "NOW LOADING"; corrected 2026-11-27: earlier "its grey pulsing with
(sin(0.02 t) + 1) / 2 and 0.875 of it as alpha"), only with the profile 4 or in the modes 7 / 10 / 0x10 / 0x13 (0x14 when
`DAT_00419d24` is not 1) and `DAT_0041ad74` clear: never in the arcade's battles.  The port (`BattleLoad.picture` / `showing` /
`loading_text`, the viewer's `LoadScreen` on `screens.glb`; 2026-11-23) draws the picture while the task lives and NOW LOADING by the
rule.  Counter 0's **VS set-up** in front of the picture
[C code, B03 0x1a7e70 = A10 `FUN_001a7e30`'s case 2, 2026-11-24; C capture `vs_load1.json`, a Standard battle; corrected: earlier "the
light dimmed" and "a call with 2.27 [its role: not read]"]: the battle counts `FUN_001aa890` (each side's `+0x39a8` += 1 when its
`+0x22c6` is 0, `+0x39ac` too with `DAT_00419d12` set; mode 0xf counts both sides, the modes 0x15 / 0x16 none); the **wind root's**
scale `DAT_0042a7f0 + 0x54` = 0.2 (`FUN_0012f658(0.2, 0, 128)`, back to 1.0 at the load's end); the VS draw mode `DAT_00391a8c` = 1
(each model's draw is tagged so that the picture fills only the pixels no fighter covers [L: the tagging was not traced]); the
director's mode 4 with sub-camera 5 alone, a fresh AttentionCamera (`FUN_00227728(0, 16.0, 0x445820, 5, 1, 0)`) whose target is
(0, 2.27, 0) (vtable +0x8c), its angles 0 and its distance 1.43 (`FUN_00133aa0`): the eye (0, 2.27, 1.43) looking down -z [C capture];
the light table a2/0003 (`FUN_001ea6a8(1)`: `sc3_container_chunk(DAT_00429e30, 1)` on the boot's bare table, whose word +8 is 0,
so "chunk 1" is the table itself; the boot loader `FUN_001e3490` reads it as archive 3 slot 3, beside a5/0000, 0002, 0003; through
`FUN_0022b770`; the stage's own table, chunk 2, comes back at the stage load, `sc3_stage_load_task`'s case 3 (`FUN_001e9d38`
[B03 0x1e9850]: in scene 8 it waits for the loading task's word `DAT_0042a5f4` (`FUN_001eb200` [B03 0x1ead18]) to be 0 or 2 and
above, then the stage's model task STG_MDL, the list's reset `FUN_00144a58`, the node records' tasks `FUN_00117318` (the meteor and
its MeteoSun, the lightning's LgtLight, ...) and `FUN_001e9c88(1)` [B03 0x1e97a0]: the collision table and the light table, with the
VS draw mode still on; the word is 2 at the loading task's step 165 of the load's 172 [C capture, above]), and once more at the
load's end (`FUN_0022b770` on chunk 2 of B03 `DAT_0041aa94`), which refills the light pool in the same order, so the light tasks keep
their lights (`formats/stage-geometry.md` 3.3 "Meteor strike") [C code, B03 0x1e9850 / 0x1e97a0 / 0x1a7e70, 2026-12-10; corrected:
earlier "back at the load's end" alone]; the VS fighters are drawn with the stage's table in the load's last frames [C live 2026-12-11, `work/captures/vs_states1`: two PCSX2 save states of an attract load (Zasalamel 36 k4 vs Setsuka 34 k3), at the load's vsync 150 and 4 vsyncs after the word 2: the channels' evaluated blocks hold the VS table in the first, the stage's in the second, and so do the fighters' VU1 packets in both buffers (`tools/light_packets.py`); the port's blocks on the same pair and stage hold the same colours and ambient in both (the first colour aside, which the stage's fader moves frame by frame); on that stage the fighters' pixels move by 7 .. 14 of 255 on average, their mean by under 1; how far follows the stage's lights; corrected: earlier "not checked live"]); per fighter in the battle (`+0x2340`): shown (bVar9), its
**stand** `FUN_001a7b58` (the table `DAT_00422390` [B03 0x421d90] by the fighter id `+0x2322` - 1, an id above 0x30 less 0x11,
`+0x2320` = 0x25 taking that id's row: per side (x, y, z, facing), y 2.03 .. 2.15, put with `FUN_001e3818`), the values 7 = 0 and
8 = 3 (mode 4), `FUN_001e3d88` (the fighter's reset, which writes them back to 1 / 1; the VS clips then write 0 / 2, the
capture's values at the counter's 0, `06` 2.2 "The fighter's reset"), the side's sound stop `FUN_0027cd98(side, 2, 0)`, the **common KH11** (a5/0000 chunk 0) as its table
`+0x5264`'s and bank 2 the common pack's, then the motions 0 / -1: in scene 8 under the profile 2 the common script picks each
fighter's VS pose (Zasalamel 36 motion 4, clip 0x1402; Raphael 21 motion 5, clip 0x13e7: the clips of the select's bank, a2/0037's
MOTION chunk), its first frame one frame after the set-up [C capture; corrected 2026-12-11: ids 36 / 21 were called Kilik and
Yun-seong].  The side picks the motion, the fighter the clip [C code, a5/0000's scripts, 2026-12-11]: motion 0 takes 4 / 5 by the
side (query 24, `SLOT_IS` 0 / 1; 6 / 7 for the women, query 0x59), and motions 4 / 5 differ only in the order of their two hand
shapes (command 40) and their next pose (9 / 10, themselves equal but for their own loop); their start calls script 2, whose
`START_SUB_CLIP` (command 12, player 1) puts the clip of the fighter's resource id (query 107: Mitsurugi 1 0x13e1, Raphael 21 0x13e7,
Zasalamel 36 0x1402, ...), one clip whatever the side, so a mirror match shows one pose twice, turned only by the two stands'
facings [C code; a mirror match's VS picture of a save state shows the port's, by eye, `work/captures/states_flow/vs_*.p2s`, 2026-12-25].  Nothing mirrors P2: in the capture the stands turn the roots a little toward
each other (P1's z axis (0.063, 0, 0.998), P2's (-0.125, 0, 0.992), plain turns), while the clips turn both chests the same way,
toward +x (mune1's z (0.39, -0.01, 0.92) for Zasalamel on P1, (0.41, -0.03, 0.91) for Raphael on P2), and the window shot
`vs_shots1/load_100.png` shows Cervantes on P2 as the port draws him (the pistol to the right, the long sword to the upper left)
[C capture + shot].  The port's slots 0 .. 4 (placement, root, mune1, mune2, kubi) equal the capture's on both sides at the
counters 10 / 40 / 79 / 110 within 1 mm and 0.002 [C, 2026-12-11].  While a fighter is not ready, `FUN_001a7b58` puts both
every frame at the **waiting stand**: x -/+ 0.47 (P1 facing 0, P2 -0), z 0, y 2.15 drawn, 12.15 hidden.  The task's state word 3
lifts both to y 20 (`+0x4424`) outside mode 0x13; phase 6's frame 0 (the match reset `FUN_001aeef8`, `FUN_001e1ed8`) gives each
fighter its own KH11 back [C capture].  The world does not run from the load's set-up to phase 7 (`06` 8: `DAT_00419d10`), so the
stands hold [C capture: the stands unmoved through the load].  The load's end starts the stage BGM (`FUN_0027cec8(DAT_00419c88)`)
with phase 6 [C code; ported, `05` 5.1].  **The port** (`BattleLoad._vs_setup` / `vs_place` / `battle_counts`, `FighterMotion.put`
= `FUN_001e3818`, `RoundFlow.match_reset` / `restart_fighter`, `ThrowCamera.vs_start`; the viewer's `BattleLoadView.vs_scene`: the fighters
alone on their render layer before the picture on a quad behind them, the stage, its filter and haze hidden, the VS light table of
`screens.glb` (`extras.sc3_lights`) from the set-up to the stage load (`BattleLoad.stage_in`, `BoutViewer._stage_in`: the stage's
table, its meteors and LgtLight made then), the stage's table again at the end [C capture 2026-12-23, two attract
loads frame by frame, `load_tasks0344.json` / `load_tasks0324.json`: the fighters' channels hold the VS table (channel 1 / 2: AMBIENT, CONSTANT,
two directional and four spots, A-SPEC; no light of type 1) from the set-up until the case-3 frame, when the lists are reset and
filled with the stage's, which they keep to the load's end and into the fight]; `LoadScreen` draws only the bars outside the 4:3 frame and NOW
LOADING; 2026-11-24) [C on `test_battle_load.gd` / `test_throw_camera.gd`; the VS poses with `select_motions.glb`].  Not ported:
`FUN_0027cd98`, `FUN_001cfde0` (in `FUN_001e3818`), the draw-mode tagging (the port's layers stand for it [L]).
**The VS texts** [C code, B03 FUN_0019fd40 = A10 FUN_0019fd00, 2026-11-24; C capture: the window shots of an attract bout's load (the title,
the names, the logo, `work/captures/vs_shots1`, the live tasks `vs_tasks1.json`); corrected: earlier the VS screen was taken to hold the picture alone]: scene 8's case 2
(FUN_001a7e70) calls it every frame once the stage is in (`DAT_0041a6d0`), after the not-shown jingle block and before the dim's wait, so
from the load's first frame to the frame that ends it, the fighters ready or not (case 4, the profile 4's step, calls it too: unreachable, the profile 4 is only set for the game mode 0x13, which no code of
A10 or B03 stores, 2.3 [C code]).
* **The title** (skipped while the curtain closes, FUN_001f1068() = 1, or while the white fade's copy word DAT_0041a774 is 1; the names
  then draw whatever the mode): after the reset and `$P1`, an attract bout (`DAT_00419d1c` 1 .. 2) shows DEMONSTRATION (text 0x6000148;
  with the mode 0x13 nothing and no names), else by the mode copy `DAT_00419e48` [A10] (FUN_001a8b10's copy of the mode `DAT_00419d1e`):
  1 STANDARD MODE (0x6000001) over STAGE %d (0x60000b4, the battle `DAT_00419d20`) or FINAL STAGE (0x60000bd) at battle 9, 0xd VERSUS,
  0x1a TRAINING MODE, 0x1b LEGEND MODE (0x6000003) over FINAL BATTLE (0x60000a5) when FUN_001a1e18(1) (battle > 7) or BATTLE %d
  (0x60000c2); 7 / 10 / 0x10 / 0x13 nothing and no names; 3 / 8 / 0xb / 0x12 / 0x15 / 0x16 / 0x19 text 0 (bank 0's string 0: the console's
  modes, whose titles its own `FUN_0019d220` takes from its text bank 4: 3 / 0xd the plain versus, 8 the free training, 0xb the
  theatre's fights, 0x12 the story, 0x15 / 0x16 the two competitions, 0x19 the special versus, 1 the created fighters' battle, 0x14 the
  arena, and 7, without names, the tutorial [C code, SLUS_212.16; C live, the strings read from its memory, 2026-12-25]); 0x14 text 0 (with `DAT_00419d24` = 1 the STAGE %d line and the names too); any other mode `$m#z#C` (1, 1, white) and
  STAGE %d centred on (320, 30), without shadows. A line is the medium font centred on x 320 (title y 30, subtitle y 60): white at priority
  3, then under `$b1` three black copies at priority 2 scaled 1.01 / 1.03 / 1.05, 2 / 4 / 7 px lower, the colour words 0xd8000000 /
  0x80000000 / 0x20000000.
* **The names**, per side from a reset (`$P1$m`): in versus the incumbent's win count (`+0x51e8`, at most 999) as `%d WIN` / `WINS` centred on
  (120 / 520, 300); then the fighter's hand-kerned profile name (FUN_001f0b20, `+0x2320`; the Legend record's name FUN_002ffac8 for id 0x80,
  the computer's side while `DAT_0041a1f0` [B03] is set) in the large font at 0.65 centred on (160 / 480, 379), y 299 when a boss fights
  (FUN_0022c100). FUN_001f0c90 mode 1 measures `$l#z$P1/%s`, takes half the width off x and half the height off y; a name whose half width
  crosses x 296 / 344 moves out, and one that then crosses x 20 / 620 is squeezed to 276 px at x 158 / 482. It draws four times: palette 0xe
  with (1.25, 1.125, 1, 1), then palette 0xc black at alpha 0.75 / 0.4 / 0.2, 1 / 2 / 4 steps of 2 px outward and 2 / 4 / 7 px lower.
* **The logo** (with side 0's names): the scene task's `+0x2c` steps by 0.016666666 modulo 1 (FUN_0012f688), p = 0.75 + 0.25 sin(`+0x2c` turns);
  SOULCALIBUR III (B03 0x4c1320, kerned, the numeral glyph 2) in the small font centred on (320, 432.25) additive (`$b2`, colour (1.5, 1.55,
  1.75, 0.2 p)), on (322, 434) blended ((1.2, 1.25, 0.9, 0.85 p)), and black at 0.45 p on (322 +- 4 p, 435).
* Each fighter's eye target `+0x44d0` = (the opponent's slot-5 position x 1.0999999, its y + 0.099999994 + 20, 0.29999998) on every call (the VS
  set-up's eye mode 3 takes it).
* **The port** (`engine/vs_texts.gd` `VsTexts`, `BattleLoad.vs` / `RoundFlow.load_vs`; the viewer appends its runs to the round's texts, the
  picture on the load screen below them; the Legend record's name from the run's panel): `tests/test_vs_texts.gd`; the window shot of the game's
  VS screen and the port's render agree in the title, the names (x, y, size) and the logo [C capture]. The 16:9 places (x 191.42 / 448.58, FUN_0012cfb8)
  are the renderer's wide-screen type, which the remake has nowhere (its 4:3 fit, as in the HUD and the windows; the captured game draws the 4:3 ones) [C capture];
  the title's text 0 (the modes 3 / 8 / 0xb / 0x12 / 0x15 / 0x16 / 0x19 and 0x14) is drawn by no mode the arcade stores [C code, 2.3].
**The battle start** [C code, 2026-11-22; B03 addresses]: every battle runs phase 6 -> 7 -> 1; `fighter+0x231c` is the entrance flag
(1 or -1: the fighter still has to enter; 0: done; nothing tells 1 from -1: every reader tests it against 0 [C code, 2026-12-25]).
**Phase 6, the stage intro** (`sc3_phase6_handler` 0x1a9788): at its frame 0 it sets both flags to 1 in the modes 1 / 3 / 0xb / 0xd
/ 0xf / 0x12 / 0x15 / 0x16 / 0x19 (versus included), to 0 in 0x13, in Legend the human's from `FUN_00301c88(0)` and the computer's to
1; it starts the camera director in mode 1 (the stage intro on the a4 camera tracks, `formats/model.md` 9) and gives both fighters
motion slot 0 (`FUN_001e1c20`).  At frame 1 the first flag still at 1 becomes -1.  At frame 40 the narrator speaks
(`FUN_00276d60(n, 1)`: voice.afs entry 24800 + n, the English narrator's `ve_nar_*` files): the computer side's own pair
`n = 0x1c + 2 x id + rand(2)` when its fighter `DAT_004197cc` has the byte 7 of its record `+0x234c` = 2 (`FUN_001b1c38`) and is
not Hwang 9, Inferno 0x13, Li Long 0x1e or Amy 0x30, else one of eight generic lines `n = 0x16 + rand(8)` (always so with the flag
`DAT_00419712` set and in the modes 0xb / 0xf / 0x16).  The generic lines are the entries 24822 .. 24829, the
own pairs start at 24830 (Mitsurugi's 24830 / 24831), a pair a fighter, with empty unnamed entries at the ids that have no
fighter and at Hwang's first, Inferno's and Li Long's, the code's exceptions (Amy's 24924 is a title call) [C data, voice.afs's
names, 2026-12-11].  The remake runs it on the records' class byte (`FighterInfo`, `04` 2.3; before 2026-12-11 its record held 0:
only the generic lines) [the lines not heard].  Every frame it draws the stage's music title right-aligned at x = 620
behind a note glyph (the system font, format 0x4c1dd0): the text of the table 0x4c26c0 (26 ids out of 0x6000159 .. 0x6000171, entry 0
CONFRONTATION ... entry 25 WORLD DISTORTION) at `DAT_0041968c` < 26 (the stage id [L]: entry 0x0b, the final Indian Port, is SAIL OVER THE STORM,
0x19 Chaos is WORLD DISTORTION), NOTHING TO LOSE (0x6000172) in mode 0x12's case (`FUN_00198f28`).  Once both fighters are ready
(`+0x3de4` = 1) and no challenger waits, the phase ends at frame 360 (`DAT_00419730` = 0x168); after frame 10 the human side's Start
skips it (`FUN_001b0b00`: PRESS START BUTTON TO SKIP, text 199, blinking at (320, 420)).  Then phase 7.
**Phase 7, the entrances** (`sc3_phase7_handler` 0x1a9d30): 480 frames (0x1e0).  The fighters whose flag is not 0 enter one after
the other, side 0 first (`FUN_001a9ce0`): the entering fighter takes motion slot 1, the other slot 0; the director turns to it in
mode 2; in Legend its skills show under the title SKILL: at (32 or 378, 32), the task `DispSkil` (`06` 12.1; corrected 2026-12-25: not a `Karman` panel).  After 240 frames the fighter's flag goes to 0 and the next one enters;
with none left the counter jumps to 480.  Start skips (both flags 0).  At frame 480 -> phase 1, the round intro (its camera: the
director's mode 3, the great camera, handed back to the GameCamera over its frames 60 .. 119; `05` 3.2 "Mode 3") [C code; C
capture `intro_standard1.json`].  So both fighters
enter at the start of every battle of the modes above, and after a continue (phase 0xa -> 7, no phase 6) only the continuing player.
**Phase 0xa, the reload** (`FUN_001a9410` 0x1a9410): it ends in the phase its caller passed (`sc3_battle_set_phase(10, next, ...)`,
`DAT_0041a0d0`).  It loads only when the next phase is 0x13 / 0x14 or a fighter needs new files (`FUN_001e88c0`: the console modes'
cases, mode 6's computer side, and the fighter ids 0x18 / 0x25, Olcadan being the random fighter of `04` 2.2.1); else it goes on at
once.  A load closes the curtain when the colour fade's share `DAT_0041a74c` is 0 (`FUN_001f1b20`, docs/05 3.3 "The curtain"; the
word `DAT_0041a760` -1 when nothing loads), fades in from the colour at its end while the share is above 0, recreates the shadow task, resets both fighters
(`FUN_001d68f0`) and stops both voice channels, then waits until both fighters are ready (`sc3_fighter_ready`) and, before phase 7,
until the entering fighters' voice data is in (`FUN_0027c8e8`).  Between two rounds of Olcadan it runs in the port too, frame by
frame as captured (`05` 3.3 "Phase 0xa", `04` 2.2.1 "Olcadan's reload") [C code + C capture `reload_standard1.json`, 2026-12-23];
the continue's way to phase 7 is `GameFlow`'s: a new bout, whose load picks for Olcadan as the reload does.
**The continue** (phase 8, `FUN_001ae378`): CONTINUE? (text `0x60000ba` = 185) and the count at (320, 300 / 360); the counter
`+0x39c0` starts at 10 with its frame counter `+0x39c4` and the button lock `DAT_005231cc` at 0 (`FUN_001ae248`), and `FUN_001ae260`
counts `+0x39c4` down each frame: below 0 it goes back to 90 and the count steps (so the first frame shows 9 and each number stays
91 frames) and the lock to 10; once the lock is below 0, a button (`0x3a0`, the pressed bits) with the count below 8 sets `+0x39c4`
to 0, stepping the count on that frame [C code, 2026-11-23; corrected: earlier "steps every 90 frames"]; the announcer calls each
number (`FUN_0027c480(n + 1)`); below 0 (frame 911 without a button) -> phase 9.  **The continue itself** [C code,
2026-11-22; corrected: earlier "`FUN_0019d3b0` -> `sc3_start_battle(2, -1, 1)` [L]", but `FUN_0019d3b0` is a callback of the
character select's `CHRSELE` tables 0x44574c / 0x445784]: phase 8 gives the loser the offer `+0x39b4` = 1; a coin re-arms the count
to 10 (`FUN_00271a08(side)` reads the side's credit byte `DAT_004e4b08[side]`); a start with a credit in the overlay (below) calls the
join `FUN_0019ea20`, which with the offer set and phase 8 running counts the continue (`+0x39bc` + 1), clears the side's two records
`+0x51c0` / `+0x51e8` (`FUN_001e5960` / `FUN_001e5980`) and the bookkeeping counts it (`FUN_0026bb20(0x455980, 2)`); then with
CHARACTER CHANGE AT CONTINUE off (`DAT_00437908` = the setting `DAT_0055b761`, the default) it marks the fighter for an entrance
(`+0x231c` = -1) and calls `sc3_battle_set_phase(10, 7, 1)`: the reload phase, then phase 7, then the round intro, against the same
opponent with the same stage (the course caches, `04` 2.2.3); with the setting on it calls `sc3_start_battle(2, -1, 0)`, so the player
picks a fighter again in the select of scene 0x0b, whose dim begins in the start's own frame (`05` 5.1 "When a scene's music starts").  The join clears the offer either way.  An offer outside phase 8 is the versus
loser's `VERSUS CONTINUE?`: its start is a new challenge (`FUN_0019e7f8`).
**The picture behind it is the bout, which goes on** [C code; C capture, 2026-12-24, `camera_scenes1.json`: both fighters' matrix arrays
change on every frame of the count]: phase 8's frame 0 turns both fighters' drawing on, places them again when the loser hangs over a
void (`+0x23a2`), puts the HUD off (`DAT_00419818` = 0) and starts the camera mode 6 on the loser, which circles it (`05` 3.2); phase 9
fades over the same view.  Ported (2026-12-24): the bout stays on the screen under both phases
(`GameFlow.live_bout` / `runs_on`, `RoundFlow.continue_stand`, `BoutCameras._stop_camera`), `tests/test_live_bout.gd` [corrected:
the port showed the bout's last frame, darkened].
**The scene's end** stops the bout: from `sc3_scene_goto`'s frame on neither fighter moves, and the dim holds the last picture on the
display (`05` 3.3) [C capture, 2026-12-25, `dim_attract1.json`], so the viewer ticks no more once `RoundFlow.left` is set.
**The game over** (phase 9, `FUN_001ae680`): a 30-frame fade, `FUN_0019bf68(0)`, scene 0x10 (the password screen, whose countdown
ends in scene 0x0a).
**Scene 0x10's picture** [C code + data, 2026-12-25; B03]: its init `FUN_0019bf88` loads a full-screen picture by the kind
`DAT_00522ad8`, which `FUN_0019bf68(kind)` sets: 0 -> a2 slot 0x32 (a2/0050, Soul Calibur over blue crystals), 1 -> 0x33 (0051, both swords
in flames), 2 -> 0x34 (0052), 3 -> 0x45 (0069), 4 -> 0x46 (0070).  The update's frame 0 puts it up through `FUN_001eab38` as the logos
(widened on a 4:3 screen, `05` 4.2) and fades in from black over 30 frames; every frame lays a black band over all of it
(`FUN_001234e0(0, 0, 0.12, 640, 448, 0x88000000, 0x44)`: alpha 0x44 of the GS's 0x80, so 0.47 of the picture is left), under the texts.  The arcade reaches two kinds: 0 after a game over (phase 9)
and 1 after a cleared run (both calls of `sc3_round_end_decide`); 2 .. 4 have no caller.  In the remake `GameFlow.OVER_PICTURES` by
`password_kind` [corrected: the port stood on an empty screen]; the port's picture agrees with the game's of a lost run within 2 levels in
the median [C capture, `work/captures/game_over/game_over.png`].  After a cleared run the captured game (`game_over_cleared/cleared.png`
of `tools/credit_capture.py capture --state`) shows 0051 under the same band with the password, its 2D code and three windows of help
instead of the GAME OVER letters: the operator's BARCODE & PASSWORD is on, so `FUN_0029d0d8` sets `DAT_00469035` and `FUN_001ae5c8` gives the
scene 0x1518 frames, no music and no letters.  The service is gone and the remake leaves the password out: it plays the branch of the setting
off (600 frames, file 0x14f, the letters).  Its picture agrees with the captured one within 3 levels in the median above the windows [C
capture, 2026-12-25].
**A challenger** (the join `FUN_0019ea20` -> `FUN_0019e7f8` sets `DAT_0041974c`): scene 8's `FUN_001a88d8` stops the bout's rules, not the
fighters: its frame 0 clears both sides' input flag 0x1e, plays the sound 0x158, puts the HUD's life feed off and in the phases 2 and 3 starts the
camera mode 8 on the player `DAT_004197d4` unless it hangs over a void; the phase counter runs on and both fighters stay in motion [C code; C capture, 2026-12-24,
`camera_scenes1.json`: their arrays change on every frame of the window; corrected: "both fighters frozen"].  The phases go on under the
result lock `DAT_0041974c`, which each reads itself: phase 5 (0x1ade70) runs its frame 0 without its fades and then holds, with no skip
and no end.  Ported (2026-12-24): the stopped bout stays on the screen until the versus battle's scene (`Bout.challenged` /
`challenge_over`, `RoundFlow.challenge_stop`), `tests/test_live_bout.gd` [corrected: the port showed its last frame].  The interrupted game is counted by mode in the bookkeeping block 0x455980
(1 Standard, 2 Standard after a continue, 3 training, 4 Legend) and 0x14a frames after the window's first starts the versus battle
(`sc3_start_battle(-1, -1, 0)`; `music_scenes2.json`: 14669 -> 14999 [C capture; corrected: the port's window was a frame short]).  At the mode select (`sc3_modeselect_versus_join`, B03 0x293c08) the menu stands while its count
runs and the versus battle starts once the count is past 0x77 (`sc3_start_battle(2, -1, 0)`); both, and the select's join
`FUN_00261418`, start the NEW CHALLENGER!! banner `FUN_001f87d8` (docs/05 4.5) [C code, 2026-11-24].  **In the select** (scene
0x0b) the join calls `FUN_0019e7f8(0, 0)`: no challenger's window and no sliders; outside mode 0xd it keeps the game
(`FUN_001a20d8`), sets mode 0xd and the match set-up `FUN_001a0868`, and the pause controller's reset with the argument 2 (`FUN_001995d0(0x419754, 2)`:
its state word 0, then case 2 of the table B03 0x4c0a40 picks `FUN_00253ea8`'s word `DAT_004550f8` by the mode; no case stores a
state but 4, case 3's in mode 0x10, so the controller never reaches the states 1 / 2 / 3 / 7 / 9 that pause a fighter [C code, 2026-12-07; corrected:
"the pause controller's state 2"]); then `FUN_001af708` makes both sides human and the running select restarts as a
versus pick (`FUN_00261418`, `04` 2.2.2 "The side states") [C code, 2026-11-24].  **What is kept** (`FUN_001a20d8`, the
resumption word `DAT_0041984c`): in a bout the game's mode (the attract's 9 gives 0xd, none); at the mode select none (0xd); in
the select only a Standard run that has begun (mode 1 with the human's `+0x3de8`, which the select's exit `FUN_00264ac8` sets in
mode 1 and the mode select's set-up clears: a continue's re-pick with CHARACTER CHANGE AT CONTINUE), so a challenge at the first
pick of a Standard, training or Legend game ends that game and the versus winner goes to the mode select [C code, 2026-11-24].
The remake takes the select's join until its exit (`GameFlow._select_join`, `_keep_game`); a start pressed during the exit is kept
for scene 8 by the overlay's gate (2.4 "The gate") [C code; corrected 2026-12-25: "the port takes no start there [L]"].
**The credit overlay** `sc3_hud_credit_prompts` (0x19d998 [0x19d990]) [C code, B03, 2026-11-24; corrected: earlier read as a
list of strings]: `FUN_0019e5e8` calls it for P1, then P2, from the scene manager `FUN_00192768` every frame, before the scene's
tasks.  Its layout word `DAT_00522af0` (the match reset `sc3_match_state_reset` sets 1) persists across frames:
* the scenes 0 1 2 5 9 0xe 0x10 0x11 0x12 0x14 0x21 .. 0x23 0x31 0x32 0x35 .. 0x37 set layout 1 and draw nothing; 0xc and 0x1e draw
  nothing and keep it; 6 / 0xa / 0xd / 0x1d / 0x24 take no start while `FUN_001a61f8` reports a fade (the goto's dim, a colour fade
  at 0.7999999523 or more, or brightness 0); the battle scenes 7 / 8 / 0xb set layout 4 in a player's battle (battle kind
  `DAT_0041971c` 0; the ranking's set-up writes 6, an attract bout its kind) and 1 otherwise; every other scene takes no start;
* the blink: a line is shown while the vsync count `DAT_00398f88 & 0x3f` < 0x30; the texts step every 64 frames
  (`(count >> 6) & 3`, the turns `(count >> 6) & 1`); the count is the vblank handler's (`FUN_0012cfd0` [B03], an interrupt
  handler: it reads `GS_CSR` and ends with `EI`), so it goes on while a load stalls the main loop [C code, 2026-11-24];
* a side that plays (`+0x22c6` 0: the player's side, both in a versus select and bout; phase 8's continuing side only up to the
  phase's frame 10, `DAT_0041972c`, which the overlay, called before the update, reads as the last update's) draws its status while the HUD flag `DAT_00419818` is set: `STAGE %d %s` with the run time (mode 1, `FUN_001ea228`:
  format 0x4c4728 `%2d'%02d"%02d`, minutes, seconds, ticks x 100 / the ticks a second, `99'59"99` on overflow), in mode 0xd by its
  versus record's wins `+0x51e8` (0: a space, or `CHALLENGER` when the other side has won; 1: `CHAMPION 1 WIN`; more:
  `CHAMPION %d WINS`, at most 999), training's hints 0x600006b / 0x6000056 in turn in the blink (`" $P1%s$P0"`), Legend's
  `VS LEGEND!!` (a boss rank `DAT_0041a1f0`) / `FINAL BATTLE` / `BATTLE %d`; nothing at the select and the mode select;
* a side that does not play: where its mode takes no join (`bVar4`: mode 1 only in the ending phase 0x19, the attract and versus
  never, training without CHALLENGER AT TRAINING `DAT_0055b767`, Legend without CHALLENGER AT LEGEND `DAT_0055b768`, any other mode,
  0 at the mode select after a join included, always) it cycles [the credit, `CANNOT JOIN`, `PLEASE WAIT`, `CANNOT JOIN`] and clears
  its VERSUS CONTINUE offer; in the battle's waiting phases (`bVar10`: the phases 3 .. 5 once the result code is a loss 4 outside
  versus and Legend, 5 .. 9 or 0xb and on; phase 8 for the side that does not continue; the phases 9, 0x13 and 0x19) `PLEASE WAIT`;
  without a credit the start prompt (in turn with the credit in layout 4); with one `PRESS Pn START` (in layout 4 [the credit,
  `PRESS Pn START`, `TO JOIN IN`, `PRESS Pn START`]), and its start (pad `0x8000`) joins (`FUN_0019ea20` + `FUN_002716c8`; under
  EVENT MODE the other side joins too, mode 0xd and `sc3_start_battle(2)`: `GameFlow.event_join`), not while a challenger's window runs (`DAT_0041974c`) or the game is paused
  (`DAT_00419700`);
* layout 4 draws each line `#C%i` centred at the side's anchor (`+0x2350` / `+0x2354`: (140, 16), (500, 16)) and the versus loser's
  count `$s$P0#X#Y#CVERSUS CONTINUE? %d` (0x4c0ed0) at x 20 / 368, y 82 (48 in a Legend select), which `FUN_001ae260` steps here;
  no credit line;
* layout 3 (phase 8, `DAT_0041a0f8`): the continuing side, once it stops playing, shows text 0x147 (`PRESS START BUTTON`; the start
  prompt without a credit) centred at (320, 400), and only then takes its start: one up to the phase's frame 10 does nothing [C
  code; C capture `music_continue1.json`: starts after the frames 2, 9 and 10 ignored, after 11, 91, 93 and 95 taken; corrected:
  the port took one from the first frame on];
* layout 1: P1's call alone draws the start line `PRESS P1 START` / `PRESS P2 START` / `PRESS P1/P2 START` (PTR 0x421a80 by who has
  a credit), in turn with `DEMONSTRATION` (text 0x148) in an attract bout, centred at x 320, y 400 in scene 8, 334 in the title,
  408 in the ranking, 340 elsewhere; P2's call draws the credit line `#X#Y#C%s` at (640 - w - 16, 448 - h - 16).
**The gate** `DAT_00421a90` [B03; A10 0x422090] [C code; C capture `credit_gate1.json`, 2026-12-25]: while it is 0 (and the game is not paused,
`DAT_00419700`) `FUN_0019e5e8` calls neither side's overlay, so no line is drawn and no start taken; it only keeps the starts pressed meanwhile
(`DAT_00522af8` P1, `DAT_00522afc` P2, a coin in `DAT_00421a94`).  In the first frame with the gate on again it puts the kept starts back into
the pads' pressed words (`0x398494` / `0x398564`), for the overlay and for every task after it.  `FUN_0019e550` turns it on, `FUN_0019e560` off:
* off by `sc3_start_battle` (`FUN_0019d728`), on by the select's set-up (`FUN_0025fdd8`, at the end of the dim) and the mode select's (`FUN_00292fa8`).
  Every way into the select of the arcade goes through it: the other gotos of scene 0xb are the a3 scenes' (`sc3_eventctrl_task_update`,
  `FUN_0028df78`, mode 0x13) and ARENASEL's, which has no caller.  In the capture off for the frame of the mode's start and 31 of the dim;
* off by the frame of the last choice, which sets the select's state 0xb, the exit `FUN_00264ac8` from the next frame on; on by scene 8's
  init (`sc3_scene08_init_battle`), a frame after the scene word: 33 frames off in the capture, 32 of the select's and one of scene 8's;
* off when the load's state word leaves 1 (`sc3_stage_load_task`'s state 3, frame 165 of the load) and again at a player's load end, on at
  frame 3 of phase 6 (a player's bout) or of phase 1 (an attract bout);
* off in the last 5 frames of phase 1 (from frame 115, 150 in an attract bout), on at phase 2's frame 0;
* off in phase 0xa (one frame between two rounds, Olcadan's whole reload), on as it ends; on by the match reset.
In the capture P1's start, pressed during an attract bout's load, was kept for 8 frames and joined in the frame after the gate came on.
In the remake `GameFlow.gate` / `_gate_frame` and `RoundFlow.gate` run it: all 7 bouts and 6 round changes of the capture and the frames around
the select equal the port's (`tests/test_credit_prompts.gd`).
The game mode outside a game is the match reset's 1 (the boot, the ranking's set-up), so the title shows `CANNOT JOIN` for no side;
the versus end (`FUN_001ad1b8`) keeps mode 0xd at the champion's mode select, where the other side may join again.  Not traced: the
coin counter setting `FUN_00271698` (setting 4 of 0x45ef65; its 1 draws P1's credit bottom left and `sc3_format_join_prompt` as P1's
line) and the per-chute credit texts (coin mechanics, out of the remake's scope).
The scene manager `FUN_00192768` runs the overlay first in its frame (unless `FUN_0019a088`, the service check), before the
scene change, the screen's `FUN_001a5ec0` and the scene's task (whose update steps the goto's dim `FUN_001a60c8` and, in scene 8,
the challenger's window `FUN_001a88d8` from `sc3_scene08_update_battle`; at the mode select `sc3_modeselect_versus_join`): a
start the overlay takes therefore dims, and opens the window, in its own frame [C code, B03, 2026-11-24].
**In the remake** `remake/engine/credit_prompts.gd` (`CreditPrompts`, run by `GameFlow.overlay()` at the start of `GameFlow.step`,
before the screen's step and the scene's start or update, its runs drawn after the scene's texts; the bout's phase, result, HUD
flag, pause and run clock come in through `GameFlow.battle_words` = `CreditPrompts.words_of`) draws the overlay in the system font
with the game's layouts, texts and positions, and its starts (`GameFlow._overlay_starts`: the join outside a game, a challenge in
one; none while a scene change runs, but for the dim into an attract bout, whose scene 8 takes one [C code]) take its rule `CreditPrompts.joinable` / `GameFlow.can_challenge`; the pad lock bit 0x4000
and the Japanese 0.75 texts are not ported; the blink's vsync count `GameFlow.ticks` runs a frame a step and, in the arcade, also through the time its
frame loop drops, as the game's vblank handler does through a load's stall (`GameFlow.stall`); `tests/test_credit_prompts.gd`.  **Compared with the game** (2026-11-24,
`tools/credit_capture.py`) [C capture]: the layout word equals the remake's in every compared frame of `credit_standard1.json`
(52041 frames: the attract, the mode select, the select, a Standard run with a lost battle and its continue, its PLEASE WAIT, the
ending, the results) and `credit_standard2.json` (7311), from the first frame with a nonzero word (the boot's frames 0 .. 229 run
before the scene manager's first pass: the word stays 0); one poll of 52041 landed inside the next pass, after P1's call and
before P2's (phase 8's entry, 3), since PINE reads while the EE runs.  The window shots (`credit_shots*`) show the remake's lines,
texts and positions on the title (PRESS P1/P2 START at y 334, hidden in the blink's other part; FREE PLAY bottom right, not
blinking), an attract bout (y 400: the start line and DEMONSTRATION in turn), the ranking (y 408, no DEMONSTRATION: kind 6), the
mode select (P1 plays: nothing; P2's [credit, PRESS P2 START, TO JOIN IN, PRESS P2 START] at (500, 16)), the select, the fight
(STAGE n and the run time at (140, 16)), the continue (PRESS START BUTTON at (320, 400), PLEASE WAIT for P2), the last battle's
PLEASE WAIT and the ending's [credit, CANNOT JOIN, PLEASE WAIT, CANNOT JOIN].  The lines lie over the attract director's phase-1
bands (`demo_intro`), as in the remake.  A window shot right after a scene change shows the last scene's frame, since the load
stalls the main loop while the vsync count runs on (the first capture's title, attract and ranking shots).  The picture's own
effects reach the overlay: at an attract bout's cut from its intro to the fight the picture is a blend of the intro's last frame
(its bands without the 2D lines) over the new one, drawn over the overlay, whose lines show at about a sixth for a few frames
(`credit_shots2/demo_0`, 6 frames into phase 2) [C capture; the X-Fade, ported: docs/05 3.3 "The picture cross-fade"], and the
battle load's 60-frame X-Fade still shows its copy, the VS screen with its title, faintly in the intro's bands at frame 60
(`credit_shots3/demo_intro`) [C capture + save state, 2026-11-28; corrected: "one stage's glow, which samples the last frame's
copy, shows the bottom line faint, mirrored and blurred in the top band", docs/05 3.3 "Status of the open parts" (3)].  **The remake
leaves FREE PLAY out** (2026-12-12, a choice of the port, not the game's): it is always free to play, so under free play
`CreditPrompts.credit_text` is a blank, the bottom-right credit line is not drawn and the side lines' credit step shows blank;
with `--coins` the CREDIT(S) n texts stay as the game draws them.  The bottom of the frame shows instead, for about 6 s from the
start, the remake's own "PRESS F2 FOR GAME OPTIONS" (`game/settings_hint.gd`, the small system font at (320, 424); not under `--demo-reel`).

**The attract loop**: the title (scene 6, 660 frames) calls `FUN_0019d150`, which counts `DAT_0041a71c` and starts an attract
bout in scene 8, mode 9: on an even count `FUN_0019ef88(0)`, the fighter of the rotation table 0x4c2680 at `DAT_0041a1b8`
(`FUN_001b1b30`; 27 ids: 0x24 0x23 0x22 9 0x1e 0x30 1 3 0xb 0x17 0x12 5 0x15 7 0x11 0xc 0x16 0xd 4 2 0x1a 6 0x14 0x25 8 0xf 0xe,
stepped once a bout by `FUN_0019ef10`, skipping an id `FUN_001e7040(id, 2, 0)` rejects; `DAT_0041a1bc` counts the laps) against a
random other fighter of the table (`27 x` a float draw), random costumes, battle kind 1;
on an odd count `FUN_0019f0e0(DAT_0041a1c0)`, a Legend boss (`DAT_0041a1f0` = 3, 2, 1 in turn; `FUN_002ff7a0` / `FUN_002ff970`)
against a random fighter, kind 2 (the scene manager `FUN_00192768` calls `FUN_0019d150` too when a scene ends without a successor).
The attract bout's director `FUN_001a7578` (kinds 1 / 2) switches the computer players' behaviour at the frames 0, 300, 480, 720 and
900, refills the life at 1200 and ends the bout at frame 2400 or when P1 is rung out (flag 0x33, `fighter+0x23a3`): scene 0x0a
(`FUN_0019b9b8`).  **Scene 0x0a is the ranking screen** (`FUN_00285ac8` / `FUN_00285be8`): it loads a2/0118 (0x76), shows one
ranking table a pass in the order of `DAT_0041a08c` (advanced by the exit, 0 .. 5): LEGEND CHARACTERS (text 421), LEGEND MODE
RANKINGS (422), VS RANKINGS (419, the win count with the trophy piece of `05` 4.4), LEGEND CHARACTERS, CHARACTER USAGE (420),
STANDARD MODE RANKINGS (418); 27 rows for 421 / 420 (2100 frames), 10 rows otherwise (900 frames; the top index `DAT_0053e828` is 0x1a
or 9) [corrected 2026-11-24: earlier 26 / 9 rows], each row sliding in ("The ranking screen" below); then scene
0x0d (NAMCO) -> 0x1d -> 0x24 -> 0x06.
**The logos and the title** [C code, B03, 2026-11-24].  Each logo scene loads its a2 slot (0x2e CRI ADX = a2/0046, 0x30 namco =
0048, 0x60 Project Soul = 0096: one 640 x 448 texture each) into memory profile 1 and, the frame it is in, `FUN_001eab38` /
`FUN_001eab78` put it on the screen whole: a sprite task of class 0x4c4760 (step `FUN_001eaa80`: it ends when the scene changes)
at (320, 224), scale 1, z 10000, grey 1.0 (`+0x90` = 0xffffffff); each sets `+0xba |= 0xc0`, and `FUN_001eab38`, by which namco's and
Project Soul's go up, `+0x6f |= 0x80` too, which widens them 1.2444 times on a 4:3 screen (`05` 4.2 "Art for a 16:9 screen"); ADX's stays
as its file is [corrected 2026-12-25; C capture, `work/captures/game_over/logo_*.png`].  With it each fades in from black
in 60 frames (`FUN_001a5d38(0, 0, 0, 2, 0x3c)`).  Project Soul's frame 0 also sets the music's level to 1.0 and plays the jingle
0x149 from memory (`FUN_0027d4f0`, `FUN_0027d1e0`), the battle load's.  NAMCO's init sets its `+0x74` to 0 and nothing else
writes it, so its white variant (the colour fade from white over 180 frames, the scene's colour words 1.0) is dead; every frame
its update draws `$s#C$P0TTL: SOULCALIBUR $P1III` centred at (320, 380), then `$s#C$P0` and the board's serial centred at
(320, 400): `S/N: %s` with `FUN_00272070`'s string, `S/N: 0000-0000` without one; at its frame 0x1e `FUN_0019d2e0` streams a
narrator's line.  The attract's two narrator lines are `FUN_0019d258(DAT_0041a768, n)` = `DAT_004219f0[DAT_0041a768] x 4 + n`
(+ 1 when the voices are English, `DAT_00419840`), streamed by `FUN_00276d60` from voice.afs 24800 + the line under the sound
engine's gate `FUN_00277b38` (silent in the scenes 6 / 0xd / 0xa / 0x24 without SOUND IN ATTRACT MODE); `DAT_0041a768`'s only
writer `FUN_0019d340` sets 0 and `DAT_004219f0[0]` is 0, so the lines are 0x6c / 0x6d (NAMCO) and 0x6e / 0x6f (the title).
The **title** (`sc3_scene06_update_title`) loads at its frame 5 stage 50 (`FUN_001e9318(0x32, ..)`: a4/0778, whose models are the
SOULCALIBUR III ARCADE EDITION logo, its lightning and the sky; its camera files 0779 / 0781 are not used here) and waits for it
(`FUN_001ea0e8`) and for the goto's dim, which runs in the scene it starts (`FUN_001a60c8`, 30 frames); its first own frame (its `+0x2c` = 0)
the camera director is reset (`FUN_0021fab8`), sub-camera 6 becomes a
FreeCamera (camera type 2, `FUN_00227240` -> `FUN_00226d48`'s case 2) and the only weighted one (`FUN_00226b80`, which restarts it:
`FUN_001349a8`), then its target is set to (0, 1, 0) (vtable +0x8c, `FUN_00133a58`: +0x50), its eye to (0, 1, 5) (+0x6c,
`FUN_00133b58`: +0x10) and its angles to 0; the VS picture 0x35 is preloaded (`FUN_001eb650(0x35)`), the stage object's `+0x6a |=
0x20`, and the title fades in from the colour the dim left in 60 frames.  At `+0x2c` >= 60 `FUN_0019d310` streams the narrator's
line; when the scene's counter `DAT_0041a714`, the dim's frames included, is past 660 the attract bout starts.  Every frame from the first on the update draws: the text reset with the grey
0xffe0e0e0 (`FUN_00190990`), after 72 frames a `|` at (534, 130) (`FUN_00190a00`; 491.97 in 16:9), the system font's ™ sign,
the namco logo `FUN_001f0ed0(319, 394, 1, 1, 0.0851, 0, 0x393550)` (format 0x4c7200: the fonts 5 / 4, palette 9, the colour
0x393550 = white, `FUN_00126f10`) and the copyright at the scale min(560 / its width, 1) centred at (320, 368) (`FUN_00191328`,
`FUN_00190ce8`; the text is 670 wide, the scale 0.835821 [C state, 2026-12-25]).  The update's state 1 also fast-forwards the stage's animation by 120 frames for one frame (stage object `+0x58`
= 120, then 1) when the scene's `+0x50` is 1: a dead branch, the scene task's `+0x50` being zeroed at its creation
(`FUN_00128b68`, the task block +0x50 .. +0x18f) and no store reaching it (the update writes only 3 / 0 after reading 1; a scan
of every store through `DAT_0041a724` and through the current-task pointer finds only other tasks' words: `FUN_001ffb00` (0) and
the staff roll's own) [C code; L: a store through another pointer; corrected 2026-11-27: earlier "open"].  The port: `GameFlow.picture` (the logos'
pictures of `screens.glb`, drawn by game/arcade.gd), `GameFlow.title_time` / `_title_frame` / `_namco_frame` (the texts as the
flow's `scene_draws` on the letters' text state, the narrator's lines), `game/title_view.gd` (`TitleView`: stage 0778 with its
animation, textures, lights and sky under the fixed camera).  **The stage is older than the title** [C state, six states of two runs,
2026-12-22]: it comes in 11 frames after it is asked for, while the picture still darkens, and STG_MDL's update count is the title's
`+0x2c` + 15 (27 / 86 / 105 / 133 / 134 / 142 at 12 / 71 / 90 / 118 / 119 / 127), the scene's counter `+0x2c` + 30.  Its node animation runs over those frames.
**The camera of the dark frames** [C capture, four titles frame by frame (`work/captures/title_dark1.json` .. `3`), and the state
`glow/title_dark.p2s`, 2026-12-22]:
the reset `FUN_0021fab8` of the scene's start leaves the GameCamera (sub-camera 0) alone at weight 1, and until the title's sub-camera 6
takes over (the frame after its time 0) it goes on framing the fighters' blocks as the last bout left them (eye (-2.9965, 1.2241, 0)
toward (0, 1.08, 0) on the zeroed blocks since the boot; which fighter it takes as the left one hangs on the views' eye at the
first frame after the ranking screen, whose panorama plays its track's next frame, 901 or 2101, then in the world: the stage and
its motion are gone (`stage-geometry.md` 7) [C capture: five titles; corrected: the panorama's eye at the end of the port's fade]).
The inits of the scenes RANKING, NAMCO and TITLE run the match reset `sc3_match_state_reset`.  Of the words the camera reads it clears both
fighters' 0x56 status flags (`FUN_001d6800`: `+0x2370`), the index of their matrix arrays (`sc3_fighter_init_round`: `+0xb90`), the pause, the
battle phase and the slots of the battle rules, and leaves the others [C code + capture: the blocks at two bouts' ends and at the titles
after them; every state of a ranking and a title holds zero flags]: a throw's or a ring-out's turn (flag 0x32, `+0x23a2`) does not go on in
the title [corrected 2026-12-22: "the left-over turn of a throw's camera" L; the port would have swung the camera round after a ring-out].
**The ring-edge level** under the fighters (B03 0x425798, a word a side) is among the words that no scene clears; it lifts the camera
only while a stage's collision table is loaded (the byte 0x425559, cleared as a scene drops its stage), so from the counter 17 on, when the
title's own stage is in: the eye rises then from 1.22 to 1.41 m by the counter 30 at level 3 [C code + capture: levels 0 .. 3 written in the logos
before five titles, `title_ring2.json`].  The blocks out of its view step no op 8, so the clouds' UVs at the title's `+0x2c` = t are t + 14 or t - 1 steps on, as that camera
happens to look: node 231's alone t + 14 since the boot (104 / 132 / 133 at 90 / 118 / 119, node 232's 89 / 117 / 118), both or neither after a
bout (11 / 70 / 126 at 12 / 71 / 127) [corrected: "the camera of the dark frames showing no block" L, for node 231 too].  Every way to the title is
compared [C capture, `work/captures/title_all1.json` and `title_ring2.json`, `tools/title_capture.py`, `test_bout_camera.gd` with `SC3_TITLE_CAPTURE`: the eye and the
direction of 281 dark frames of ten titles within 0.000006 m, six of them read a frame apart from the counter]: a title comes only from a ranking screen through the logos, and that from an attract bout or from a
played game's end; captured are a lost Standard run (mode select, character select, bout, continue, game over, ranking) and an attract bout.  A select's previews never reach it: a
bout, whose load sets the blocks anew, always lies between.  A title after a demonstration exists in no game (mode 10 is dead code in the arcade, the console has its own
title), only in the port's `--console-attract`: with the blocks that the port's exhibition 0xa1 and its demonstrations of Zasalamel and Tira leave written into the
game's memory during the logos, the game's own camera takes the port's path, easing in from the bodies to the followed points (`+0x4450` to `+0x3d70`) included.  The
render context shows the views a frame late (the eye at the scene's counter c is the camera's step c).  The port runs the stage 15 frames ahead (`GameFlow.TITLE_LEAD`,
`TitleView.lead`) under that camera (`BoutCamera.park` at a bout's return, `TitleView.dark_cameras`) and counts the dim's 31 in the title's 660 (`TITLE_DIM`); its clouds then lie where the game's do, frame 71 and 127
of both within the 16-bit picture's steps but for the texts and the shards' edges [corrected: "the port's stage is in the frame after the title asks for it" L, which had
the logo 15 frames late, the clouds out of step with it and the bout 25 frames late].  The stage's glow (cfg (136, 222, 0x48, 2): AREF 222) lights only the logo's shards, whose env passes write an alpha of 224 [C picture: `glow_capture.py pair --title`, `stage-geometry.md` 3.1 "The masks"].
**The mode select** (scene 7) [C code, B03, 2026-11-24; its pulse and its stage's age C state, 2026-12-22].  Its init `FUN_00292c28` sets the pads'
repeat to 20 / 12 frames (`FUN_0012fc00(20, 12)`; its end `FUN_00292e98` puts back the default 0 = 18 / 2.5, as the select's set-up
0x265028 / end `FUN_00265b80` do): the pad word `[3]` (`FUN_001307a0`, `DAT_0039849c`) holds the pressed bits, or the held ones each
time the count (the first delay, then the period) runs out.  The set-up `FUN_00292fa8` loads stage 0x31 (a4/0764) under the
title's FreeCamera (eye (0, 1, 5), target (0, 1, 0)), the sheet a2 0x16 (a2/0022, ten sprites, profile `+0x78`) and the faces
0x17 (CHRFACE), and makes with `FUN_002920a8` (centre, depth, size): the pillars 0 / 1 at (64, 228) / (576, 228), 128 x 448,
depth 2; the timer's frame 9 at (320, 112), 128 x 128; the glow 2 at (156 + 164 x item, 228), 256 x 256, depth 2; per item i the
bright emblem 2i + 3 (depth 2, alpha = the item's level `+0xcc`) and the dark one 2i + 4 (depth 5); the title window (block x 90,
y 28, w 460, h 47.4999962, style 6, font 2 at 0.7, screen mode 2, `+0x95` = 0xc0: "MODE SELECT", 0x4686b0), the description
window (80, 324, 480, 96, style 1, the small font), the timer `FUN_00292540(320, 108, 0.7, 0.7, .., 20)` (the select's
`FUN_002925b0` / `FUN_002925f8`: digits at +-20 x 0.7, blinking with frame bit 0x10 at 1 .. 9 seconds while it runs) and the
Legend panel task `FUN_00292708(240, 148, 320, 160)`; the screen fades in from black in 30 frames (`05` 3.3).  The update
`sc3_modeselect_update` (0x293630) pulses the glow in float32 by 0.02 (16 frames down from 0.7 to 0x3ecccccc, 26 up to
0x3f666666; the glow's alpha = the pulse + 0.099999994); while the timer is >= 0, left / right on the repeat word move the item,
and a move puts the glow on the new emblem at depth 1 in (0.2, 1, 0.2) LEGEND / (1, 0.2, 0.2) STANDARD / (0.2, 0.2, 1) TRAINING,
opens (`FUN_00292b78`) or closes (`FUN_00292bb0`) the panel, sets the description (text ids `DAT_004686d0`: 0x6000006 / 4 / 5;
TRAINING's a sprintf of the training time) and keys on the global bank's sub-bank 0 entry 1 (`FUN_0019f3a0(0)` =
`FUN_0027c310(0, 1)`, `05` 5.3; corrected 2026-12-11: earlier "the narrator's line 1 of scene 7"); then the emblems' and
the glow's scale = level x 0.05 + 0.95, read before the levels ramp by 0.1 toward the item; the choice stands at frame >= 30 on a
press of 0x3a0 or when the timer runs out.  The panel (`FUN_00292760`: style 1, anim kind 1, (0, 0, 0, 0.6), closed at once) shows
the Legend table's champion while its window stands (state 3, `FUN_002928c0`): `$I6/$m$P1/$z1.2/1.2/1st Legend Character$I0/`
(text 0x600008c) at (x, y + 10), then at `#X#Y` + `$P0$m` the name, `Lv.%3d`, `STR%3d` / `DEX%3d` / `VIT%3d` / `LUC%3d`
(the record's +0x1a, +2, +6 .. +9) at the offsets (8, 44), (8, 68), (24, 96), (24, 122), (180, 96), (180, 122), and its face
`FUN_002920a8(x + 278, y + 60, 0.1, 56, 48, CHRFACE, DAT_004686e0[id] + (k & 1))` with a black shadow 8 px right and down at
alpha 0.6 x the face's, depth 30 (`FUN_00292448`).  The port: `game/mode_select_view.gd` (`ModeSelectView`), the windows of
`engine/game_window.gd` (styles 1 / 6, `05` 4.2), the repeat word and the sub-bank 0 entry in `GameFlow._menu`
(`REPEAT_MENU` / `REPEAT_DEFAULT`).  Taken: the windows step after the update [L]; the texts are drawn after the sprites [L];
sprites of one depth draw the later-made first (the OT bucket's LIFO) [L]; the set-up is the scene's frame 0: the game's comes
27 frames into the scene, the title's dim and the loads (the scene's counter is the task's update count `+0xf0` + 27) [C state].  **Its stage is
a step older than the screen** [C state, 2026-12-22: four save states of one run, 13 / 63 / 173 / 373 updates of the task]: STG_MDL's update
count is `+0xf0` + 2 and the stage's op 8 floats and flip-books have run as many steps, its blocks in view from the first one
(the title's are not, above); the port had `+0xf0` + 1 (`ModeSelectView.LEAD`).  The glow's pulse equals the four states'.
**The results** (scene 0x36, `FUN_0030a2a8`): the manager `ResuMana` (class 0x4b6c80) of kind 0 Standard (`RankStan`; the clear time
`DAT_0041a6a1/a2[battle]` is added to the play-time total `0x455980 + 0x1a0`), 1 training (`RankTrai`), 2 Legend (`RankKarm`,
`FUN_003013b0`, `FUN_00301b40`), with the human fighter's parchment illustration (a2 0348 .. 0374, `FUN_002bbe48`, 1.1); scene 0x10 once the
ranking task reports done and no name entry is pending (`FUN_001a2708`).
**The rankings** [C code, 2026-11-22; B03 addresses]: the store is the block 0x469070 (class 0x4b6b10, reset `FUN_002b9c68`: ten
default rows per list, the Standard ones named ZASALAMEL ... CASSANDRA, `sc3_rank_name_list`): at `+0x08` STANDARD (10 rows of 16
bytes: fighter id, variant k, the clear time as minutes / seconds / hundredths, a 10-character name), at `+0xa8` VS (10 x 16: u16
win count, id, k, name), at `+0x148` LEGEND MODE (10 x 20: u32 the run's value `FUN_00300540` [L: its EXP], id, k, its level
`FUN_002fe7c0`, name) and at `+0x210` LEGEND CHARACTERS (27 x 24, rebuilt from the Legend table `FUN_00300708` and sorted by its
word `+4`, `FUN_002baa88`, after a Legend registration).  Each side's result record (`DAT_00469508 + side x 0x28`, filled by
`FUN_002b9b78`: mode, battle, id, k, the play time from `+0x5184` / `+0x5188` / `+0x518c`, 99 hundredths on overflow, the records
`+0x51c0` / `+0x51e8`, the Legend value) is placed by `FUN_002ba588` (Standard: m x 6000 + s x 100 + cs ascending, before the first
row that is not faster), `FUN_002ba660` (VS: the wins `+0` of the versus record `+0x51e8`, `05` 4.4, descending) or `FUN_002ba6d0` (Legend: descending); a row
below 10 shifts the rest down and the 10th drops out (`FUN_002ba780` / `FUN_002ba880` / `FUN_002ba970`).  The task `RankMana`
(`FUN_002b9ad8`) has no caller in B03.  The result tasks start the name entry: `RankStan` (state 2, `FUN_002bcdd0`) and Legend's
`FUN_001a25a8` (after the hint texts 153 .. 156 that its state 6, `FUN_002be378`, picks by the run's battle-8 outcome and the change
screen's answer `DAT_0041a1f2`, `04` 2.2.2) with the mask bit 0 = a place in the mode's own list (Standard or Legend) and bit 1 = a
VS place, `RankTrai` (state 1, `FUN_002bd808`) with the VS place only; `FUN_001a3010(fighter, mask, place, id)` arms it.
**The Legend lists and the usage counts** [C code, B03, 2026-11-24].  LEGEND MODE's defaults (`FUN_002ba118`) are the Standard
list's ids, variants and names with the values 10000, 9000 .. 1000 and the levels 10 .. 1; its place `FUN_002ba6d0` is the first row
whose value is not above the result record's `+0x24` (the run's EXP `DAT_005409a8`, `FUN_00300540`), and the insert `FUN_002ba970`
writes the value, id `+8`, k `+0xc`, the level `FUN_002fe7c0(value)` (the first level whose EXP threshold is above it, minus one,
`04` 2.2.2) and the entry's name.  LEGEND CHARACTERS (`+0x210`, 27 rows of 24 bytes: u32 the Legend record's serial `+0xc`, u32 its
EXP `+0x10`, u16 its level `+2`, id, k, name `+0xc` from the record's `+0x1a`) resets (`FUN_002ba3c8`) to the order `DAT_004d7480` =
36, 35, 34, 9, 30, 48, 1, 3, 11, 23, 18, 5, 21, 7, 17, 12, 22, 13, 4, 2, 26, 6, 20, 37, 8, 15, 14 with the level 40 - row, the EXP of
that level and the fighter's name in capitals (SEONG MINA for id 2); `FUN_002baa88` refills each row from its id's Legend record
(`FUN_00300708`: the table entry of the id, the run's own record for an id below 0) and sorts them by EXP, descending (a bubble sort,
equal rows keep their order).  Its callers [C code, B03 2026-11-24]: `FUN_003013d8` at the mode select (0x293cf8), RankKarm
`FUN_002be5f0` at its state 7, scene 0x10 (0x19c158) at its frame `DAT_005231d0` - 5 and at its end `FUN_001ae708`, and the table's
reset `FUN_002fde40`; `FUN_00301d48` has no caller [L: dead]; no record change sorts at once.  The port: `GameFlow._sort_legend`.
The usage counts (`0x455980 + 0x34`, 28 x 6 u16: a fighter's row by the roster table `DAT_004c26a0`, which is the reset order above,
the RANDOM cell row 27 with k 0, each count capped at 0xff00) are booked by `FUN_0026bb68` at the character select's confirm
(`FUN_00261900`): in versus both sides unless the champion's (`DAT_004197d4`) streak `+0x51ee` is not 0, which leaves the champion's
side out [L: `DAT_004197d4` as the champion]; in the other modes only the human's side (`DAT_004197d0 + 0x22c0`), with its streak 0.
`FUN_0026c3b0` turns them into the CHARACTER USAGE page: each fighter's sum x 100 / the total (float), for the ids `FUN_001e7040(id, 1,
0)` accepts, ranked by rate (equal rates by row), k the variant with the most picks (the first of equal counts); with no picks at all
the rates stay unset (the port takes 0 [L]).  Legend's entry `FUN_001a25a8` (RankKarm state 6's set-up at 0x2be5cc) fills the result
record (`FUN_002b9b78`) and arms the name entry with mask 1 for a LEGEND MODE place (`FUN_002ba500`, mode 0x1b -> `FUN_002ba6d0`) | 2
for a VS place and the better of the two places.
**The ranking screen** [C code, B03, 2026-11-24].  Scene 0x0a's init `FUN_0019b9e8` takes the background stage from `DAT_00419688`
(A10 `DAT_00419c88`, the data shifted by 0x600: the stage word of the last bout's load, `stage | layout << 8`, FUN_001e9250; stage 1 when its low byte is above 0x19) and loads it with
`FUN_001e9318(stage, 0x28a, 0, 0)`: the ranking keeps the bout's layout too [C code; C live, 2026-12-22: a bout forced to stage 48 gave stage 1; the port dropped the
layout].  The page set-up `FUN_00285ac8` sets the top row index (`DAT_0053e830` / `DAT_0053e828`: 0x1a
for the pages 0, 3, 4, else 9), the length (`DAT_0053e834`: 2100 / 900 frames) and a countdown of 4 frames (`+0x78`) before it loads
a2/0118 (0x76).  `FUN_00285be8` waits for the dim (`FUN_001a60c8`), the load flag `DAT_0053e810` and the stage (`FUN_001ea0e8`).  Its
first frame after them (`+0x74` = 0) makes the title frame 0x3d at (0, 0) and the logo 0x3c at (406, 10) (`FUN_00284980`, depths
0.15 / 0.14, flags 2), fades in from black over 30 frames (`FUN_001a5d38(0, 0, 0, 2, 0x1e)`) and starts the panorama
(`sc3_camera_director(0, 0xd)`: the director's track slot plays the stage's a4 slot K + 3 camera track).  The frames after it
count `DAT_004659cc + 0x28` (c, from 1).  The page title is drawn letter by letter (`$l$P1#C#c#z` with -1, 0xe, 0.5, 0.5; letter i
at the alpha (c - 30) / (8 i), x from 36 by each letter's width, y 28).  A row is made when c % 18 == 0 while the next index is above
top - 3 (the first three rows), then when c > 40 and c % 75 == 40; the index counts down from the top, and the page ends
(`sc3_scene_goto(0xd, 0x1e)`, `FUN_00199dc0(0x1e)`) when c exceeds the length.
A row is a face of the sheet's chunk 0 (sprites 0 .. 53 of 128 x 64 by `FUN_00284628(id, k)`: + 27 for an odd k, 0x12 for an unknown
id) made at x 2200 and y = 126 / 220 / 314 (`0x4d5cd0`, by its slot max(index - top + 2, 0)) + 5, depth 0.09.  Its children are
made at x 2080: the flare quadrants 0x3f and 0x3e (pieces 0 .. 3), the glare 0x40, on the VS page the HUD pack's trophy
(`FUN_002da6a0(min(wins, 999))`, `05` 4.4, depth 0.15), the line 0x39 (y + 46) and the band 0x36 (depth 0.15).  CHARACTER
USAGE's row takes its id and rate from `FUN_00284758` (the id's row in `0x4c2680`, else `0x4d5d18[index]` with k 0 and rate 0).
The row's step `FUN_00284ba8` works on fx = its left - 120 and fy = its top - 5:
- a sliding row (`0x80000`) moves 35 a frame left until fx <= 35, then rests (`0x40000`) at fx 0;
- a resting row whose slot is not its index starts moving in a frame a row is made;
- a moving row adds 1.5666666 to fy, its y rounded half up (`FUN_0035c728`: 2 px a frame), up to the next slot's 220 / 314 / 500
  (`0x4d5bd8`), where it rests again (slot + 1) or, from the third slot, dies;
- a row on slot 2 or more that neither slides nor rests loses 7 alpha a frame.
The children follow fx / fy at the row's alpha: the band at (fx, fy), the line 46 lower, the trophy at (fx + 200, fy + 34) at scale
0.9.  The flare's quadrants open from (68, fy + 54) at the scale (frame - 60) x 0.175, up to 1.75, and fade by 17.5 a frame; the
glare at (64, fy + 54) brightens by 17.5 a frame up to the row's alpha.  Both are added (blend 0x48) at depth -0.6, their frames
counted from their own making.  The row draws its texts at its alpha (`FUN_002847e8`: `#C` with the alpha byte, `#b#A`):
- from (fx + 235, fy + 48) the value: LEGEND CHARACTERS `Lv.` and the level, LEGEND MODE the value and ` SOUL POINTS`, VS
  min(wins, 999) and `WINS`, CHARACTER USAGE `RATE: ` and the rate as `%2d.%02d%%`, STANDARD `CLEAR TIME: ` m `'` s `"` and the
  hundredths at the quote's x plus their own width (as the game draws them);
- the name at (fx + 204, fy + 8) at 0.7, kerned (`FUN_001f07b0`, at most 11 letters; on the usage page the fighter's name in
  capitals);
- the place `1st` .. `27th` (th for 11 .. 13) centred at (60 - 0.46875 fx, fy + 38).
[C capture, 2026-11-24: `work/captures/ranking_attract1.json` (`tools/ranking_capture.py`, the attract's six pages on the
rankings block then in memory): every sprite task under the page task (the title frame, the logo, each row's face, its flare
quadrants, glare, trophy, line and band) equals the remake's frame by frame in sprite, centre, half size, alpha, depth, scale and
the rows' flags, 442 419 sprite states and none different or missing (`SC3_RANKING_CAPTURE`, `tests/test_rankings.gd`), with the
page's count c read after the task system's increment (c = the remake's `frames`); so the tasks' order within a frame (the
scene's update, then each row before its children, a row made this frame stepping in it), the schedule, the slide, the drop,
the fade, the flares' and glare's timing and the pages' rows from the lists are confirmed.  L: the quadrants mirrored by `+0xbd`
and the sprites one pixel larger than their size (as the other screens) at the draw, the texts over the sprites;
`FUN_00199dc0(0x1e)` at the page's end is not decoded (the music's fade, H).]  In the remake [2026-11-24]:
`remake/game/ranking_view.gd` (`RankingView`) over a `TitleView` of `GameFlow.ranking_stage` with `play_panorama`
(`ThrowCamera.setup_track` on the stage glb's `extras.sc3_panorama_track`, `tools/sc3_gltf.py`), made by the arcade at
`GameFlow.ranking_time` 0, the scene's first frame after the goto's dim: the sheet, asked for on the scene's 5th frame, and the
stage come in while the picture still darkens [C capture, `track_ranking1.json`: in four rankings the panorama starts at the scene's
counter 31 or 32; corrected 2026-12-22: "the countdown and the load taken as 5 frames" L, five black frames too many];
`remake/tests/test_ranking_view.gd`.  **The stage is older than the page**: at the panorama's frame f its tasks have run f + 7 times on 0040 (three
rankings; f + 9 on 0250, which loads faster) and its model has been drawn f + 2 times, as at a fight's first frame; within a frame the
stage steps before the camera [C capture + live].  The port leads it by `GameFlow.RANKING_LEAD` / `RANKING_SHOWN`; before, it started
with the page, the camera a frame behind its track.  The panorama over 0291 equals
the game's at the page's frames 60, 200 and 400 (medians 0, the displayed picture being the frame two before the state's) [C picture, 2026-12-22].
**The ranking name entry** (`FUN_001a2750`, an overlay at the fighter's text position `+0x2350` / `+0x2354`, while `+0x2344` > 0):
an intro of 130 frames (`+0x5220` 0 .. 0x81) that shows, while frame & 0x10, ENTER YOUR NAME and the list it ranks in by the slot
(frame & 0x60) >> 5 (`DAT_00421d20[mask x 4 + slot]`: mask 1 ENTER / STANDARD RANK IN or LEGEND RANK IN by the mode, mask 2 ENTER /
VS RANK IN, mask 3 ENTER / mode / ENTER / VS; the colour flips every 2 frames), then the entry: up to 10 characters (`+0x5240`) from the
set `_` (written as a space), A .. Z, `& ! ? . - : '`, 1 .. 9, 0, a glyph (0x0f), DEL (0x2d, glyph 0x9f) and END (0x2e, glyph 0x8f)
(pointers 0x421c08), the cursor back on A after each; the pad bits 0x1000 / 0x2000 step the character (a press sets `+0x5238` to -10,
each frame the direction is held adds one, above 5 it steps again and restarts at 0: the first repeat 15 frames after the press, then
every 6 [L: the held word includes the press frame]), below the lowest it wraps to END and past END to the lowest; a button of 0x3a0
takes it, 0x40 deletes, Start ends, a full name leaves only DEL / END; the count `+0x522c` (60, its frames `+0x5230` from 60 down past
0, so 61 counts of 61 frames, 3721 frames) ends it too.  The line is format 0x4c1958 (the place, the name, the cursor's character
blinking red / white, `10 - length` blanks, the seconds `%02d`) over the underline 0x4c1978.  The place shows as ` 1ST` .. `10TH` (the
twelve strings at 0x421cc8, the place clipped to 9 by `FUN_001a3010`).  At the end the name is padded with blanks to ten characters
(`FUN_001a26f8(n)` returns `*0x421d18 + n`, a pointer n characters into a string of ten blanks [C disassembly, 2026-11-24; corrected:
earlier "the decompiler lost the argument"]), a name the word filter `FUN_00205378` blocks is replaced by the fighter's name (SEONG
MINA for id 2, ten letters), the rows are written (`FUN_001a3078`: bit 1 -> the VS list, bit 0 -> the Standard or Legend list; their
indexes in `DAT_0041a09c` / `DAT_0041a098`), the name blinks 241 frames (format 0x4c1990) and `+0x2344` becomes -1.
**Its draw and lines** [C code + disassembly, B03, 2026-11-24]: each frame starts with `$s$P0` (0x4c18a0: the small font, fixed pitch)
on the text state as it stands and draws centred on the anchor (`FUN_0011f6c8`): in the intro while frame & 0x10 (& 8, the slot
(frame & 0x30) >> 4 and the flip & 1 in the scenes 0xc / 0x12) `#C` 0xff00ffff (yellow) while frame & 2, else 0xffffff00 (cyan),
`$P1` (0x4c1288) and the label; in the entry, after the input, `#C$P0%4s$P0#C%s#C%s%s#C%02d` with 0xff00ff00 (green) and the place,
0xffffffff and the name, 0xff0000ff (red; white while the vsync count `DAT_00398f88` & 2) and the cursor's string, the blanks
`FUN_001a26f8(length)`, 0xffffffff and the seconds (the last two on the stack), then `     __________    ` (0x4c1978) 2 pixels lower,
so its ten underscores stand under the name's ten places; nothing on the frame the name is taken; in the shown state
`#C$P0%4s$P0#C%s   ` (green place, white name) while frame & 0x10 and the underline every frame.  The global bank's sub-bank 0
entries (`FUN_0027c310(0, n)`, `05` 5.3 "The global bank's sub-bank 0"; corrected 2026-12-11: earlier "the narrator bank's lines";
by the side byte `+0x22c0`): the cursor moved by the frame's step (`FUN_0019f3a0`: line 1 in the mode select,
scene 7, else 7 / 10 for side 0 / 1; up and down pressed together step down, the later test winning), DEL (`FUN_0019f368`: 9 / 0xc),
a character or END (`FUN_0019f330`: 8 / 0xb).
**The word filter** (`FUN_00205378` = `FUN_002053b8(name, 0x437c20, 0x438088, 0x437ba0, 0x437c40)`, four NULL-ended pointer tables of
upper-case words, the same words as the a2 files 0267 .. 0270, CR LF separated, `tools/test_text_bank.py`) [C code, 2026-11-24]: the
name with its leading blanks skipped and its trailing ones cut is blocked when nothing is left (so an empty name takes the fighter's)
or when it is one character more than three times over; then when one of its blank-separated words equals a word of the first
table (`FUN_00205120` -> `FUN_00205088`: `strstr` at the start and the same length), when one of the words of its copy with every
character but A .. Z turned into a blank equals one of the second table, when the name without blanks contains a word of the third
(`FUN_003702f8`, `strstr`), and when its letters alone (the rest dropped) equal a word of the second table or contain one of the
fourth.  In the remake: `remake/engine/word_filter.gd` (`WordFilter`, the lists read at run time from `select/word_filter.glb`,
`tools/text_bank.py`), `NameEntry.runs` / `lines` drawn and played by `GameFlow` (`remake/tests/test_word_filter.gd`,
`test_rankings.gd`).
**RankStan** (Standard's result task, states `+0x58` set by `FUN_002bcdd0`, run by `FUN_002bce88`): state 0 for 50 frames (`+0x2c`, a
float), state 1 the count-up, state 2 on 900 frames, which places the result record and arms the name entry with mask = (Standard
place ? 1 : 0) + (VS place ? 2 : 0) and the better place; state 3 is done.  Each frame `FUN_002bcc90` keeps the timer in `+0x50` and
takes `DAT_00398f70` (1.0 in NTSC, 1.1988 in PAL, `sc3_system_init`; 1.0 in every captured frame) off it and off the Start lock `+0x54` (30 / 60 / 120 frames by state; clamped at 0), after Start (`pad
+4 & 0x8000`) with the lock run out has zeroed the timer; states 0 and 2 move on when the timer is below 0 (a state lasts its timer
+ 1 frames) [C code, B03, 2026-11-24].  State 0 (`FUN_002bcfa8`) plays the global bank's sub-bank 0 entry 0x29 (`FUN_0027c310`, `05` 5.3; the port's
`GameFlow._slide_lines`) for each i < 11 whose mark (1040 - 40 i) x 0.04807692 lies in (timer, `+0x50`] (`FUN_002bd000`) and then line
0x2a for the marks (400 - 40 i) x 0.04807692 (`FUN_002bd0a8`): each row's slide entering the screen and landing (the factor is 50 /
1040, so the first mark is 49.999996).  State 1 (`FUN_002bd150`, the timer unused) counts the clear time up: the init
(`FUN_002bcd28`) sets the rest `+0x78` and the total `+0x7c` to battle 9's record m x 6000 + s x 100 + cs (`DAT_0041a6c5..c7`), the
shown value `+0x74` starts at 0 and the tick `+0x70` at 4.0 (`FUN_002bccd8`); each frame takes all of the rest when Start is pressed
with the lock run out, else max(1, (uint) sqrt((double) total)) capped at the rest, adds it to `+0x74`, takes 1 off the tick and plays
line 0x2b when the tick falls below 0 (every 5 frames, the tick back to 4.0), and enters state 2 once the rest is 0 (at once when the
total is 0).  The update returns at once while the screen dims (`FUN_001a60c8`): the goto's dim ends in the new scene, whose tasks
wait it out, so RankStan, made by `ResuMana` (`FUN_002bc188`) once its files are in, holds its init values for the dim's last frames.
[C capture, 2026-11-24: `work/captures/results_standard1.json` (`tools/results_capture.py`, a Standard run cleared on free play to
the results, 1'10"71): from the first update after the dim (11 captured frames held) RankStan's state, timer, Start lock, tick, shown
value, rest and total equal the remake's frame by frame through states 0 .. 3, 1018 frames (`SC3_RESULTS_CAPTURE`,
`tests/test_standard_run.gd`; 44 isolated polls read before their frame's update show the frame before); so the 51 frames of state 0,
the count-up by int(sqrt(7071)) = 84 a frame in 85 frames, the tick and state 2's 901 frames are confirmed.  From the
goto to the first update (2026-12-25): the scene word changes with the dim's first step, the result task stands 7 frames later, once its
files are in, and its first update falls on the frame the dim ends: 19 frames after the scene's first in the Legend captures
`legend_player2_full.json`, `legend_player2_weaken.json`, `legend_names1.json` and `legend_names2.json` (RankKarm), 20 in
`results_standard1.json`.  The port starts the scene when the dim is over, so its first update falls on the same frame; the music
`ResuMana`'s init asks for starts with the dim in both [C capture, `music_scenes2.json`; corrected: the port started it after the dim]
(`05` 5.1 "When a scene's music starts").]  [Corrected: earlier "sound 0x2b every 4 frames" and "state 1 ... on 120": the
lines are the narrator's, every 5 frames, and state 1 ends on its count-up, its timer only sets the Start lock 60.]  The draw
(`FUN_002bd270`, after the reset `FUN_00190990` and `#F#Z#z#W#P#p` 1, 0.081, 1, 1, 0, 1, 1) runs `FUN_002bd398(t)` with t = timer /
50 in state 0, else 0; with P = t x 1040 each item sits at its x + max(P - its offset, 0): CLEAR TIME (text 0x600005e, palette
`$c15`, font 1) at (192, 96) offset 400; then font 0 (`$c0#F`) the rows i = 0 .. 7 at y = 128 + 24 i, offset (9 - i) x 40: STAGE
(0x60000bb) at 208, then in fixed pitch (`#P` 0) "%d" i + 1 at 280 and battle i + 1's record "%02d'%02d\"%02d" at 316; the rule
`FUN_002d8fa0` at (88, 324) offset 40, 448 x 1, colour 0xffe0e0e0 with a 1-pixel 0xff404040 outline (`FUN_002d8e58`) and the same in
black 3 pixels lower right; then `#F#z` 2, 0.5, 0.5: FINAL STAGE (0x600005f) at (96, 336) offset 0 and the shown value `+0x74` as
"%02d'%02d'$P1/'$P0/%02d" (minutes v / 6000, seconds ((v - v % 100) / 100) % 60, hundredths v % 100: the two apostrophes, the second
proportional, stand for the seconds' mark) at 320.  Each text goes through `FUN_00190bd8` (C `vsprintf`, the lines at the pen by
`FUN_00190a00`, then `#C` black and the same 3 pixels lower right, then `#C` 0xffe0e0e0); within the ordering table's layer the later
packet draws first, so the black copy lies
behind.  **The stage records**: battle n's record is the 4 bytes `DAT_0041a6a0 + 4 n` (`FUN_001a3958`, n = `DAT_00419720` for -1),
+1 minutes, +2 seconds, +3 hundredths (ticks x 100 / `+0x517c`, 99 once the clock overflowed): `FUN_001a3988(fighter, n)` copies
the human's run clock (`+0x5184 ..`, cumulative over the run) at phase 5's first frame of each Standard battle (won or lost,
`sc3_phase5_handler`) and at the cleared run's decision (result 5), so a continue's attempt writes its battle again.  [L: record 0
shares its word with the a3 scene slot `DAT_0041a6a0` (`formats/a3-scene-package.md`), which no run record uses.]  A best-times table
`0x41a67c + 4 n` (`FUN_001a3920`; defaults `FUN_001a3890`: battle n n minutes, battle 9 20'07"65) takes records 1 .. 9 when battle 9's
time is faster (`FUN_001a3a00`, m x 10000 + s x 100 + cs, and `DAT_0041a06a` = 1, the save flag) [C code]; no reader of it was found,
and the port keeps none.
In the remake [2026-11-23]: `remake/engine/rankings.gd` (`Rankings`: STANDARD and VS with the reset's rows, the places
`FUN_002ba588` / `FUN_002ba660`, the inserts, the game's 16-byte rows in `user://rankings.bin`), `engine/name_entry.gd` (`NameEntry`,
`FUN_001a2750` / `FUN_001a3010`, its draw, lines and word filter: "Its draw and lines" above), `GameFlow` RankStan's states, lines and
count-up and the entry in scene 0x36, `StandardRun.lap` (the stage records), `engine/results_screen.gd` (`ResultsScreen`: the
parchment `parchment` = `FUN_001b1ac0` on the roster bytes 0x4c26a0, the draws of RankStan and RankTrai as the flow's texts, the rule
as triangles under the texts: `FUN_00120990` links RankStan's by the depth 1 at 0.12 of the ordering table and RankKarm's by 0.4 at the entry
0x1ff0, the texts are at 0x1ff3 .. 0x1ff6 [C code, 2026-12-25], 2026-11-24) and the parchment as the arcade's picture (`GameFlow.picture`)
(`remake/tests/test_rankings.gd`, `test_standard_run.gd`, `test_results_screen.gd`; the ranking screen's pages: "The ranking screen" above); since 2026-11-24 also LEGEND
MODE (`Rankings.legend_place` / `insert_legend`), LEGEND CHARACTERS (`rebuild_characters` on `GameFlow`'s Legend table, at the mode
select and the ranking screen), the usage counts (`book_usage` from the select's confirm through `GameFlow.book_pick`, `usage_row`)
and Legend's entry (`GameFlow.legend_rank_entry`, armed by RankKarm's state 6 as in the game, `engine/legend_summary.gd`
[corrected 2026-11-24: earlier "armed at the run's summary", RankKarm's states then not ported]; `remake/tests/test_legend_flow.gd`,
`test_game_flow.gd`).  The versus game
[2026-11-23]: `GameFlow` keeps the champion, the challenger's 0x14a-frame stop over the bout, the interrupted game
(mode, run, pick; the stopped bout's clock is dropped, as the resumed battle's match reset `FUN_001b1060` restores the copy of
the last decision, `04` 2.2.3 "The run clock" [C code; corrected 2026-11-24: earlier "the run keeps the stopped bout's clock [H]"]), each side's versus record (`engine/versus_record.gd`), the losers'
VERSUS CONTINUE? counts (the class `GameFlow.Count`, shared with phase 8), the VS name entry and the result-5 resumption; the
select confirms the champion's fighter (`SelectModel.keep`) and, with STAGE SELECT <VS GAME> off, draws the random stage; a
challenge is taken where the credit overlay's rule lets a start join (`CreditPrompts.joinable`, 2026-11-24: a Standard bout, a
training bout with CHALLENGER AT TRAINING, the champion's mode select, the select of those games until its exit; not the mode
select after a join) (`remake/tests/test_versus.gd`); the mode select's join waits
its 0x78 frames and both show the NEW CHALLENGER!! banner (2026-11-24).  The strings of the modes 2 / 4 / 6 (TIME ATTACK / TEAM BATTLE / SURVIVAL RANK IN) are console leftovers.
**The training game** [C code, B03 addresses; 2026-11-23] (mode 0x1a): the mode's start (`sc3_set_game_mode` case 0x1a) sets the
time left `DAT_0041a0c0` [0x41a6c0] = ROUND TIME <TRAINING> (`0x55bd5e`; a value below 200 takes 300) and clears the statistics
block 0x4821b0 (`FUN_002f9698`: the quickest K.O. 99'59"99, every total 0), then `FUN_001a0868` (`04` 5.1) gives each bout the time
left as its round limit and 999999 rounds to win.  The fight phase writes the clock into `DAT_0041a0c0` every frame (modes 0xe /
0x1a: the clock carries over the rounds), so the time runs across the rounds; when it runs out both fighters get result 4 and the
round result 0xc (draw), which ends the match without a winner: phase 5 then 0x36 (`RankTrai`).  A round's end counts the human's
rounds won, drawn and lost in the s16 words `+0x51c0` / `+0x51c2` / `+0x51c4` and in the block.  The task `TRAINI` (`FUN_002fa318`
/ `FUN_002fa368`, update `FUN_002fa430`) runs at the start of every frame: the computer's mode EASY / NORMAL / HARD / STAND /
RANDOM GUARD, changed with Start + left / right once phase 1 has run 0x1f frames and applied by `FUN_002f9dc8` at each round's
phase-1 frame 0 and at each change (the AI at the levels 1 / 2 / 4, or a standing or randomly guarding dummy; in RANDOM GUARD the
task also draws the computer's hit-class override between combos, `07` 1.14), and its text (`FUN_002f9f38`, texts 0x600003f ..
43) in the small system font at (380, 63), at (60, 63) when the human plays side 1, a black copy 1 px left and 2 px lower, orange
0xff1999ff while bit 4 of the 60-frame flash counter `+0x6c` is set after a change, and while Start is held the medium font's
arrows 0x94 / 0x96 20 px left of it and right of its width, swinging out by 8 - (20 - n mod 20)^3 x 0.000125 x 8 px (B03
FUN_002f9f38: `$s#X#Y#Z#C%i` at (x, 63) in the colour, the same at (x - 1, 65) in 0xff000000, then, on the human pad's
0x8000, the width of `$s%i` (FUN_0011fa78) and `$m#X#Y#Z#C` + 0x94 / 0x96 at y 62 in the text's colour, depth 0.0811 for all;
the arrows have no shadow, and in one ordering-table entry each later call lies behind the earlier ones, so the shadow and
the arrows are under the text [C code, 2026-11-24]; nothing here sets `$P`, so the pitch is what the global text state holds:
the fixed one, since the credit overlay, which runs before every task of the frame, resets the state (`FUN_0011fc88(0)`, then `$P0$s`) and each
of its lines ends with `$P0` [C code, 2026-12-25; corrected: "[L: the fixed pitch of the reset ...]"; L in the frames the overlay's gate is
off, 2.4 "The gate"]); the damage
dealt and taken from the damage pool (`FUN_002fa1e0`, which also starts the numbers over the fighters, below), the combo damage, the quickest K.O. time, the phase-2 frames in each mode,
and the labels COMBO DAMAGE .. JUST IMPACT (texts 0x6000037 .. 3e, the message task `MsgMan`) of the hit bits `+0x46ec` that
`FUN_002fb6d0` writes.  A challenger may stop it under CHALLENGER AT TRAINING; after the versus game `FUN_001a22e0` resumes it with
max(time left, 60) s on the same bout.  `RankTrai` (`FUN_002bdb10`): state 0 for 50 frames (Start lock 20), state 1 arms the VS
name entry (`FUN_001a2668`) and lasts 900 frames (lock 120), state 2 is done; state 0 plays line 0x29 for the marks (840 - 40 i) x
0.059523806 and 0x2a for (200 - 40 i) x 0.059523806, i < 6 (`FUN_002bd9d0` / `FUN_002bda78`, as RankStan's).  Its six rows
(`FUN_002bdc30` with t = timer / 50 in state 0, P = t x 840; texts 0x6000060 .. 65 [corrected: earlier "95 .. 100"]: Total Damage,
Damage Received, Max Combo Damage, Just Impact Success, Quickest K.O. Time, Win/Lose/Draw) stand at y = 128, 164, 200, 236, 272, 308
in font 1, each with the offset 200 - 40 k: the label at 64 + max(P - offset, 0) (`FUN_00190bd8`) and, in fixed pitch, the value
right-aligned on 548 + the same (`FUN_00191218`: `FUN_00191018` takes each line's measure off the pen x): "%d" the damage dealt,
taken and the best combo, "%d(%d)" the impacts, the K.O. time "%02d'%02d\"%02d" or "--'--\"--" while it is 99'59"99 (the word's
top three bytes 0x633b63), "%d/%d/%d" wins / losses / draws [C code, 2026-11-24].  The select (`04` 2.2.2) takes the player's fighter,
then the computer's from the same pad; its window (`05` 4.2) shows TRAINING MODE at the computer side's x, and once the player has
chosen the prompt 0x6000044 "Please select your opponent." in a window sized from its text and centred on (320, 192) (the medium
font, proportional), closed after 240 frames or when both sides have chosen.  The boot (`FUN_00192590`) sets both fighters' run-clock
word `+0x517c` (ticks a second) to 60.  In the remake: `remake/engine/training.gd` (`Training`), `viewer/training_hud.gd`, the
flow's training game in `GameFlow` and the viewer's `--training` (`remake/tests/test_training.gd`); the computer's
behaviour in each mode runs by the AI (`07` 1.14), the labels by the statistics' event bits (`06` section 12), and the
training load's help window (text 0x6000045, `FUN_002f99c0`) is `engine/load_help.gd` (`05` 4.6).  Not ported: the prompt's
close on the computer side's `+0xd0` [corrected 2026-11-26: earlier the CPU modes and the labels among the unported].

**The training's damage numbers** [C code, B03 addresses, 2026-12-26; C save states; ported: `Training._numbers` / `step_numbers`, drawn by `TrainingHud`]: when the
damage pool takes life off the computer, `FUN_002fa1e0` starts two numbers over it, on its side of the picture (`FUN_0022c5b0`: x 440
with the computer on the right, else 152), in the large proportional font:
* **the hit's** (`FUN_00251c30`, update `FUN_00251a80`): the damage rounded (up from above .5), 0.65 of the size, at y 114, 146 or 178 in turn; white and a colour by turns
  of 4 frames, yellow for a damage scale `+0x3a70` below 1.2, red from it on (the scale counts as 1 while the computer's flag 0x14 or the human's
  0x1c is set); it starts outward at 10 px a frame, 0.5 px slower each, and once below 1 px a frame creeps on and fades by 10 of 255;
  gone after 0x24 frames;
* **the combo's** (`FUN_00251dd0`, update `FUN_0037c860`), from a combo's second hit on: the damage of the combo so far at y 150, colour code 8, white and
  (0xcc, 0xcc, 0xff) by turns; each hit starts it anew at full size, it shrinks about its middle to 0.8 in 4 frames, rises 1 px a frame and
  fades after 30.
Nothing shows for the human's own damage; the K.O. replay (`DAT_00419748` = 3) ends the hits' numbers and hides the combo's.  Against
the game: in four save states of a training bout (`work/captures/states_training`) the words of five hits' numbers at the frames 2, 4, 7, 11 and 35 and of
two combo numbers at 11 and 51 equal the port's (`test_training.gd` `_numbers_game`), and so do the digits' size, place and yellow in the picture;
no hit there had a scale from 1.2 on, so the red is the code's alone.

**The labels** [C code, B03, 2026-11-26]: `TrainingMan` queues them (`FUN_002f9c38`, eight at most) and its task `MsgMan`
(`FUN_002f9cc0`) takes one every 30 frames into a label task (`FUN_002faca8`): the text ("%s %3d" for COMBO DAMAGE, format
0x4d8b28), 150 frames of life, x from -300 toward 60 (from 740 toward 380 when the human plays the right side), the line
y = 63 + half the height of "COMBO" at scale 1, alpha and scale 1.  Each frame the task (`FUN_002faee0`, nothing during a
challenger's stop) draws the label centred on that line with a black copy at (x - 1, y + 2) under it ("$s#X#Y#Z#C#A#z$b1%i",
0x4d8b60, depth 0.0811), then x = (2x + target) x 0.33332998; once faded the target is 76 (364) and each frame the alpha shrinks by
0.59999996 and the scale grows by 0.19999999, on the right side x and the target moving left by the width's growth, until the alpha
is at most 0.05.  A label at its 0x91st .. 0x8fth frame of life ends the older ones (`DAT_004821ac`).
**RankKarm** (the Legend summary: `ResuMana` kind 2 after battle 8, class 0x4b6d10, init `FUN_002be0c0`, update `FUN_002be5f0`,
draw `FUN_002beb40`, states `FUN_002be378`) [C code, B03, 2026-11-24; C capture 2026-12-25: its states, timers, lock and shown
count frame by frame on `legend_player2_full.json`, `legend_player2_weaken.json`, `legend_names1.json` and `legend_names2.json`
(a registered record, a weakened one, both sides' runs), `tests/test_legend_screens.gd`].  Its states (`+0x58`) set a timer
`+0x2c` and a Start lock `+0x54`: 0 the slide in (50 / 20 frames), 1 the count (120 / 20), 2 CONGRATULATIONS (300 / 20), 3 the
slide out and the fade to black (60 / 60), 4 the name entry (5940 / 5940, ended by the entry), 5 the fade back (60 / 60), 6 the
hint (600 / 60), 7 done; `FUN_002bcc90` keeps the timer, takes a frame off it and off the lock, and Start with the lock run out
zeroes the timer (not in state 2).  State 0 keys on the global bank's sub-bank 0 entry 0x29 (`05` 5.3; corrected 2026-12-11:
earlier "says the narrator's line") at the marks (880 - 40 i) x 50 / 880 and 0x2a at (240 -
40 i) x 50 / 880, i < 7 (`FUN_002be878` / `FUN_002be920`), as RankStan does; state 1 counts the run's EXP (`FUN_00300540`) into
SOUL POINTS in steps of int(sqrt(EXP x 10)) in tens, at least 10 (`FUN_002be9c8`; Start takes the rest), with entry 0x2b every fifth
frame.  The way on is the change screen's answer `DAT_0041a1f2` (`04` 2.2.2): an answered change goes to state 6 at once; none
(the registration of battle 8's beaten record) plays CONGRATULATIONS (`EffeCong`, `FUN_002bbc08`: text 0x5b letter by letter in
palette 7 at y 224, after 36 frames its banner in palette 14, done 264 frames later) with the music 0x178, then 0x65 at its end,
slides out and fades to black (`FUN_001a5d38(0, 0, 0, 1, 0x3c)`), makes the name entry (`FUN_002be238`: `FUN_002b3668` with no
initial name, no callback and the player's pad) and polls it (`FUN_002b46f0`): once it is done the name (trailing blanks and NULs
cut) goes to the run's name buffer 0x540cde, the screen fades back (mode 2) and the fade's end registers the run (`FUN_00300890`,
the save).  State 6 opens the hint window (`FUN_002be280`: style 1, growing, centred on (320, 372), sized from its medium-font text, on black: `05` 4.2 "A window's draw mode") with text 0x600009a
(registered), 0x600009b (powered up / strengthened), 0x600009c (weakened) or 0x600009d (battle 8 lost, no power-up), and arms
Legend's ranking entry (`FUN_001a25a8`, above); state 7 sorts the Legend table (`FUN_003013d8`), rebuilds LEGEND CHARACTERS
(`FUN_002baa88`) and ends the scene once no ranking entry is pending.  The draw slides every row by P = t x 920 (t = the timer / 50
in state 0, 1 - the timer / 60 in state 3, the timer / 60 in state 5, else 0; nothing in state 4): the run's name (`$l$c14`, 0.5,
at (64, 96), offset 280, with its black copy 3 px lower right), Lv. and the level (64, 128), a rule (56, 152), STR / DEX / VIT /
LUC (y 162 .. 222, the values right-aligned on x 176) and SOUL POINTS with the shown count right-aligned on x 382 (y 264); the
`Diagram` (`FUN_002bb5f8`, at (496 + P, 212), its last drawn place kept while nothing draws) is the results pack's diamond
(sprite 0), the four stats as a Gouraud polygon from a transparent grey centre to red / blue / green / yellow corners, a crown
(sprite 2) on each stat of 100 or more and the labels with their values (`FUN_002c2da0`).  In the remake:
`remake/engine/legend_summary.gd` (`LegendSummary`, the flow's `GameFlow.summary`), `engine/results_screen.gd` (`ResultsScreen
.legend`, `diagram_*`), `game/results_view.gd` (the diagram, the hint window, the name entry's sprites), `tests/test_legend_summary.gd`.
**Legend's name entry** `NameEntr` (class 0x4d7190, vtable 0x4b69b0: init `FUN_002b3748`, update `FUN_002b38b8`) [C code, B03,
2026-11-24; C capture 2026-12-25: the state, timer, seconds, name, pulses and the key under the cursor frame by frame on three
runs: typed with every kind of key (`legend_names1.json`), with two keys thrown (`legend_names2.json`), left to the clock
(`legend_player2_full.json`)].  Its screen is the a2 sheet 0x1e (a2/0030, six sprites: 0 the background 640 x 448, 1
the name's frame, 3 a key 32 x 32, 4 a wide key 176 x 32, 5 the END key 176 x 64).  Its update waits while the screen dims
(`FUN_001a60c8`) and for its load; the first frame fades in from black over 60 frames (`FUN_001a5d38(0, 0, 0, 2, 0x3c)`), makes the
background (sprite 0 at (320, 224), depth 1, widened 1.2444 times on a 4:3 screen, `05` 4.2) and the frame (sprite 1 at (320, 127), half 320 x 60, depth 0.999), starts the timer
(`Timer` `FUN_002d9098`: 99 seconds of 61 frames at (320, 384), its digits in the large font at 0.75, the tens right-aligned on x +
4 and the ones from x - 4, y - 16.875, over the results pack's sprite 3 at (320, 390), `FUN_002d9cf0`) and the ten name slots
(INMa: x = 100 + 40 i, y 120); the second makes the keyboard (KeMa `FUN_002b5578`: 4 rows of 12 keys from the table 0x4d7248
"ABCDEFGHIJK", "LMNOPQRSTUV", "WXYZ&!?.-:'", "1234567890" and the font's glyph 0x0f, each row's last a wide key, SPACE, BS and
the END key twice (keys 35 and 47 at the same place); x from 61 by the key's width + 2 (the wide key 72 further, at 507), y = 203
+ 37 row, END at y 293; the neighbours wrap round the rows and columns but for key 35's down (SPACE) and key 47's up (BS)) and
waits 40 frames (state 0).  State 1 reads the pad (`+0` held, `+4` new, `+0xc` the repeat word): held G (0x40) with B (0x100) or A
(0x200) throws the key under the cursor (below); else B and A press it (the press effect V / H) and 0xa0 (K) presses it (effect
K), each setting the cursor's pulse 10; with nothing handled the timer at 0 or Start presses END and the repeat word's G presses
BS; the repeat word's directions move the cursor, the vertical first (up / down, then left / right from there), with the sound
0.  A letter key (`FUN_002b6ed0`) keys on the global bank's sub-bank 0 entry 7 (`05` 5.3; corrected 2026-12-11: earlier "says
the narrator's line 7"), writes its letter into the current slot (pulse 10) and makes the
next slot current (the last one stays), sound 1, the effect of its argument, the key's pulse 20.  SPACE (`FUN_00385bf0`) writes a
blank (sound 1); BS (`FUN_00386010`) at the first slot does nothing, else (sound 2) steps back when the current slot is blank or
NUL and blanks the slot.  END (`FUN_002b7a48`) builds the name, cut after its last non-blank; the callback `+0x8c` is null in the
arcade, so the name is taken; a name the word filter `FUN_00205378` blocks (the blank one too, 2.4.1) becomes the fighter's
(SEONG MINA for id 2, else `sc3_profile_name_upper`), padded with NULs; sub-bank 0 entry 0 sounds (`05` 5.3) and 60 frames later (state 3,
the timer paused) the entry is done (state 4).  The sounds are `FUN_0027d318(n)`, the global bank's (sub-bank, entry) from the
table 0x4d59e0: 0 (0, 17) the cursor, 1 (2, 10) a character, 2 (2, 5) BS.  The keys draw two sprites (a shadow 2 px lower right,
colour 0xffc0c0c0, and the plate, grey (1 - sin(t / 2 turn) / 4) x 255 with t = the press pulse / 20) and their letter (`#p#c#z#b#A#Z`
1, 0, 0.5, 0.5, 1, 1 - t, 1.75) or labels (Space, Backspace, Enter and START BUTTON fitted to 136 px); the cursor (colour
0xffb260ff) is the current key's sprite grown by 8 sin(c / 30 x 0.5 turn) on a 30-frame cycle; the current slot shows a grey box
40 x 48 and the current key's letter at the alpha 0.125 - sin(c / 30 turn) x 0.125, each slot an underline 32 x 3 and its letter
(palette 14, 0.875 x 1) rising 24 px as it fades in.  **The press effects** (vtables 0x4b68d0 K, 0x4b6858 V, 0x4b67e0 H: 20 frames)
draw white Gouraud triangles: K a wedge to the right, V a vertical blade and H a horizontal one, both with three random sparks
fading to (0.5, 0.375, 0.0625) until their late mark (8 frames); each cuts the key's letter in two halves (the large font's glyph
rectangle, left / right or top / bottom) that fall apart at + 0.125 a frame for 20 frames.  **The throw** (`FUN_002b6bd0`): the
key flies with (+-2 (r + 0.5), -8 (r + 0.5)) for B or (+-4 (r + 0.5), -2 (r + 0.5)) for A, gravity 0.25, tilted vx x 0.25 turn,
bouncing off the frame's sides and the ceiling, lands at y 424, slides home by a 30th of the distance and hops back up to its row
(the EE's `sqrt.s` of the negative height gives the speed); the presses it takes in the air count 5 / 1 (K) / 2 and the cursor
shows "COMBO DAMAGE %d" at (64, 336) above 2.  Dead code [L: nothing in B03 makes them]: the rejection (state 2, the box NaEnMeBo
with text 0x6000153 and sound 4, which needs a callback), the Yes / No question `FUN_002b49b8` (vtable 0x4b6740), the title
`FUN_002b4438` (NAME ENTRY, 0x6000152), the key class of vtable 0x4b6528 (RANDOM, 0x600014f) and the press effect 0 (No, vtable
0x4b6940).  In the remake: `remake/engine/legend_name_entry.gd` (`LegendNameEntry`), drawn by `game/results_view.gd` and the flow's
BattleTextView, its sounds `SoundSE.global_request`, `tests/test_legend_name_entry.gd`.  [Corrected 2026-11-24: earlier "the hint
340 '12 characters maximum'", "the question 339 'Register as {%s}?' with Yes / No" and "the key layout was not read out": the name
has 10 characters and the question is never asked.]

### 2.5 Coin / credit, test mode, I/O [C by strings / L by code]

* Credit text formatter `FUN_00271a10` (`FREE PLAY`, `SERVICE %d`, `CREDIT(S) %d`, `CREDIT(S) %d/%d`), start prompt `FUN_00271d08` (`PRESS START`, `INSERT %d COINS`, `INSERT COIN`, `INSERT %d MORE COIN(S)`), join prompt `FUN_00271e78`. Credit mode is a single byte compared with `0x43 'C'` (coins), `0x46 'F'` (free play), `0x53 'S'` (service) in `FUN_00271868`.
* Coin/bookkeeping module (`0x2715xx-0x2727xx`) reads the JVS coin counters via the `n246Jvio` layer (`0x4dcbb8..`): `Coin chute1/2 mechanical value`, `Start cost`, `Continue cost`, `Credit mode`, `Coin counter`, `Free play`, `Speaker` (operator menu strings `0x4d5580-0x4d5620`, list in doc 04 section 5).
* Operator settings and rankings are stored in the arcade board's battery-backed RAM through the `acsram`/`acram` IOP drivers; the module descriptors `SramData` (`0x4d5178`) and `eep-data` (`0x4d5188`) (`FUN_00270920/00271078`: version tag words `0x7cad/0xb6ac/0xb` and `0xe7bd/0x2f1a/0xb`) identify the two saved blocks. "Low battery / Battery error" texts (EN 141/142) state that **Test mode settings, game rankings and Legend Mode results are not saved** when the backup battery is bad.
* **There is no PS2 memory-card save format**: `mc0:` is the **dongle** (security module with `SC3LOAD`, `SC3GAME`, `CPUDATA.BIN`, `DANGLE`). `FUN_00272da0` (task `MCpuDataLoader`/`CPUDTLD`/`DGLDTLD`) opens/reads/closes `mc0:CPUDATA.BIN` (the 30-chunk per-character AI data, doc 02 5.1) with an error-code state machine (`-10..-5` error values, retries x6).
* **Legend-mode passwords / barcodes** (`PASSWORD`, `BARCODE & PASSWORD`, `$Q.. adjust the size of the barcode (3 levels)`, `Visit http://sc3ac.com ...` = online "Mobile Conquest" service): the codec is `FUN_00272958` (encode) / `FUN_00272aa0` (decode): XOR stream cipher with state `s = rotr16(s,1)*5+1`, a 16-bit additive checksum over a byte-substitution `FUN_00369078(byte, key2)`, a rotated checksum trailer and an 11-byte signature; errors are logged as `CheckSumError` / `PassWordError`.
  The text encoding uses the alphabets at `0x4d6728` / `0x4d6770` (66-character tables) and `0x4d6840` (`E97L8WFP4CSVTDQU1NR2MZ6I50YGKBJ3XOAH`, 36 characters) [L]. Key material `DANGLE`/`SC3` is at `0x4d5620`. A remake can drop the codec (it only moves Legend characters between machines/phones).
* Test mode (`SYSTEM246 TESTMODE`, `s246test*`) and JVS I/O (`n246Jvio`) are Namco system libraries and are not part of the game flow.

---------------------------------------------------------------------------------------------------

## 3. Modes and ranking summary

Selectable modes: STANDARD (9 stages, final stage), TRAINING (timed, the operator's 200 .. 600 s, `04` 5.1), LEGEND (8 battles, level-ups, Soul Points, challengers = saved Legend characters), plus VERSUS when player 2 joins (also with operator option STAGE SELECT <VS GAME>).
The console story mode "Chronicles of the Sword" is **not present in the arcade scene list**; its text (`DESTINED BATTLE`, `EXTRA BATTLE`, `CHAPTER <WM_CHAP_NUM>`, `WM_...`), fighter ids >= 40 and a few scene ids (0x15, 0x16, 0x29, 0x2d, 0x2e, 0x30) are leftovers [L].
Ranking tables: `STANDARD MODE RANKING(S)`, `VS RANKING(S)`, `CHARACTER USAGE`, `LEGEND CHARACTERS`, `LEGEND MODE RANKING(S)` (EN 418-422) + two name entries (the rankings' overlay with 10 characters, Legend's `NameEntr` for the registration; forbidden-word filter = a2 slots 267-270; 2.4.1).

---------------------------------------------------------------------------------------------------

## 4. Resource loading (root.olk / AFS) [C unless noted]

**Archive table** at `0x39e7a0` (see doc 04 section 1): code archive index 0..6 -> `/root`, `/motinfo`, `/cpudata`, `/cdata`, `/event`, `/stage`, `/human`; indices 2..6 are the five sub-archives of `root.olk`
(a1..a5). `FUN_00151d00(ctx, ?, idx)` opens archive `idx` (`FUN_00151d60` -> directory read task); per-archive state is kept at `0x39e880 + idx*0x20` (`+0x08` device/handle id, `+0x0c` pointer to the **cached olnk directory** (header 0x20 bytes = 2 entry-sized words, then 16-byte entries `{offset, size, stamp, 0}` indexed `(slot+2)*0x10`), `+0x10` data base offset).
Start-up reads the file list `\FLISTD.TXT` (0x802-byte buffer, `0x150670`) and then three loader task kinds: `Root1st` (read `root.olk` top directory, `FUN_00152518`), `RootReld` (re-read a sub-archive directory, `FUN_00152688`), `Insd1st` (read the nested olnk directory of a sub-archive, `FUN_001527a0/00152930`).
Development builds resolve `%s/%s` (`/cpudata/cpudata.olk` ... under `host0:~/sc3ac/product` or `/data/ps2`); the arcade disc uses `cdrom0:` + `root.olk` (`FUN_0014fb98` is the generic open: `LoadFile` task).

**Read of a slot**: `sc3_load_olk_slot` (`FUN_00150168`, task name `LL%c%c:%03d`, flags `0x8093`) -> `FUN_00151518`: `pos = dir.data_base + entry[slot].offset + byte_offset`, `size = entry.size` rounded up to 0x800, queued with `FUN_00150808` to the `accdvd` IOP service (async, completion flag written into the caller's handle `+0x58`). Callers poll the handle (`DAT_..+0x68/+0x58 != 0`). The first argument, the **channel** (mostly one of the words `DAT_003dd43c-0x3dd498`, B03 0x3dce3c ..), only labels the request: the task name's first digit and the handle's check nibble (`FUN_0014faf8`); `sc3_olk_read` ignores it and queues by archive, and the words are all 0 (section 1.1) [C code, 2026-11-22; corrected: earlier "14 independent channels let several loads run at once"].
Typical slots requested by the code (all archive 3 = a2/cdata unless noted): 5 (system bundle with SE tables, `DAT_0041b024`), 6 (UI sprites), 0x12f/0x130 (staff roll + logos), 0x25 (scene-0x2f UI), 0x2e/0x30/0x60 (logo screens), 0x16/0x17, 0x76, `0x26 + n` (battle intro/versus screens); archive 6 (a5) via doc 04 section 2.2; archive 5 (a4) via doc 04 section 3.1; archive 2 (a1) `id*8+k`.

**Decompression**: all `root.olk` payloads are stored uncompressed (the only EE-side decompressor for assets is the flag-byte LZ of `FUN_00191ca0`, used for text/GS blocks); the IRX pack and `SC3GAME` use NLZ (`dwmoduleman.cpp` read_nlzpackfile).

**AFS** (`bgm.afs`, `voice.afs`, `se.afs`, `movie.afs`; table at `0x39e828`): opened through the CRI `adxf_*`/`cvFs` layer (`ADXPS2 2.60`, `CVFS 2.39`) on the IOP (`cri_adxi.irx`, `accdvd`); BGM and narration are ADX streams (`loadbgm` task `0x276d70`, `adxwait`, `adxsmls`, `onmembgm`), voices are streamed per-line (`voiceseq`, `reqlip` for lip-sync, `J_PlayChrVoice`), SE use SPU2 banks (`mmp`) kept in IOP RAM (`KeyOnIop`), EE RAM (`KeyOnEE`) or streamed (`KeyOnSt`) - see doc 05.

---------------------------------------------------------------------------------------------------

## 4.1 Random numbers [C code; C on the published reference values of the algorithms]

The engine keeps six generators (A10 0x154008..0x155a00, B03 the same code), each with an int and a float entry; floats are
`(int & 0x7fffff) x 2^-23` unless noted. Ported literally (C int32 arithmetic, truncating division) in `remake/engine/game_rng.gd`
(`GameRng`), tested against independently computed reference values (`remake/tests/test_game_rng.gd`).

| Generator | int / float | State | Notes |
|---|---|---|---|
| newlib `rand` | FUN_0036f8c0 / FUN_00154d30 | `PTR_DAT_004b0dd8 + 0xa8` (64 bit) | `s = s x 0x5851f42d4c957f2d + 1`, `(s >> 32) & 0x7fffffff`; the float is `(rand & 0x7fff) / 32768`; srand FUN_0036f8a8 |
| MT19937 (1998) | FUN_00154758 / FUN_00154d68 | 0x522618 (624 words), index 0x3db670 | sgenrand FUN_001543d8 (69069 LCG); index 0x271 at boot = unseeded: the first draw seeds with the first odd `rand` >= 624 |
| Park-Miller | FUN_00154940 / FUN_00154f98 | 0x522fd8 | two Schrage steps (16807, 2^31 - 1) a draw: `x1 << 1 \| x2 & 1`, float `((x1 & 0x3fffff) << 1 \| x2 & 1) / 2^23`; seed setter FUN_00154488 |
| TT800 | FUN_001549d8 / FUN_00155078 | 0x522fe0 (25 words), index 0x523044 | mag 0x8ebfd028, tempering `(y & 0x56b64a) << 7`, `(y & 0x1b716) << 15`, `>> 16`; seeder FUN_001544a0: word i = seed^(i+1) |
| taus88 | FUN_00154ad8 / FUN_001551c0 | 0x3db690..0x3db698 | four steps a draw; seeder FUN_00154568: (seed^2, seed^3, seed^4) |
| combined MRG (L'Ecuyer 1996) | FUN_00154b68 / FUN_00155298 | 0x3db6a0..0x3db6b4 | moduli 2^31 - 1 (63308, -183326) and 2145483479 (86098, -539608), four steps a draw, output `2 (x1 - x2) - 2` / `2 (x1 - x2) \| 1`; seeder FUN_00154610: seed^2 .. seed^7 (int32, so negative states are possible and follow the C Schrage arithmetic) |

Boot (FUN_00155838, called once from the start-up code with `(PCR0 + PCR1 + RCNT3) & 0xfff`, the performance counters and
timer 3): `srand(seed >> 4)`; `seed` times (`rand`, an MT draw); then Park-Miller, TT800, taus88 and the MRG are seeded in turn
from the first draw `& 0x3ff` of the previous generator that lies in 99..1023 and is prime (FUN_001554a8, trial division). The
seed depends on the hardware timing at boot, so a replay that matches the game frame by frame needs the seed (or the generator
states) read from the running game; which generator each system draws from is named in its section (e.g. the lightning:
TT800 (FUN_001549d8 / FUN_00155078), `stage-geometry.md` 3.3; the snow and the flip-books: `rand` through FUN_00154d30; `MeteoSun`:
Park-Miller through FUN_00154f98).

**Between frames** [C code, FUN_00155520 and sc3_frame 0x12db20 (its calls at 0x12e938 / 0x12edc0; the same code in B03); C live
2026-12-11]: sc3_frame waits for its frame time in two loops that call FUN_00155520 on every pass. Its first call after each
vsync (the vsync handler FUN_0012fd70 counts DAT_00399590 [B03 0x398f90]) re-seeds MT19937 (FUN_001543d8) with the first libc
`rand & 0x7ff` of 700 or more that FUN_001554a8 finds prime; every later pass draws one value of a generator and, by its low two
bits, 0 .. 3 of another, along a chain the mode word DAT_003995a8 [B03 0x398fa8] picks (0, 1, 2; FUN_0012fd70 steps it each vsync
through the table 0x398a80 [B03 0x398480]; these two A10 addresses by the data's 0x600 shift, read in B03): mode 1 for
instance MRG -> libc, taus88 -> MT, TT800 -> Park-Miller, Park-Miller -> TT800, MT -> taus88. So every generator advances by
the frame's spare time: through an attract bout's load on 0324 and into its fight (`work/captures/rng_probe0324.json`, PINE every
vsync, the states stepped with `GameRng` from one read to the next) 1500 .. 5000 Park-Miller, TT800 and taus88 draws a vsync,
800 .. 2500 libc and MRG, and almost none on the frames the CPU is busy (0 .. 77 at the load's end). No game value drawn in a
frame follows from the draws of the frames before; a replay needs the states read from the running game on the frame itself
(`tools/motion_capture.py --exact`: a stub copies them at each side's AI step, and from them the port's computer players equal the game
to the end of whole bouts, `07` 1.10 "The exact captures"), and the port's draws are the game's in kind and order only.

**Who draws what** (A10 call sites of the generators, the remainders after a draw `divu` [C code, 2026-11-28]); the port draws
every one from `GameRng`, the bout's one state (`BoutViewer.share_rng`) or the flow's (`GameFlow.rng`):

| System | Generators |
|---|---|
| stage objects | `stage-geometry.md` 3.1 "Random numbers" |
| wind root and emitters | TT800, taus88, Park-Miller, MRG, MT19937 (`formats/model.md` 5.6) |
| the fighters' smokes (FUN_0029f158's classes, their init FUN_002a2b38), bone trails (FUN_002a30d8), rings (FUN_002a3a18), step dust (FUN_0029e558) | libc `rand`: a class constructor draws the spin's odd bit and r, the init (the task's first run, in the same frame) the texture (`rand % n`), the turn and the mirror (`rand & 3`); the dust skips itself on r >= 0.5 with more than 9 smokes alive, turns every smoke after the first by (r - 0.5) / 8 turn and stops past 19; a ring draws its start angle before its count's test |
| sprite system (0x205130 .. 0x214bd0), the sparks' random directions (FUN_00214280, FUN_00212808) | taus88 |
| the body impact's bursts (FUN_002801b0, nine a particle, `06` 8.0.2), the grass pool (FUN_0027ebf0 / FUN_002813a8) | MT19937, the flip first; the grass cell libc `rand & 1` |
| inhale (FUN_002f9b20) | libc (r, a, b) |
| the voices' random pitch, level, pan and share of sounding (`05` 5.1 "The voices") | the sound engine's own 15-bit shift register FUN_00358480 [B03] |
| voice sequences (FUN_00278588), the BGM's random track (FUN_0027cec8) | MT19937 int % n |
| narrators (FUN_001a9748, FUN_001b29c0), the HUD chips' bursts and smokes (FUN_002db8a0 / FUN_002dc6c0), the effect objects | libc |
| effect light kind 5's hue, battle texts | taus88; battle texts Park-Miller floats and taus88 ints |
| camera director (FUN_0021c750, FUN_0021d068, FUN_0021d470) | `sc3_ai_rand`, MRG, libc |
| character select: roulette (FUN_00268d20), random fighter (FUN_001a1528), mirror variant (FUN_001e8ca0), random stage (FUN_0026b040), smoke (FUN_00267030 / FUN_00266620) | TT800 + libc (id, variant, steps); MT19937; libc; MRG; Park-Miller phases, particles TT800 / Park-Miller / taus88 |

## 5. Open questions

1. Exact scene graph edges for the character-select / stage-select UI (they are tasks created inside scenes 0x07/0x0b: functions `0x261ef8` (12 KB), `0x2694..`; `0x2488d8` is not one of them but the AI's update of the actions 0x22 / 0x24 / 0x3a, `sc3_ai_guard_update`, `07` 1.8 [C code, 2026-11-25]), and the mapping of each `DAT_00419d28` course/phase value.
2. Roles of scenes marked [L] above (0x0e, 0x10, 0x11, 0x25, 0x2f, 0x36) should be re-checked in a runtime trace once a savestate exists.
3. Arena size constant `0x16b2800` vs. real free RAM (B03 build may differ).
4. Whether the `DAT_00399560 = 2` (30 Hz) path is ever used in the arcade configuration.
