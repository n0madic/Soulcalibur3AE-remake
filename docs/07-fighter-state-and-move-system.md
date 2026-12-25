# 07 - Fighter state and move system (EE executable A10, static analysis)

Status legend: **[C]** confirmed (code read + data cross-check), **[L]** likely, **[H]** hypothesis.
All addresses are EE addresses of the decoded A10 image (`sc3game_dec.bin`, load 0x00100000, gp 0x4ecef0).
Function names `sc3_*` are listed in `docs/data/ee_symbols_combat.csv`. Companion: `06-combat-logic.md` (algorithms and tuning constants).
This document is written incrementally; sections marked *(draft)* are still being refined.

## 0. Corrections to earlier format documents (read first)

1. **The "command records" of `root.olk` a1 (and of `CPUDATA.BIN` on the dongle: the same bytes, `02` 5.1 [C]) are a CPU/AI script bytecode, not a player input grammar and not move data.**
   They are executed by the *AI brain* VM at `0x236068` (`sc3_ai_vm_step`). `IN(mask,frames)` means "the virtual pad holds this button/direction state for N frames",
   it is **not** a recognition window. The debug strings of the interpreter (`0x4d0650-0x4d0860`) name every construct.
   Consequently there is **no** data in a1 that defines how a *human* player's inputs select a move: that is done by hard-coded recognition code + the per-character motion data (KH11, section 5).
2. The record header decodes as `ID, START, ATB, ATK`. The dwords `A, B, C, ATTR` that follow `0x40002` are the debug-printed fields
   `ATK:power=%x range=%7.3fm speed=%x dir=...` (string at `0x4d0790`): **`A` = "power" (frame-like value 12..75), `B` = attack range in millimetres (printed `B/1000.0` m; 1800 = 1.8 m;
   throws 1300 = 1.3 m), `C` = "speed" (frame-like, close to `A`), `ATTR` low 14 bits = direction/height flag set** (bit names below). `B` is **not** damage.
3. `OP2` is a conditional jump, `OP3` an unconditional jump, `OP6` a probabilistic jump; their `REF` operands are condition codes (0x60001..0x60012), *not* command indices. Operand `D` of `OP3/OP6/OP2` is a **relative jump in dwords**.

## 1. AI script VM (a1 command records / CPUDATA) **[C]**

### 1.1 Token classes (dword = `class<<16 | value`)

| class | name (debug string) | handler action |
|---|---|---|
| 0x8 | `ID` (`command no = %08x`, 0x4d0858) | informational, pc += 1 (state "next") |
| 0x5 | OP (opcode in low 16 bits, below) | |
| 0x1 | INPUT: value = mask, next dword = frames | set virtual pad for N frames (1.2) |
| 0x4 | `ATB` (0x40001), `ATK` (0x40002), `RESERVE_NOWAIT` (0x40004), `RESERVE_WAIT` (0x40005) | header/info; 0x40004/5 toggle `brain+0x1434` (reserve mode) |
| 0x2 | header data (`combo`/`yarare`) | consumed by ATB |
| 0x6 | condition code / operand type | operands of OP2 |
| 0x7 | `ATTR` | operand of ATK |
| 0 / 0xFFFF | plain data / signed offset | operands |

Opcodes (class 5): `0x50001 START` (log `[name] start!`, `brain+0x10b8=1`, clear condition cache, clear reserve flag, `brain+0x10b0=1`, then **pc advances by 1** or wraps to 0 when at end),
`0x50002 IF cond,type,value,offset` (log `if %08x %d %d->%d`), `0x50003 GOTO offset` (`goto -> %d`), `0x50004 CALC` (4 operands, `calc : %08x= %08x %08x %08x`; B03 stores them in `+0x10cc`, `+0x10b4`, `+0x10c4`, `+0x10c8`, the VM reads none of them, and the step's run ends there as after END; 1.7),
`0x50005 END` (`end!`: `brain+0x10bc=1` (sequence finished), `brain+0x10b0=0`), `0x50006 RAND threshold,offset` (`RAND : %d ->%d`), `0x50007 REVERSE` (`_REVERSE`: `brain+0x10c0=1`, mirror hint).
A token of another class logs `ERROR COMMAND!(%08x)`, another class-5 opcode logs nothing; either ends the step's run, and the step moves the pc past it (1.7).

PC convention (verified from the code): `pc` indexes dwords of the record; operand fetch = `script[++pc]`; a handler leaves `pc` on its **last operand**; jump target is
`pc_last_operand + offset`, fall-through is `pc_last_operand + 1`. The ATK op performs 5 fetches (A,B,C,ATTR + one look-ahead) so that `pc` ends on the first body token.

### 1.2 INPUT token (class 1) **[C]**

`mask` bits: bit0 `W` (no input), bits1-9 = numpad direction 1..9 (5 = neutral), bit10 `A`, bit11 `B`, bit12 `K`, bit13 `G`, bit14 `_NOGUARD` (names from `0x4d06e8-0x4d0758`).
The mask is converted (0x236100-0x2361f8) to the **internal pad word** (facing-relative; see 3.2):

| mask | pad bits | | mask | pad bits |
|---|---|---|---|---|
| dir 1 | 0x1800 (down+back) | | A (bit10) | 0x0200 |
| dir 2 | 0x1000 (down) | | B (bit11) | 0x0100 |
| dir 3 | 0x1400 (down+fwd) | | K (bit12) | 0x0020 |
| dir 4 | 0x0800 (back) | | G (bit13) | 0x0040 |
| dir 6 | 0x0400 (fwd) | | | |
| dir 7 | 0x2800 (up+back) | | | |
| dir 8 | 0x2000 (up) | | | |
| dir 9 | 0x2400 (up+fwd) | | | |

The frame operand is converted to float and stored in `brain+0x10d4`; the mask word in `brain+0x10d0`. Each game frame `sc3_ai_apply_pad` (0x235bc8) feeds the pad word through
`sc3_set_fighter_pad` (0x251758) and decrements the counter by `DAT_00399570` (the frame-time scale, 1.0 at 59.94 Hz, 1.1988 at 50 Hz); when the counter drops below 0.5 the VM moves to the next token.
(An `INPUT` whose mask is the `W` marker (0x0001) is therefore a "release/wait N frames" step.)

### 1.3 OP2 `IF` conditions **[C structure, L semantics of the sensor values]**

Layout `0x50002, cond(0x6000N), type, value, offset` (5 dwords). `type` = `0x6000c` integer variable (`brain+0x884`: the brain's second level `+0x1604`, 1.7), `0x6000d` float variable (`brain+0x894`, the distance, compared with `value` x the float 0.001 (0x3a83126e), the product rounded toward zero),
`0x6000e` bit-test (`value & 0xFFF8FFFF`, written back to `+0x10ec`, against `1<<brain+0x88c`; conditions 0x60005 / 0x60006 only), or `0` when the condition code ignores operands. With another type the comparisons 0x60001 .. 0x60006 neither jump nor fall through: the step runs the offset word as the next token (1.7).

| cond | jump taken when |
|---|---|
| 0x60001 | var > value | 
| 0x60002 | var >= value |
| 0x60003 | var < value |
| 0x60004 | var <= value |
| 0x60005 | var == value (bit-test: bit set) |
| 0x60006 | var != value (bit-test: bit clear) |
| 0x60007 | `brain+0x868` != 0 |
| 0x60008 | `brain+0x86c` != 0 |
| 0x60009 | `brain+0x870` != 0 |
| 0x6000b | `brain+0x874` != 0 |
| 0x6000f | global byte `DAT_00399562` != 0 (50 Hz/"slow" mode flag) |
| 0x60010 | `brain+0x878` != 0 |
| 0x60011 / 0x60012 | `brain+0x890` == 4 / == 5 |

A taken jump on a sensor condition (0x60007 .. 0x60012) also clears the sensor cache (`sc3_ai_clear_sensors`, 0x235a78: zeroes `+0x868 +0x86c +0x870 +0x874 +0x878 +0x888 +0x88c +0x890 +0x894`); the comparisons 0x60001 .. 0x60006 and 0x6000f jump without clearing it [C code, B03, 1.7].
The sensor fields are refreshed every frame by `sc3_ai_refresh_sensors` (0x235b00) from the *state-query table* `sc3_fighter_query(brain, fighter, idx)` (0x251840, 47-entry jump table at 0x4d1d60):
`+0x868 |= query(self,0x12)`, `+0x86c = query(self,0xe)`, `+0x870 = query(self,0x11)`, `+0x874 = query(opponent,0x13)`, `+0x878 = opponent.byte[0x2384]`, `+0x888 = query(opponent,10)`,
`+0x88c = sc3_00233ff8(brain)`, `+0x894 = sc3_002340a8(brain)` (float), `+0x890 = self.u16[0x259a]`.

### 1.4 Execution loop `sc3_ai_step` (0x235d60) **[C]**

State byte `brain+0x824`: 0 = run next token, 1 = INPUT in progress, 2 = re-run immediately. Per call: if no script is running (`+0x10b0==0`) return 0; run `sc3_ai_vm_step` until it does not
request "re-run"; if the INPUT counter has not expired apply the pad (`sc3_ai_apply_pad`). Returns 1 when the record ended (`END`; a pc that wraps to 0 at the record's end returns 0), after which the brain picks another command (section 4 of `06`). The B03 step's gates (the stop on status value 9, the reserve wait, the driven commands) are in 1.7.
`brain+0x1440` = pc, `brain+0x1438`/`+0x143c` = lengths of the two active records (`+0x828`/`+0x82c` pointers), `brain+0x10b0` = running flag.

### 1.5 Body structure of a record (as authored)

A record = `ID START ATB(+combo dwords) ATK(A B C ATTR)` + body. The body is a sequence of *alternatives* each terminated by `END` (0x50005); the first alternative is entered at the first body token;
`RAND`/`IF`/`GOTO` jump (in dwords) between alternatives. Typical combo macro (`cmd_01_3B_COMBO`): press `B+...`, wait 0x14 frames, `IF cond 8 (opp hit flag) -> +2`, `END`, ... i.e. "if the previous attack connected, continue with the next press, else end".
`cmd_01_crh2K_B_COMBO` etc. use `OP3 (-38)` to loop. A weighted-random macro (`*_RAND`) is a list of `RAND pct,offset` followed by input groups.
(See `tools/ee_movevm.py` for a disassembler implementing these semantics.)

ATTR flag bits (debug strings at 0x4d07c8-0x4d0830) **[C names, L meaning]**: bits 0-7 = `0`..`7` (attack property flags; bit7 set on horizontal A/K attacks), bit8 `S` (special/non-attack), bit9 `U` (high),
bit10 `M` (mid), bit11 `L` (low), bit12 `D` (attack with knock-down/"down"), bit13 `G` (grab/throw).

### 1.6 The AI framework in B03 (load, set-up, frame step, dispatch tables) **[C code, B03 addresses, 2026-11-25]**

The remake follows B03 (`08` 7), so this section gives B03 addresses; the A10 ones of sections 1.1-1.5 map through
`data/ee_symbols_b03.csv` (`sc3_ai_vm_step` 0x235b80, `sc3_ai_step` 0x235878, `sc3_ai_apply_pad` 0x2356e0, `sc3_ai_set_input` 0x235580,
`sc3_ai_clear_sensors` 0x235590, `sc3_ai_refresh_sensors` 0x235618, `sc3_set_fighter_pad` 0x251270, `sc3_fighter_query` 0x251358,
`sc3_ai_event_query` 0x242428, `sc3_ai_think` 0x22dce0, `sc3_ai_think2` 0x22f3a8, `sc3_ai_rand` 0x22c240, `sc3_ai_set_tactic` 0x22c968;
all `exact` matches of the A10 functions). The AI code is the 486 functions of B03 0x22bb18 .. 0x251c20 (140 KB, of which the
tactics and recognisers are 94 KB).

**Data.** Each fighter's command file is a1 slot `id x 8` = the dongle chunk of that id (`02` 5.1, `formats/root-a1-data-tables.md` 3).
The brains are `0x44bd28 + side x 0x1ad8` (side = fighter byte `+0x22c0`; the second brain 0x44d800); per-side objects:
`0x452740 + side x 0xd0` (the pad history of 3.3 and the dispatcher's state), `0x4528e8 + side x 0x14` (the first word = the fighter,
`FUN_00242800`), the move memory `0x452930` (`06` 9.4).

**Who loads it.** `FUN_001aa7c8` (the battle load; phase 1's frame 0 for a side phase 0xa has reloaded, whose `+0x26d8` it cleared: P1 first
unless a player holds P1's side, `+0x22c6` = 0, the file in and the flag `+0x3de4` set at the phase's frame 6, 6 and 5 [C code + C capture `reload_standard1.json`, 2026-12-23; ported
`Ai.load_missing` / `file_in`]) ->
`FUN_001aa788` (once per fighter, flag `+0x26d8`, buffer `+0x26dc`) -> `FUN_00236bf0` ->
`FUN_0022d5a0` (brain init: `+0x10` = fighter, `+0x14` = opponent, clears) -> `FUN_00236d70`: `+0x3de0` = the buffer, and when the
resource id `+0x2322` (`FUN_001d5fa8`, `04` 2.2.1) is >= 0 the task COMLOAD `sc3_ai_comload` (0x234fd8) loads the file (dongle queue or a1,
`02` 5.1). TECLOAD `sc3_ai_tecload` (0x235158) loads the move-list text slot `id x 8 + k` with k from the language `DAT_0041983c`
(`FUN_002339e8`: 0 -> 1, 1 -> 2, 2 -> 2, 3 -> 5, 4 -> 3, 5 -> 6, 6 -> 4, 7 -> 7; `formats/root-a1-data-tables.md` 1.1). The COMLOAD
task's status word (`+0x60`, written by `sc3_load_olk_slot` through its `param_5 + 8`) drives the task 0x234df0: on status 1 it runs
the set-up chain, on 2 and 3 only the ready flag:

| step | function | effect |
|---|---|---|
| 1 | `FUN_001a5ba0(arena, size)` | commits the file's size, rounded up to 16, in the memory arena (`+0x28 / +0x30` advance, `+0x34` shrinks) |
| 2 | `FUN_00235130` | `+0x858` = the loaded size & 0xffff, `+0x860` = 1; the loader reads whole sectors, so the size is the file's rounded up to 0x800 (slot 280's 123536 bytes give 0xe800, slot 184's 152624 0x5800) [C capture] |
| 3 | `FUN_00233d88(b, f)` | `+0x10` = f, `+0x14` = f `+0x22cc` (the opponent), `+0x30` = 1, clears `+0x1440 +0x820 +0x824 +0x10bc +0x10dc` and `+0x14c4 .. +0x14e0` |
| 4 | `FUN_0022d6d0` | the full reset (`06` 9.9) |
| 5 | `FUN_00235280` | section 0: `+0x1438` = size / 4, `+0x828` = base, `+0x840` = 1 |
| 6 | `FUN_00235320` | section 1: `+0x10a8` = its first dword, `+0x40` = the entries |
| 7 | `FUN_00235460` | section 4 -> `+0x3c` |
| 8 | `FUN_00233d48` | clears `+0x10c0 +0x1440 +0x820 +0x10ac +0x30 +0x824 +0x10b8 +0x10bc +0x10b0`, `FUN_00234dd0` |
| 9 | `FUN_00235380` | section 2 -> `+0x28` |
| 10 | `FUN_002353c0` | section 5 -> `+0x2c` |
| 11 | `FUN_00242800(0x4528e8 + side x 0x14, f)` | the per-side fighter word |
| 12 | - | fighter `+0x3de4` = 1: **the AI ready flag** |

Sections 3 and 6 are not read by the set-up, nor later: in the whole image only eight instructions access `+0x3de0` - the two
stores of `FUN_00236d70` and the six loads of the set-up's section readers (steps 5 .. 7, 9, 10; sections 0, 1, 4, 2, 5)
[C code, 2026-11-26]; no other reader of the file's address was found [L]. The full reset (step 4) starts with `FUN_001fd588(DAT_00419690 x 0x100 +
DAT_0041968c)` (the layout x 0x100 + the stage id) -> `FUN_001fcc28(0x527470, key)`: it builds **the stage's area polygon** at
0x527470 [C code]; its only readers are AI functions (`FUN_002305e0`, `FUN_00230380`, `FUN_002306f8`, `FUN_00230768`, `FUN_00251210`,
through `FUN_001fd2d0` / `FUN_001fd378`), the ring-edge side of the AI's senses. The captures do not hold it (it lies past their
ranges); the area words computed from it equal the game's on every think frame (1.8).

**The polygon** [C code + data, B03, 2026-11-25]. A switch on the key picks a table record {s16 n, the points (n x (f32 x, f32 z)),
n flag bytes, a centre pointer}; keys it does not list take the default record 0x42e328 (19 points; stage 0, the stages from 0x1a,
the intro's stage 50). The records (0x42e150 .. 0x42ef08, 31 tables): the stages 1 .. 0x19 with layout 0 each have one (the keys
0x103, 0x108, 0x10a, 0x10c and 0x10e share their layout-0 table), and the stage 1 (keys 0x101 / 0x201: the square of half side 5,
flags 0 / 1), 9 (0x109: its square with flags 0 instead of 1) and 0x10 (0x110, 0x210) layouts have their own. Every table closes on
its first point (x, 0) and runs counter-clockwise from the +x axis; every centre pointer is 0. The polygon at 0x527470:

| Offset | Content |
|---|---|
| `+0x0` | the centre (0, 0, 0, 1), or the table's |
| `+0x10 + 0x10 i` | point i (x, 0, z, 1) |
| `+0x210 + 0x20 i` | edge i (point i - 1 to point i): s16 i - 1, s16 i, u8 the table's flag byte i, u8 `past`, s16 i, f32 point i - 1's angle, f32 point i's angle, vec4 point i - point i - 1 whose w (`+0x1c`) is 1 / length |
| `+0x610` / `+0x612` / `+0x614` | u16 n, s16 the key, the centre pointer |

The angles are `FUN_00100c28` (atan2 in turns, the VU0 program of 1.11: rounded toward zero, so the square's first corner is
0x3dffffff, one step under 1/8) of (z - c.z, x - c.x) taken into 0 .. 1, an angle 0 past point 0 counting 1 (the closing point). `past` is 1 when the centre's foot on the edge's line falls off the edge (a negative dot product of the edge with
the centre - point i - 1 or with point i - the centre). Edge 0 keeps its direction and `past` from before (never written).

**The readers** [C code, B03; disassembly where the decompiler garbles them]:

* `FUN_001fd1b8(poly, pos)`: atan2 of the position (less the centre when the pointer is set) in turns, -0.5 .. 0.5.
* `FUN_001fd208(poly, a)` returns the **edge record**: for a >= 0 from edge 1 up while the edge's end angle lies below a; for a < 0,
  with r = a + 1 (`FUN_0012f688(a, 1.0)`), from edge n - 1 down while its start angle lies above r.
* `FUN_001fd2d0(pos)`: with d = pos - the edge's point i, the y of d x the edge's direction (VU0 `vopmula / vopmsub`) below 0 means
  outside: 1 when the edge's flag is set, else -1; inside 0.
* `FUN_001fd378(pos, out)`: outside -1 (flag 0) or -2 (flag set), `out` left as it was. Inside, the distance v: with `past` 0 the
  cross product's y x 1 / length (the distance to the edge's line); with `past` 1 the same while the position projects onto the edge,
  else the smaller of its 3D distances to the edge's two points (the fighter's height counts). `out` = v; the result is 0 from 3.0 on,
  else (3.0 - v) x 0.3333333 for flag 1 and x -0.3333333 for flag 0 (what the flag marks is not settled [H: a wall versus an open
  edge]; stage 9's square and the layout 0x201 set it on every edge, the layout 0x109 and stage 1 on none).
* `FUN_00251210(b)` (think's step 6, 1.8): `+0x18` = `FUN_001fd378`(own position `+0x4450`, `+0x20`), `+0x1c` = the same of the
  opponent (`f + 0x22cc`) into `+0x24`; `FUN_00242110` copies the four words to the side's word block, read by the keys 0x13 .. 0x16
  (1.9).

The port is `remake/engine/ai_area.gd` (`AiArea`, the 31 tables copied from the image), built by `AiBrain.full_reset` and read by
`AiThink.area`; `test_ai_think.gd` checks the build, the edges, the sides and the distances from the code.

**The port's wiring** (`remake/engine/ai.gd`, `Ai`; `test_ai.gd`; phase 6 stage 6.5a). `Bout.enable_ai(humans)` does the match
reset for both fighters and loads **both** sides' command files, a human's too (the mood seeding draws libc four times a side,
1.9), at the port's free buffers `0x1a00000 + side x 0x40000`; the computer's sides get the control type 2 (`FUN_001b1980`).
`RoundFlow.fight()` runs `FUN_0019f9c0` x 2 and `FUN_00242940` at phase time 0, then `FUN_00242978` each tick while the pause
word `0x419774` (`FUN_001997d0(0x419754)`) is 0, which in the arcade it always is: the pause controller's state word is only 0 or 4 and only its states 1 / 2 / 3 / 7 / 9 set that word (`formats/model.md` 5.10) [C code + PCSX2x6 probe, 2026-11-27; corrected: earlier "L: the start delay `FUN_001995d0` is not ported"]; the phase's first tick's `FUN_001995d0(0x419754, 3)` (not in mode 7) is no delay: it resets the controller (`+0x20` = 0, its state 0, or 4 in mode 0x10) and picks its menu id (`FUN_00253ea8`). The port's phase step belongs to the head of the next
frame, so it runs after every task (`Bout.scene_update`, `06` section 12). `Bout.world_step` runs the dispatcher after the feet's
contacts and the statistics, where the feet task runs its fighters' part (`RoundFlow.world_feet`: the count above 2, no
freeze), outside the phases 0x14 / 0x15, with neither fighter held, both ready, the memory profile not 2, for each fighter with
`+0x238e` set. The port keeps the control type 2 on a human's fighter (its pad is decoded like a CPU pad), so the dispatcher
records and treats a human's side as type 1; `Bout.step` leaves the pad words of an AI side alone. Not ported: the demo input
(type 0x41) and the dummy types that no code of the arcade writes (1.14): each such call is counted in `Ai.unknown`. A side
whose command file is missing gets no AI. The tactics are ported (1.10 - 1.13), and so are the two dummies the training uses
(1.14).

The viewer enables the AI in every bout of the arcade's flow (stage 6.5b): the attract director sets both brains' levels at its
fight frames (`06` 9.7), the Standard run passes its final opponent and level adjustment (`06` 9.8), the Legend run its battle;
in training the CPU mode sets the computer's side (1.14).

**The load in the captures** [C capture, `ai_attract3.json`, `ai_standard1.json`]: on a bout's counter 0 the match reset
`sc3_match_state_reset` clears the ready flag and runs `FUN_00231700` (the brain's init `FUN_0022d5a0`: `+0x15fc`, `+0x1638`,
`+0x1658`, `+0x16c4` cleared, `+0x171c / +0x1720` = -1, `+0x1604` kept; the side object's last-type word cleared); on counter 1
`sc3_ai_comload` clears `+0x840`; on counter 5 (the attract) or 9 (the Standard bout's phase 6) the loader task runs the chain above.
These are the only brain changes on those ticks, and the resource id `+0x2322` x 8 is the command file's a1 slot in every captured
bout. The port (`remake/engine/ai_brain.gd`, `AiBrain`) applied to the frame before gives the next frame's brain byte for byte at all
of them (2 match resets, 4 set-ups: `remake/tests/test_ai_brain.gd`, `SC3_AI_CAPTURE`).

**Which files the arcade loads** [C code + capture, 2026-11-26]: the resource id x 8, so the roster's fighters load their own slots,
Abyss (0x26) 304, Night Terror (0x27) 312 and Amy (0x30) 384. Olcadan's resource id is his random pick, so the legacy-layout file of
char 37 (slot 296, `formats/root-a1-data-tables.md` 4) is never loaded; the legacy slots 320 .. 336 belong to the ids 40 .. 42,
which are not in the roster [C code]. All 30 command files set up with their section pointers inside the file (`08` 5.1, the content
check).

**The per-side object** (`0x452740 + side x 0xd0`) [C code + capture]: `+0x10` the fighter, `+0x30 + side x 4` the dispatcher's last
control type, `+0x50` the training dummy's object (`FUN_00236fc0`: `+0xc0` points to it, `FUN_00251260` clears its first two words, its
behaviour table `+0x5c` (= side `+0xac`) the default 0x4b4668; `FUN_00237ce0`: its `+0x10` the fighter, `+0x14` the opponent).

Other per-fighter inits: `FUN_00231700(f)` (`FUN_0022d5a0`, `FUN_00236f90` /
`FUN_00237088` on the history, `FUN_00242800`), `FUN_002317c0(side)` (`FUN_0022d6d0` + `FUN_00242800` on `DAT_0041ad10[side]`),
`FUN_00231828(side)` (the mood seeding `FUN_0022d8a8` + `FUN_00242800`).

**Where it runs in the frame.** The bout's feet task `FUN_001ddc58` (priority 0x15e, after the world step) calls, in order: the points the stage's occluders keep in view, both fighters' deferred
opponent flags and an attacker's copy of the other's contact frames (`06` 12.1 "The feet task"), the statistics `FUN_002fbe50`, then - only when `DAT_00419838` is 0, the count `+0x28` is above 2
and `sc3_fighter_ready(f, 1)` holds for both fighters - the feet `FUN_001bcec8` and the weapon tips `FUN_00281778` of both (`06` 8.0.10) [corrected 2026-12-25:
named before the test], `FUN_001a4210` when the mode is 0x14 (dead in the arcade), then, unless
`DAT_00419702` is 2, `FUN_00237a00(f)` for each fighter whose `+0x238e` (status flag 0x1e) is set, then the life bars `FUN_002dfca0`.
`FUN_00237a00` -> the dispatcher `FUN_00237a48(0x452740 + side x 0xd0, f)` (table of 3.3). The dispatcher keeps the last control type
in the side object's `+0x30 + side x 4` and clears the word two slots later when it changes; the types 5 .. 0x2c and 0x42 .. 0x66 go to
`FUN_002370a8`, which calls the virtual `+0x24` of the sub-object at `+0x50` (vtable 0x4b4668 at its `+0x5c`, pointer at `+0xc0`) [the
training dummies, `06` 9.10].  Checked [C capture, 2026-11-26]: on the fight-phase frames of `ai_attract3.json`, `ai_standard1.json`,
`ai_training1.json` and `ai_training2.json` the port's two side-object words equal the game's on all 5948, 8910, 6268 and 6108
fighter frames (control types 1, 2, 5 and 0x60; `test_ai.gd`).

**The AI step `FUN_00231650(f)`.** When `+0x3de4` is set: `FUN_0022d868(b)` (clears the per-frame fields), then `sc3_ai_think(b)`;
when that returns 0, `FUN_00230090(b, &w1, &w2)` builds two pad words and the step writes `+0x22d8 = w1`, `+0x22dc = (w1 ^ old) & w1`,
`+0x22e8 = w2`, `+0x22ec = (w2 ^ old2) & w2` (presses only). When think returns non-zero the step writes nothing (the VM's INPUT
tokens and the tactics write through `sc3_set_fighter_pad`, 3.3). `FUN_00230090` maps the brain's request words:

| `+0x15f0` bit | pad bits | | `+0x15f0` bit | pad bits |
|---|---|---|---|---|
| 0x2000 | 0x440 | | 0x40 | 0x40 |
| 0x8000 | 0x840 | | 0x80 | 0x1040 |
| 0x4000 | 0x1440 | | 0x40000 | 0x2040 |
| 0x10000 | 0x1840 | | 0x80000 | 0x1040 |
| 0x10 | 0x2040 | | 0x20000 | 0x40 |
| 0x800000 | 0x2440 | | 0x100000 | 0x840 |
| == 0x200000 | 0x200 | | == 0x400000 | 0x100 |

The four bits of the first column's first rows (0x2000, 0x8000, 0x4000, 0x10000) also clear `+0x15ec` and `+0x1654`. `+0x15ec` bits
2 / 1 / 4 / 8 add 0x1000 / 0x2000 / 0x400 / 0x800 (directions); when `+0x1654` is set, `+0x15f0` bits 0x100 / 0x200 / 0x400 / 0x800 become
bits 1 / 2 / 4 / 8 of the second word. The second word is the decoded button word (A 1, B 2, K 4, G 8; the fighter's 1ST task decodes
`+0x22e8 / +0x22ec` anew from `+0x22d8`, section 7.1).

**Starting a tactic `FUN_00243a90(b, action, key)`.** Stores the key in `+0x1a24` (s16), clears `+0x1528` and `+0x165c`, then may
override the action (o = the opponent `b +0x14`, own = `b +0x10`):

* when o `+0x25a0` is 0xd or 0xf or o `+0x257a` is 0x4d: an action 1 .. 0x1d is overridden when own `+0x3b30` < 2.0; action 0x24
  when the key is 5 or 6, or (mode 2) when own `+0x3b30` > 1.0 and o is Yoshimitsu (`+0x2320` 0xf) in motion `+0x412` 0x26c / 0x26f.
  The override draws f = `FUN_0022c1c8()`: f <= 0.5 -> 0x24; else g = `FUN_001030f8(own + 0x4450)`, h = `FUN_0022c1c8()`: 0x37, or 0x38
  when 2h + 1.5 <= g and not mode 2 (two AI draws when f > 0.5, one otherwise);
* then, when o is Ivy (`+0x2320` 0xb) in motion `+0x412` 0x1d7 / 0x204 / 0x1dd, the key is 0x71 or 100 and the action is 1 .. 0x1d:
  one more draw, below 0.5 -> 0x20.

Then it jumps through the 69-entry table `0x4d0be0` [action - 1] with the action in `s0` and the brain in `s1`. Every handler
passes the action to `FUN_002432a8(b, action)`, which shifts the tactic history (`+0x1510 .. +0x1518` <- `+0x151c .. +0x1524`) and
stores **the current action in `+0x151c`**, clearing `+0x1520 / +0x1524`; the handlers 1 .. 0x1d reach it through
`FUN_00243268(b, action, bit)` -> `FUN_002432d8` -> `FUN_00243320(b, action, -1)` (`+0x14ec` = `FUN_0024f4a0(action)`, `+0x14f0` =
action) [C code; the capture's coverage reads `+0x151c`, `tools/motion_capture.py --ai`]:

* actions 0x01 .. 0x1d: `FUN_00243268(b, action, 1 << (action - 1))`, `FUN_00244b70` (clears `+0x156c`, the result goes to `+0x1654`) and the tail
  `FUN_00243630`; action 0x10 also calls `FUN_00243320(b, 0x10, 0x270f)` and `FUN_0022daf8` (1.8) [corrected 2026-11-25: earlier
  "`(b, key, ...)`"; the handlers load the action, `s0`, as the second argument];
* actions 0x1e .. 0x45: `FUN_002432a8(b, action)` and then the tactic function:

| action | function | action | function | action | function |
|---|---|---|---|---|---|
| 0x1e | 0x249d48 | 0x29 | 0x247240 | 0x3b | 0x249bd8 |
| 0x1f, 0x2c | none | 0x2a | 0x249ec8 | 0x3c | 0x24a408 |
| 0x20 | 0x245538 | 0x2b | 0x249ff8 | 0x3d | 0x24a518 |
| 0x21 | 0x245908 | 0x2d | 0x24a0c0 | 0x3e | 0x24a950 |
| 0x22, 0x24, 0x3a | 0x247fd0 | 0x2e, 0x2f | 0x24a220 | 0x3f | 0x24ac48 |
| 0x23 | 0x247e58 | 0x30 .. 0x33 | 0x244f60 | 0x40 | 0x24b758 |
| 0x25 | 0x245a68 | 0x34 | 0x2451f0 | 0x41 | 0x24d928 |
| 0x26 | 0x2460f8 | 0x35 | 0x247560 | 0x42 | 0x24c578 |
| 0x27 | 0x246878 | 0x36 | 0x247780 | 0x43 | 0x24bd08 (a call, not a tail) |
| 0x28 | 0x246d60 | 0x37 | 0x2478d8 | 0x44 | 0x24a7a8 |
| 0x39 | 0x2473a0 | 0x38 | 0x2479f8 | 0x45 | 0x24a8b8 |

**Situation keys `sc3_ai_event_query` (0x242428, keys 1 .. 0x83)** -> recogniser:

| key | function | key | function | key | function |
|---|---|---|---|---|---|
| 1 | 0x23f5c8 | 0x2b | 0x241ff8 | 0x3c, 0x3d | 0x23f9a8 |
| 2 | 0x23f638 | 0x2c | 0x242010 | 0x3e .. 0x41 | 0x241160 |
| 3 | 0x242170 | 0x2d | 0x2403a0 | 0x42 .. 0x45 | 0x241290 |
| 4 | 0x242298 | 0x2e | 0x240520 | 0x46 .. 0x49 | 0x241400 |
| 5 .. 8 | 0x23f658 | 0x2f | 0x240608 | 0x4a .. 0x69 | 0x241a28 |
| 9 .. 0xe | 0x23faa0 | 0x30 | 0x2406c8 | 0x6a .. 0x6d | 0x241eb0 |
| 0xf .. 0x11 | 0x23f848 | 0x31 | 0x240768 | 0x6e .. 0x71 | 0x242028 |
| 0x12 | 0x23f600 | 0x32 | 0x240800 | 0x72 | 0x242390 |
| 0x13, 0x14 | 0x240ed0 | 0x33 | 0x2408b0 | 0x73 .. 0x7d | 0x241ba8, 0x241be0, 0x241c18, 0x241c50, 0x241c88, 0x241cc0, 0x241cf8, 0x241d30, 0x241d68, 0x241da0, 0x241dd8 (one each) |
| 0x15, 0x16 | 0x240d20 | 0x34 | 0x240978 | 0x7e | 0x241de8 |
| 0x17 .. 0x1e | 0x240090 | 0x35 | 0x240a40 | 0x7f | 0x241e00 |
| 0x1f .. 0x26 | 0x240218 | 0x36 | 0x240b18 | 0x80 | 0x241e30 |
| 0x27 | 0x241fb0 | 0x37 | 0x240bc0 | 0x81 | 0x241e60 |
| 0x28 | 0x241fc0 | 0x38 | 0x240c68 | 0x82 | 0x241e88 |
| 0x29 | 0x241fd0 | 0x39 | 0x2410f8 | 0x83 | 0x2423f8 |
| 0x2a | 0x241fe0 | 0x3a, 0x3b | 0x241078 | | |

**Sensors `sc3_fighter_query(b, f, idx)` (0x251358).** idx >= 0x2f returns 0; otherwise `s0` = f, `a1` = f `+0x22cc` (its opponent),
the result register starts at 0 and the jump table `0x4d1760` picks an inline case (0x251398 .. 0x251a64; 0x251a64 is the common exit).
Case addresses (low 16 bits, base 0x250000): 0:13e8 1:1398 2:1418 3:13c0 4:13f0 5:1428 6:1408 7:1410 8:1400 9:1438 a:1488 b:1468
c:1480 d:1490 e:14f0 f:1510 10:1558 11:15a0 12:1608 13:15e0 14:1610 15:1628 16:1660 17:16e8 18:1738 19:17f0 1a:1810 1b:1830 1c:1850
1d:1790 1e:17d8 1f:1870 20:1948 21-23:1a64 24:19d8 25:1448 26:1458 27-29:1a64 2a:19f0 2b:1a20 2c:1a30 2d:1a40 2e:1a58.
**Sensors 0x21, 0x22, 0x23, 0x27, 0x28 and 0x29 always return 0.** Decoded so far (`v0` = f `+0x2574`, `v1` = `+0x2576`, `flag n` =
byte f `+0x2370 + n`): 0 -> 1; 1 -> v0 == 1 and not flag 3 and v1 != 4; 2 -> v0 == 3; 3 -> v0 in {1, 3} and v1 != 4; 4 -> v0 == 2;
5 -> v0 == 4; 6 -> flag 2; 7 -> flag 3; 8 -> flag 6; 9 -> v0 == 5; 0x25 -> v0 == 6; 0x26 -> v0 == 7; 0xa -> flag 0x20; 0xb -> flag 0x1b and
flag 0; 0xc -> flag 0x23; 0xd -> without an attack record (`+0x3b5c`) flag 0x21, with one 0 when the motion clock `+0x430` is past the
record's `+0x38`, 1 when it is past `+0x36` - 6.0, else flag 0x21; 0xe -> flag 0x22 and the opponent has no flag 3; 0xf -> the attack id
(record `+0x4e` & 0xfff) in [0, 0x10) or [0x20, 0x30); 0x10 -> the attack id in [0x10, 0x20) or [0x30, 0x40);
0x11 -> flag 0x22, the opponent without flag 3, then the opponent's hit class `+0x3a68` (< 9, else 1) through the nested table 0x4d1820;
0x12 -> byte `+0x23a9`; 0x13 -> f's hit class `+0x3a68` (< 9, else 0) through 0x4d1850 (classes 3 .. 6 and 8 -> 1, the rest 0);
0x17 -> the attack record's hit type `+0x32` - 0x1b (< 0x65) through 0x4d1880, true for the types 0x1b, 0x41, 0x43, 0x47, 0x49,
0x4b, 0x5b, 0x6d, 0x6f, 0x7f, then further tests; 0x2a -> **the brain's own fighter** (`b +0x10`) `+0x257a` - 6 (< 0x73) through
0x4d1a20, true for `+0x257a` in 6, 8 .. 9, 0x10 .. 0x14, 0x18, 0x25, 0x28, 0x31, 0x40 .. 0x41, 0x48 .. 0x49, 0x4c .. 0x4d, 0x58,
0x62 .. 0x66, 0x70 .. 0x78. The other entries (0x14 .. 0x16, 0x18 .. 0x20, 0x24, 0x2b .. 0x2e) read `+0x2574 / +0x2576 / +0x257a`,
`+0x25e1`, `+0x3bb6`, `+0x3bb8`, `+0x25a0`, `+0x2592`, `+0x237a` and the attack record; their exact tests are in 1.7.

**Jump tables Ghidra does not follow** (read them from the image, `tools/ghidra/Disasm.java` for the code): the tactic table 0x4d0be0,
0x4d1050, 0x4d1090, 0x4d1110, 0x4d1130, 0x4d1150, 0x4d1170, 0x4d1330, 0x4d1350, 0x4d1370, the sensor table 0x4d1760 and its nested
tables 0x4d1820, 0x4d1850 (9 entries each), 0x4d1880 (0x65), 0x4d1a20 (0x73).

**Random numbers.** `FUN_0022c1c8` (a float in [0, 1)) and `sc3_ai_rand(n)` (`int(f x n)`) each rotate their own index (`0x44bd00` /
`0x44bd04`, `(i + 1) & 3`) over the generators: 0 MT19937 `FUN_00154d68`, 1 Park-Miller `FUN_00154f98`, 2 TT800 `FUN_00155078`,
3 taus88 `FUN_001551c0` (`remake/engine/game_rng.gd`); the VM's RAND and the mood seeding draw the libc `rand` float
`FUN_00154d30 = (FUN_0036f300() & 0x7fff) / 32768`, whose 64-bit state is at `*(0x4b07d8) + 0xa8` = **0x4b0590** (A10 0x4b0b90).

**Captured in the attract [C capture, `tools/motion_capture.py --ai`, `work/captures/ai_attract3.json`: 5000 frames over three
attract bouts, 2026-11-25].** Each frame holds both brains, the AI globals (0x44bd00 .. 0x44f2e0, 0x452740 .. 0x452c80), the libc
state and each fighter's `+0x3de0 .. +0x3df0`; the capture names the a1 slot whose bytes the command file equals.

* The command file at `+0x3de0` is byte for byte the a1 file of the fighter's slot `id x 8` in every bout (P1 / P2: 280 / 208,
  24 / 240, 64 / 184, and 8 / 56 of the bout before): the game runs the a1 data, as 02 5.1 says. During the next bout's load the
  pointer still names the old buffer while it is overwritten (no a1 match on those frames), then moves to the new buffer.
* Both sides keep control type 2 through the whole attract (side bytes 0 / 1). The levels `+0x15fc / +0x1604` follow the
  director (`06` 9 item 7) in every bout: 3 / 3 for both from the fight's start, 4 / 4 from its tick 300, 5 / 5 from 720, and from
  900 P1 5 / 5, P2 3 / 3. From the next bout's load until its fight the words read 0 / 5 (P1) and 0 / 3 (P2): `+0x15fc` is
  cleared there, `+0x1604` keeps the last bout's value.
* The ready flag `+0x3de4` is 0 on the bout's first four ticks (the bout counter 1 .. 4) and between bouts (318 of 5000 frames). The
  input flag `+0x238e` is set during the load, cleared from the bout's first tick, set again at tick 156 (the fight's start after
  the intro) and cleared at the bout's end, one side 182 ticks before the other in both finished bouts (P2 at 1890 / 1373, P1 at
  2072 / 1555). So the AI step runs from the fight's start to the end: on 3341 frames for P1, 2977 for P2.
* Coverage: P1 started 22 different actions (0x1 .. 0x3d; 0x24 18 times), P2 20 (0x24 17 times), on 30 / 28 different situation
  keys (`tools/motion_capture.py summary` lists them). Of the actions 0x1e .. 0x45 the attract starts 0x20, 0x23 .. 0x25, 0x2c,
  0x2d, 0x32 .. 0x35, 0x39, 0x3d and 0x44.
* The libc `rand` state changed between 4915 of the 4920 pairs of consecutive frames (it is drawn every tick, not only by the AI);
  the AI generator indices 0x44bd00 / 0x44bd04 changed between 346.

**Captured in a Standard bout [C capture, `tools/motion_capture.py --ai --standard`, `work/captures/ai_standard1.json`: 6000 frames
from the join, the human side idle, 2026-11-25].** The first bout of a Standard run (P1 char 0x24, P2 the computer's char 0x17):

* P1 (the human) has control type 1, P2 (the computer) type 2; only P2's AI step runs. The command files are again the a1 files
  (slots 288 / 184). The computer's levels `+0x15fc / +0x1604` are 0 / 0 on every frame (the first stage at the default difficulty,
  `06` 9.8).
* The ready flags come up on the battle's ninth tick (phase 6, the stage intro). In phase 7 (the entrances) the input flag is set
  on the human side for ticks 1 .. 239 and on the computer's side on the phase's last frame only; from phase 2 (the fight) both are set
  until phase 3, cleared through phases 3, 5, 0xa and the next round's phase 1.
* Round 1 ran the fight phase's full 2400 ticks (40 s) against the idle human: P1's life fell to 176.5 of 240, P2 kept 240, so the
  round ended on the clock (ROUND TIME <STANDARD> 40 s, `04` 5; `06` 1 and 2.1). In round 2 the computer took P1 to 107.8 by
  the fight's tick 903 (the capture ends at tick 2056 with the round still running).
* Coverage (P2): 15 actions started (0x13 19 times, 0x44 36 times; 0x36, 0x3c and 0x45 not seen in the attract), on 17 keys
  (0x1b on 2276 frames). Action 0x44 holds 2069 of the 4458 AI frames at level 0, but 1 / 40 of 3341 / 2977 frames at the
  attract's levels 3 .. 5: as `06` 9 item 4's level-dependent fallback weight of 0x44 (80 at level 0, 10 at 3, 0 above) predicts [L]. The libc state changed between 5982 of 5994 pairs of consecutive frames, the AI indices between 185.

Together the two captures start the shared handler of actions 0x1 .. 0x1d with eleven different actions and 16 of the 40
actions 0x1e .. 0x45 (0x20, 0x23 .. 0x25, 0x2c, 0x2d, 0x32 .. 0x36, 0x39, 0x3c, 0x3d, 0x44, 0x45). The training's two dummies are
captured by a third capture (1.14).

### 1.7 The command VM's step in B03 (tokens, pad, sensors) **[C code, B03; checked on captures, 2026-11-25]**

The port is `remake/engine/ai_vm.gd` (`AiVm`), checked by `remake/tests/test_ai_vm.gd`. This section corrects and completes 1.1 - 1.4
for B03.

**Who steps it.** `sc3_ai_think` returns 0 at once, clearing `+0x15ec / +0x15f0`, unless the battle phase `DAT_00419728` (A10 0x419d28)
is 2, the fight. It calls `sc3_ai_step` from one place: when the tactic state `+0x1524` (`FUN_00243398`) is 2 and a command runs
(`+0x10b0`, `FUN_00236af8`), it steps and returns 1 (1.8). The update of the actions 1 .. 0x1d, `FUN_00244c70`, steps it too [C code].
The path that tests bit 0x400000 of `+0x1638` and returns 0 without a step is `sc3_ai_think2` (0x22f3a8), which is dead: no `jal` and
no pointer to it in the B03 image [C code; corrected 2026-11-25: earlier given as think's]. Two wrappers are dead the same way (no
`j` / `jal`, no pointer, no `lui` / `addiu` pair builds their address) [C code; corrected 2026-11-26: earlier given as the training
dummies' step]: `FUN_00236ea8` clears the fighter's `+0x22d8 / +0x22dc`, sets the "driven" word `+0x81c` (`FUN_00236b38`, cleared by
`FUN_00236b48`) and calls `sc3_ai_step`; `FUN_00236f28` does the same with `FUN_00235a88`, the token loop on the second record
(`+0x82c`, `+0x143c` words) without the sensors and the reserve wait. The arcade's training dummies set their pads directly (1.14).

**`sc3_ai_step(b)`** (B03 0x235878):

1. Undriven (`+0x81c` 0) steps have three exits. With `+0x10b0` 0 the step returns 0. With `+0x10b0` 2 it runs `FUN_00235788` and,
   when that returns 1, sets `+0x10b0` = 0; it returns 0. With the fighter's status value 9 (`+0x2586`) non-zero and flag 0xf
   (`+0x237f`) clear it stops the command (`+0x10dc` = 0, `+0x10b0` = 0) and returns 0.
2. The sensors refresh (below).
3. In the reserve wait (`+0x1434` 0, START's default), while the pending motion of channel 1 (`+0x474`, s16, not -1) has a KH11 record
   whose attack index `+0x3c` is not -1, the step clears the guard bit 0x40 of the INPUT's pad word `+0x10d0`. It sends the pad through
   `sc3_set_fighter_pad` and returns 0; the record does not move.
4. The token loop. When `+0x10bc` (END) is 1, `+0x10b0` becomes 0 (undriven) or 2 (driven) and the step returns 1. In state 0 it runs
   `sc3_ai_vm_step` while that leaves state 2; the game has no limit there. Then, in state 0, after END the pc goes to 0 and the step
   returns 1; otherwise the pc moves on one word (to 0 past the record's last but one) and the step returns 0. In state 1 the step applies
   the pad: `sc3_ai_apply_pad` sends `+0x10d0` and takes `DAT_00399570` off the frames `+0x10d4` (an FPU subtraction). Below 0.5 frames it
   sets state 0 and pc + 1. The INPUT that a loop reaches therefore sends its pad in the same step.
5. **`FUN_00235788`** ends a driven command: 0 while the fighter's flag 0x1c is set. In the motions of a 46-entry table (status value 3,
   the jump table 0x4cfe80, `AiVm.MOTIONS_WAIT`) it starts the countdown `+0x44` at `sc3_ai_rand(16) + 5` and returns 1 when that runs
   out. In the other motions it returns 1 once channel 1's clock `+0x430` reaches its frame count `+0x420` less script register 5
   (`sc3_mscript_reg_get`: the s16 at A10 0x423a40 + (side x 0x100 + 5) x 2) less 1.

**`sc3_ai_vm_step(b, rec, n)`** sets state 0 and clears the fighter's press word `+0x22dc` before every token. Each token prints its
debug text with `sprintf` from the start of the 0x80-byte buffer `+0x1444`, ending at its NUL. The bytes after that NUL stay, so a
short text leaves the end of the last long one: the captures show `end!\0me=  1.0`. The tokens:

* **ID** (class 8) prints `command no = %08x` and moves on (state 2).
* **START** prints `[name]` and then `start!` over it. It sets `+0x10b8` = 1, clears the sensors and `+0x1434` (reserve wait), moves the
  pc on (0 at the end) and sets `+0x10b0` = 1.
* **ATB** reads the combo word into `+0x10d8` and passes the words up to the next token of classes 4 .. 7 (bit 18). It prints
  `ATB:combo=%x yarare=%x` with the last of them.
* **ATK** reads four words into `+0x10fc .. +0x1108` and the first body token. It prints `ATK:power=%x range=%7.3fm` and
  `  speed=%x`, clears the buffer and prints `  dir=` followed by the names of the direction bits `0`..`7`, `S U M L D G`.
* **RESERVE_NOWAIT / RESERVE_WAIT** (0x40004 / 0x40005) set `+0x1434` to 1 / 0, print their names and pass the next word too. Any other
  class-4 token reruns in place: the game hangs. The port cuts the loop after 0x1000 runs and logs the gap.
* **INPUT** clears the buffer and prints the mask's names and ` time=%5.1f`. It stores the frames (the next word, as a float) and the
  pad word, then sets state 1.
* **IF**. The comparisons 0x60001 .. 0x60006 on type 0x6000c read `+0x884` as a float. Type 0x6000d compares `+0x894` with value x 0.001
  (`mul.s`, rounded toward zero). The bit test 0x6000e, for 0x60005 / 0x60006 only, drops the value's bits 16 .. 18 and writes it back.
  Another type leaves state 2 on the offset word. The sensor conditions 0x60007 / 8 / 9 / b / 10 test `+0x868 / +0x86c / +0x870 /
  +0x874 / +0x878`. 0x60011 / 0x60012 test `+0x890` against 4 / 5, and 0x6000f tests the byte A10 0x399562. A jump goes to the last
  operand + offset, a fall-through to the last operand + 1, and only the sensor conditions clear the sensors when they jump. An unknown
  condition leaves state 2.
* **GOTO** jumps to the operand + offset; at the record's last word it leaves state 2 instead.
* **RAND threshold, offset** draws the libc float (`FUN_00154d30`). It jumps when `int(rand x 100)` is below the threshold (an unsigned
  compare), else falls through.
* **REVERSE** sets `+0x10c0` = 1.
* **CALC** stores its operands. Like **END** (`+0x10bc` = 1, `+0x10b0` = 0), CALC leaves state 0.
* A token of an unknown class prints `ERROR COMMAND!(%08x)`, and an unknown opcode prints nothing. Both leave state 0, and the step
  then passes the word.
* **Six shipped records lose an operand and jump out of section 0** [C data, 30 command files, 2026-11-26]. The target is the pc on the
  last operand + the word that stands there. Past section 0 the VM reads whatever follows it in memory [H, not captured], and the step
  then wraps the pc to 0 as past any record end [C code].

  | file (fighter) | command with the defect | defect | jump | commands that reach it |
  |---|---|---|---|---|
  | 208 (Yun-seong) | 0x97 `HURAMINGO` | `GOTO` without its offset; the next word is an `INPUT` token (0x10001) | word 2763 -> 68301 of 5232 | 0x1c, 0x2c, 0x40, 0x57, 0x5a, 0x5c, 0x97, 0xaa .. 0xac |
  | 240 (Li Long) | 0x40, 0x53, 0x55, 0x67, 0x6c (`..BG` throws) | `IF 0x60001, 0x6000c, 3` (level > 3) without its offset; 0x12800 (`INPUT`) is taken for it | words 76922 .. 77664 of 3656 | the command itself |

  In `HURAMINGO` the `GOTO` follows nine `RAND`s (25 % three times, 30 % six times), and every path to it enters at the first of them,
  so 4.96 % of the passes through the block take it. When
  the `..BG` condition fails, the fall-through reads the `INPUT`'s frame count as a token (`ERROR COMMAND`). The port reads its own memory
  at such a target and logs `AiVm.PAST_RECORD` with the word; the content check expects the two files' words and Li Long's
  frame counts, by the resource id (`08` 5.1; met in bouts: Yun-seong's 68301, Li Long's 76922).
  So **neither branch of Li Long's five records presses B+G** [C data, 2026-12-25]: the word taken for the offset is the throw's own
  `INPUT` B+G, its frames (10, 2, 3, 2, 2) follow. A scan of all 30 files (8,075 records with an `ATK` block, those with a `GOTO` left
  out) finds no other record of a power above 0 that presses nothing; the same five names press B+G in every other file that has them,
  Li Long's `..AG` throws and his 0x7e `BG_COMBO` work. The picker does draw them: their weights in section 4's blocks 0 .. 6 are 10 / 30 / 50 / 60 / 70 / 70 / 70
  (0x40, 0x53), 10 / 30 / 50 / 60 / 0 / 0 / 0 (0x55) and 10 / 30 / 50 / 50 / 50 / 50 / 50 (0x67, 0x6c). In the port the jump's pc wraps to
  command 0, `cmd_1e_G`, a guard of 3 frames; the game's outcome is not captured [H]. They are rare: none among the 281 commands Li Long's
  computer player started in 9.6 minutes of the port's fights at the levels 2 .. 6, against 5 working throws.

**`+0x884`, the IF variable** is the brain's second level. `FUN_0022c918(b, level)` clamps the level to 0 .. 6, stores it in `+0x1604`
and copies it through `FUN_002355f0` (clamped to 0 .. 12) into `+0x884`. Its writers are the full reset, the modes' level functions,
`FUN_002313c0` and the attract's schedule `FUN_001a7578` by the phase time.

**`sc3_set_fighter_pad(o, f, pad)`** (B03 0x251270; `o` = the side object `0x452740 + side x 0xd0`) works from the VSync counter, A10
0x399590 (B03 0x398f90). When the side's frame stamp `o + side x 4` plus 1 is not the counter, it clears the side's last pad `o + 8`.
When the stamp equals the counter (a second call in one frame), it rebuilds the frame before as `(+0x22d8 | +0x22e4) & ~+0x22dc` and
stores that in `o + 8`. It then writes `+0x22d8` = pad, `+0x22dc` = presses (`(pad ^ old) & pad`) and `+0x22e4` = releases
(`(pad ^ old) & old`), stores pad in `o + 8` and the counter in the stamp.

**The sensors** (`sc3_ai_refresh_sensors`, B03 0x235618, only while the brain is bound, `+0x30`):

| Word | Source |
|---|---|
| `+0x868` | `|=` query(own, 0x12) |
| `+0x86c` | query(own, 0xe) |
| `+0x874` | query(opponent, 0x13) |
| `+0x870` | query(own, 0x11) |
| `+0x878` | the opponent's flag 0x14 |
| `+0x888` | query(opponent, 0xa) |
| `+0x88c` | the sector `FUN_00233b10` |
| `+0x894` | the distance word `+0x3b30` |
| `+0x890` | status value 0x13 (`+0x259a`) |

The sector reads the bearing `+0x3b34` in turns. It takes x = -bearing for a negative bearing, else 1 - bearing. The sector is 0 below
1/16, i (1 .. 7) for x below i/8 + 1/16, and 0 above that.

The queries 0x14 .. 0x2e not given in 1.6 are listed below. They use `v n` = status value n (`+0x2574 + 2n`), `flag n` = byte
`+0x2370 + n`, and k = the attack record's `+0x32`; without an attack record (`+0x3b5c`) the tests on k are 0.

| Query | True when |
|---|---|
| 0x14 | v1 == 2 and v 0xf != 0 |
| 0x15 | k in {0x41, 0x49, 0x6d} |
| 0x16 | k in {0x1b, 0x43, 0x47, 0x4b, 0x5b, 0x6f, 0x7f} |
| 0x17 | either set (1.6's list) |
| 0x18 | k in {3, 0x13, 0x37} |
| 0x19 | k == 0x24 |
| 0x1a | k & 0x80 |
| 0x1b | k & 0x81 == 0x81 |
| 0x1c | k & 0x82 == 0x82 |
| 0x1d | k in {0x43, 0x5b, 0x7f} |
| 0x1e | k == 0x1b |
| 0x1f (0x251870) | see below |
| 0x20 (0x251948) | see below |
| 0x24 | flag 0xa |
| 0x2b / 0x2c / 0x2d / 0x2e | v3 == 0x20 / 0x22 / 0x23 / 0x25 |

**0x1f** needs an attack record. It is true when any of these holds:

* k & 0x5b is in {0x41, 3, 0x43, 0x47};
* the previous frame's value 0x13 (`+0x25e1`) is 5 and `+0x3bb6` is 2 or 3;
* that value is 4 and `+0x3bb6` is 1 .. 3;
* v 0x16 is 2;
* v 0x16 is 0x2b and the previous value 0x13 is 4.

**0x20** is 0 while 0x1f holds. Otherwise it is true when any of these holds:

* `+0x3bb8` (s16) is >= 4;
* it is >= 2 and the previous value 0x13 is 5;
* it is > 0 and that value is 4;
* v 0x16 is 1;
* v 0x16 is 0x2b and the previous value 0x13 is not 4.

**Against the game** [C capture]. Each fight-phase frame where a brain's command runs builds memory from two frames. From frame k it
takes the brain, its side object, the pad words and the generator states; from frame k + 1 it takes the fighters, the level word
`+0x884` and the tick's VSync. One port step is then compared with frame k + 1: the VM's words, sensors and text, the side's stamp and
last pad, and the fighter's pad words.

| Result | `ai_attract3.json` | `ai_standard1.json` |
|---|---|---|
| Steps checked | 1079 | 304 |
| Equal byte for byte | 1042 | 300 |
| Equal once libc moves on by up to 6 draws first | 2 | 0 |
| Think's work (stage 6.4): command starts | 31 | 3 |
| Think's work (stage 6.4): VM's words unmoved | 3 | 0 |
| Off the game | 1 | 1 |

Findings:

* **The RAND draws libc.** The draw is the tick's first libc draw in nearly every step: frame k's state matches, though the game draws
  libc ~600 .. 1300 times a tick.
* **The capture reads VSync late.** It reads the counter 0 or 1 vblank after the tick: always 1 in the attract capture, mostly 0 in
  the Standard one. The tick's value is the stamp a side wrote in it.
* **Off in the attract, frame 2913 P1.** The side's last pad and stamp equal the port's, but the fighter's `+0x22d8 / +0x22dc` are 0.
  The frame was read inside the next tick: `sc3_fighter_task_1st` clears `+0x22dc / +0x22d8 / +0x22e4` when its input gate is off, and
  the counter `+0x4388` that names the frame moves only in `sc3_fighter_task_2nd_hitreact` behind it [C code]; flag 0 rises there too.
* **Off in the Standard bout, frame 1143 P2.** Frame 1142 was read mid-tick. Its text `ATK:power=25003 yarare=45` is ATK's `sprintf`
  half written over ATB's, so the capture's settle reads (two equal reads) can keep a torn frame.

**Frames read inside the tick** [C code and data, 2026-12-23]. sc3_frame waits for its frame time (`FUN_00155520`, whose first call
after a vsync stores the vsync counter `0x399590` [B03 `0x398f90`] into `0x3db688` [`0x3db088`]) and then for the vsync (frame state
`0x39954d` 0xff / 0xfe). So a read lies inside a tick when that state is 0 or more and the two counters differ. The frame counter
`0x399588` [`0x398f88`] rises in the VSync interrupt, the vsync counter in the next tick's first step (FUN_0012fd70 [B03]), and that tick
begins before the interrupt, a median of 9.9 ms before it (up to 18.5), while the state is still below 0; by the interrupt it has
moved the wind root, but never a fighter's words (pads, places, matrix arrays, `+0x4388`: 0 of the 1,173 ticks of an attract bout)
[C live, 2026-12-23]. A capture of fighters may so take the state below 0 for the tick's end; `tools/intro_capture.py` and
`tools/light_capture.py`, which read the stage's tasks, the wind root and the lights, wait for the end itself (`tick_end`). On the eleven older
captures of `--ai` on disk every frame that this section and 1.10 call torn, or read before the update, is such a read or follows one
(`test_ai_vm.gd` checks each).
`tools/motion_capture.py` waits for the end of the tick since (`tick_done`; its captures hold `whole`: true), and none of its frames
is torn. The frames of an older capture that the tests name (`TORN_KNOWN`, `OFF_FLOORS`, `THINK_FLOORS`) stay as they were read.

**The generators at the AI's step** [C code; C capture, 2026-12-23]. The same waiting loop draws the generators thousands of times
until the frame's time is up (`03` 4.1 "Between frames"), so no read between two ticks tells the states a tick starts from. With
`--exact` the tool's stub on the AI's call (`09` 9.3) copies them, `sc3_ai_rand`'s two indices and the vsync counter just before each
side's step, for the last 32 ticks (`rng1` / `rng2` of a frame, `lost` for the ticks no read settled in, with both fighters' pad words
`pad1` / `pad2` of a second stub). From those states every step of four captures equals the game, without one draw left to explain
(1.10 "The exact captures"). The words that the tick itself rewrites (the matrix arrays, the generators, the hit shapes) are read
between two ticks too: a frame whose read ran into the next tick is dropped (`idle_read`).

### 1.8 Think in B03 (`sc3_ai_think` 0x22dce0 and its helpers) **[C code, B03; checked on captures, 2026-11-25]**

`sc3_ai_think(b)` has one caller, the AI step `FUN_00231650` (1.6; its only `jal` in the image). The port is
`remake/engine/ai_think.gd` (`AiThink`), its tests `remake/tests/test_ai_think.gd` (from the code) and `test_ai_vm.gd` (the captures).
Its order in a frame:

1. It reads the event table's counts (`+0x28`: u16 keys at +8, u16 pairs a key at +10) before anything else. When the mood below
   switches the table, the scan reads the new table's entries with the old counts [C code].
2. Outside the fight phase (`DAT_00419728` != 2) it clears `+0x15ec / +0x15f0` and returns 0.
3. The opponent's value fixups (`06` 9 item 6): Siegfried (char 7) in motion 0xf0 / 0xf1 with value 0x2a 0x10 -> 0x12; Cassandra
   (0x17) in motion 0x15c with value 0x16 8 -> 6 below motion clock 38, else 0x23; Voldo (5) in motion 0x11c / 0x11f with value 0x2a
   0x12 -> 0.
4. The mood, only in the modes 1 (Standard) and 0x1b (Legend) (`DAT_0041971e`); below.
5. The idle count `+0x1528` + 1; past 0xf0 it ends the action (`FUN_0022dbb0`) and clears the count.
6. The area words `FUN_00251210` (`+0x18 .. +0x24`, the stage's area polygon of 1.6), the opponent's motion `FUN_00231300`, the
   situation bits `FUN_00230ee0`, the copy `FUN_00242110` (the side's fighter word `0x4528e8 + side x 0x14`, its +4 .. +0x10 = the
   brain's +0x18 .. +0x24); then `+0x16c4` = 1 when the opponent's flag 0x39 is set and `+0x16a0` is 0.
7. The key scan: entries of 0x12 bytes from table +0x10 (s16 key, then `pairs` (action, weight) bytes); the first entry whose key
   holds (`sc3_ai_event_query(0x4528e8 + side x 0x14, own, key)`, 1.6) gives the key and the entry.
8. The special keys (table below); 9. the guard block; 10. the action's update; 11. the end check; 12. the choice.

**The mood** [C code; the mean checked on every frame of `ai_standard1.json`]. `+0x1610` counts the frames in the mood. With
span = rate x 5.0 (`DAT_00398f5f`, 60), diff = own life x scale less the opponent's (`+0x3a0c x +0x3a00`), the mean `+0x162c` =
(mean x (span - 1) + diff) x (1 / span) and `+0x1630` = diff - mean. The life ratios are life / 240 for each side; each round won
more than the opponent (`+0x39c8`) moves them by 0.25 (own up, the opponent's down). A doubleword test of the phase and its time
(`ld 0x419728` == 1) would reset the mood, but think runs only in phase 2, so it never holds [C code]. When the count reaches the
limit `+0x1618` the mood resets: `sc3_ai_set_tactic(b, 0)`, mood `+0x1614` 0, count 0, limit 300. Then, with high = `+0x1620`,
low = `+0x161c` (seeded by `FUN_0022d8a8`, `06` 9), soon = the round clock's seconds (`DAT_00419794`) below `+0x1624`, early = above
`+0x1628`:

| own ratio | opponent's ratio | clock | mood | tactics drawn |
|---|---|---|---|---|
| > high | > high | soon | 1 | 0xd, 0xc, 4 |
| > high | < low | early | 2 | 3, 1, 9 |
| > high | < low | soon | 3 | 3, 1, 9 |
| < low | > high | early | 4 | 8, 4, 0xb |
| < low | > high | soon | 5 | 4, 0xb, 0xc |
| < low | < low | early | 6 | 3, 1 |
| < low | < low | soon | 7 | 5, 6, 8, 0xb |

The rows are tested in this order and each may fire, so one frame can set two moods (2 then 3). A mood other than the current
one clears the count, draws its limit 300 + `sc3_ai_rand(300)` and its tactic `sc3_ai_rand(n)` from the row's list, and sets the
tactic (`sc3_ai_set_tactic`, which also points `+0x28` at the tactic's table in section 5). The products and sums round toward zero
and the quotients (1 / span, life / 240) to the nearest, as elsewhere on the emulated EE (`04` 2.2.2): with 1 / span chopped the mean
comes out one or two bits low on most frames [C capture].

**The special keys** [C code] (o = the opponent; "busy 3": a command runs or the action is 0x2a, 0x2e, 0x2f, 0x3e .. 0x40;
"busy 4": a command runs or the action is 0x25, 0x26, 0x2a, 0x2e, 0x2f, 0x41, 0x42; "held": the action is 0x43, 0x3d or 0x30 .. 0x33):

| key | when | starts (with the key) |
|---|---|---|
| 3 | not busy 3, not held; the answer is 2 when o is Yoshimitsu in motion 0x161 / 0x15b or Ivy in 0x177 / 0x192 / 0x18e, else the query's | 2 -> 0x3e, 1 or 3 -> 0x3f, 4 -> 0x40 |
| 4 | not busy 4, not held | 1 or 2 -> 0x41, 3 or 4 -> 0x42 |
| 0x72 | the action is not 0x43, not held | 0x43 |
| 1 | the action is not 0x34, the key holds and o's motion clock is below 14 | 0x34 |
| 2 | otherwise: the action is not 0x3d | 0x3d |
| 0x3c / 0x3d | otherwise: the action is not 0x3d or 0x30 .. 0x33; the key is 0x3c when it holds, else 0x3d, with its entry | with own flag 3: 0x30 when `sc3_ai_rand(3)` is 1, else 0x32 (key 0x3d); without it the choice below |
| 0x83 | otherwise (same action test) | the choice on key 0x3c's entry |

Each start first ends the current action (`FUN_0022dbb0`: `+0x1658 +0x15ec +0x15f0 +0x1654` cleared, state 2). The rows 1, 2 and
0x3c / 0x3d with flag 3 skip the guard block.

**The guard block** [C code]. Only when own flag 0xe rises (`+0x1568`, the flag as last seen, was 0): if the opponent's sensor 0x18
holds, own flag 0xf is clear, `FUN_002433c0(b, -1)` (own value 9 set without flag 0xf and the action's time `+0x1520` above 1) and
own value 0x2c is not 0x14, the counter `+0x1508` grows by level / 2 + `sc3_ai_rand(2)` while below 6 (`FUN_00243020`); else, with
sensor 0x15, flag 0xf clear and the time above 5, `+0x1504` = 3 (`FUN_00243068`). Then the opponent's value 0x2a 0xe with the time
above 5 adds 2 to `+0x150c` while below 0x14 (`FUN_002430c0`). `+0x1568` keeps the flag.

**Update and end.** When the state `+0x1524` is 2 and a command runs think steps it (`sc3_ai_step`) and returns 1. Otherwise, when
the state is not 2, `FUN_0024f1e0` updates the action: none or one past 0x45 sets state 2; 1 .. 0x1d run `FUN_00244c70`, the others
their tactic's update (stage 6.6 of `08`). The actions 0x1e .. 0x36 and 0x39 .. 0x41 end when own sensor 0x2a holds and no command
runs.

**The choice** [C code]. Only when a key matched, the action is 0 or ended (state 2), no command runs, and own value 0x2c is not 7
or 10 (unless the key is 0x3c, 0x3d or 0x83). The weights are the entry's pairs and three fallbacks by the level (`FUN_0022daf8`:
`+0x15fc` + `FUN_0022da48`, clamped to 0 .. 6; `FUN_0022da48` is +1 in tactic 6 and -1 in tactic 7 while the own life bar
`+0x3a18` / 240 is below 0.5):

| level | 0 | 1 | 2 | 3 | 4 | 5 | 6 |
|---|---|---|---|---|---|---|---|
| 0x44 (`FUN_0022f0f0`) | 80 | 30 | 25 | 10 | 0 | 0 | 0 |
| 0x45 (`FUN_0022f1a0`) | 10 | 15 | 5 | 0 | 0 | 0 | 0 |
| 0x25 (`FUN_0022f240`) | 50 | 50 | 60 | 75 | 100 | 100 | 100 |

0x44 and 0x45 weigh 0 for the keys 0x1f .. 0x26. 0x25 weighs its row only when o's channel 1 has a motion, its attack reaches
(`FUN_002509a0` = 1, below) and the side's move memory (`06` 9.4) holds the motion with a count of at least 15 - level; x 3 against
o's value 0x16 0xd / 0xf; 0 against value 0x16 0x10 / 0x11 or value 0x2a 0xe, and for the keys 1 .. 6, 9 .. 0xf, 0x12, 0x17 .. 0x26,
0x2d .. 0x32, 0x39 .. 0x3d, 0x4a, 0x4b, 0x51 .. 0x54, 0x5a .. 0x5d, 0x61 .. 0x64, 0x68 .. 0x6d and 0x72. One `sc3_ai_rand` over the sum
picks the first pair whose running weight passes it; past the pairs a second draw over the fallbacks picks 0x44, 0x45 or 0x25 (the
last sets `+0x1a30` = 1). The action starts with the key (`FUN_00243a90`, 1.6), its update runs and `+0x1528` is cleared.

**The start table's handlers** [C code], adding to 1.6: for 1 .. 0x1d `FUN_00243320` sets `+0x14ec` = `FUN_0024f4a0(action)`
(1 << (action - 1) for 1 .. 0x1c, else 1: action 0x1d's bit becomes 1), `+0x152c` = -1, `+0x14f0` = the action; `FUN_00244b70`
returns 0 into `+0x1654`; `FUN_00243630` clears `+0x1574 .. +0x157c`. Action 0x10's count `+0x165c` = max(base - `sc3_ai_rand(n)`, 0)
with (base, n) = (6, 5), (5, 4), (4, 4), (3, 4), (2, 4) at the levels 0 .. 4 and 0 from 5.

**The attack range `FUN_002509a0(f, out)`** [C code] (o = f's opponent): 0 against o's value 0x16 9 with value 3 8, or own value 0x16
0x23; it stores o's bearing `+0x3b34` and motion for the side (B03 `DAT_00453650 / DAT_00453658`); -1 without o's attack record
`+0x3b5c`, without a motion, or past the record's last frame `+0x38`; -2 for a record whose bearing windows (`+0x50 / +0x51` near,
`+0x52 / +0x53` far, s8 in 1/128 turn) are 0x8181 or both 0, or whose reach `+0x54` is 0 or -1 (a missing window is copied from the
other into the record); d = int((`+0x3b30` - reach(own resource id)) x 1000), 0 when above the reach; then 1 when o's bearing lies
in the window, else -3. Below d 2000 the window spans both windows' outer bounds (at least -1 .. 1), widened by 1/120 when it spans
less than 4 and own value 0xa is not 4 .. 7; from 2000 the far window, widened by (1 - (d - 2000) / 1000) / 72 below 3000, else by
1/120 when it spans less than 4, neither when own value 0xa is 4 .. 7 or o's attack id is 0x10 .. 0x1f / 0x30 .. 0x3f. reach(id)
(`FUN_00250928`, the image's table B03 0x4534f8, ids 1 .. 0x54) is 0.5 but for 0xc, 0xf, 0x12, 0x24: 0.65; 0x26: 0.7; 0x27: 0.8;
0x43, 0x45, 0x4a, 0x4c: 0.6; 0x44, 0x51: 0.55 (the float words 0x3f266666, 0x3f333333, 0x3f4ccccc, 0x3f199999, 0x3f0ccccc).

**The situation words** [C code]. `FUN_00231300`: `+0x171c` = o's motion; `+0x16a0` = 1 when it differs from `+0x1720` or o's clock
went back below `+0x1724`; both kept for the next frame. `FUN_00230ee0` ORs o's sensors into `+0x1638` (0x15: 0x600, 0x17: 0x1200,
0x16: 0xa00, 0x18: 0x2200, 0x1a: 0x200200, 0x1f: 0x10200, 1: 1, 3: 2, 2: 0x11, 4: 4, 6: 8, 5: 0x14, 0xc: 0x20000, 7: 0x80, 0x12:
0x40000, 0xd: 0x80000; 0x400000 when o's life is below its top `+0x3a14` or o's flag 0x33 is set) and own sensors into `+0x163c`
(2: 0x11, 5: 0x14, 0x12: 0x40000, 7: 0x80, 0x2a: 0x100000). `FUN_0022d868` clears these and the request words every frame (`+0x15f0
+0x15f4 +0x1638 +0x163c +0x1650 +0x1654 +0x16a0 +0x1680 +0x1684 +0x1718 +0x1a30 +0x1a34 +0x1a38`, s16 `+0x1a3c`).

**Against the game** [C capture, 2026-11-25]. On each frame whose phase was 2 before and after the tick, for each ready AI side,
`test_ai_vm.gd` runs the frame's clear and think on frame k + 1's fighters with frame k's brain, its area copy and generators,
with the situation keys of 1.9, the area words of the port's polygon of the captured stage (1.6) and the tactics idle (6.6). It
compares the area words `+0x18 .. +0x24`, the event table, the tactic, the mood words `+0x1610 .. +0x1630`, the situation bits,
`+0x16a0`, `+0x16c4`, `+0x171c .. +0x1724`, the idle count (when the game's is not 0) and the side's area copy (the key and the action
think leaves: 1.9):

| Result | `ai_attract3.json` | `ai_standard1.json` |
|---|---|---|
| Think frames | 5942 | 4453 |
| Equal | 5940 | 4445 |
| `+0x16c4` set by a tactic's update | 2 | 0 |
| A new mood whose limit and tactic other code's draws precede | 0 | 3 |
| The brain read before think ran, or the frame after | 0 | 2 |
| After a frame read in the middle of think | 0 | 3 |
| Off | 0 | 0 |
| Skipped: the fight's first tick (moods seeded first) | 6 | 2 |

Findings:

* **The fight's first tick** seeds the moods (`FUN_0022d8a8`) before think, so think's first count is 1 [C capture].
* **The area words** equal the game's on every think frame (attract stages 25, 14 and 50, the Standard bout's stage 23; values near
  edges of flag 0 and of flag 1, none outside the polygon) [C capture, 2026-11-25]. **The emulated FPU's `sqrt.s` and `div.s` round
  to the nearest** while its products and sums round toward zero: the distances `+0x20 / +0x24` came out 1 .. 2 bits high with the
  root and the inverse length chopped; only the nearest root and quotient give the game's on all frames (PCSX2 runs division and
  square root under their own rounding mode, nearest by default) [C capture]. The port's `FUN_001030f8` (`AiThink.flat_length`)
  takes its root to the nearest too. A quotient by zero is the EE's largest float, not an infinity (`EeMem.div`): the mood's mean divides
  by a span from a byte of the rules and two tactics by a motion channel's rate, and with a 0 there the port's infinity could become a NaN in the
  products after it (corrected 2026-12-24) [C code].
* **Tactic updates set `+0x16c4` too** (`FUN_00247cd0`, `FUN_00247eb8` (action 0x23), `FUN_00249c68`, `FUN_0024ae48`, `FUN_0024bfa8`,
  `FUN_0024cca0`, `FUN_0024e4c8`) [C code]: both attract frames are action 0x23 with o's flag 0x39 clear.
* **Other code draws the AI's generators first on some ticks.** The generators move by ~600 .. 3000 draws a tick [C capture]. Two of
  the five new moods in the Standard bout drew the tick's first taus88 and MT values [C capture]; the other three drew later ones [L:
  at frame 3243 the first taus88 value of the tick that gives the limit is the 230th; their limits and tactics are a mood's draws and
  their tables their tactics']. The draws before them are the idle wait's of the frame before (1.7 "The generators at the AI's step").
* **The Standard capture reads some frames mid-tick** (1.7 "Frames read inside the tick"): frame 2054 holds P2's idle and mood counts unchanged (2055 shows both +2),
  and the frames 884, 945 and 1126 hold an action whose time has not advanced (its update had not run). The frames after them
  start a new action with the idle count at 1. This matches 1.7's torn frame 1142 and the capture's VSync read in the tick's own
  vblank.

### 1.9 The situation keys in B03 (`sc3_ai_event_query` 0x242428) and the fight tick's words **[C code, B03; checked on captures, 2026-11-25]**

`sc3_ai_event_query(h, f, key)` takes the side's word block h = `0x4528e8 + side x 0x14` (+0 the fighter, +4 .. +0x10 the brain's
area words `+0x18 .. +0x24` that think's step 6 copies, `FUN_00242110`), the fighter f and the key (& 0xffff). Out of 1 .. 0x83 it
returns 0; else the jump table 0x4d09d0 calls the recogniser of 1.6's table. The keys 3 and 4 answer 0 .. 4, the others 0 or 1.
The port is `remake/engine/ai_events.gd` (`AiEvents`, all the keys); its tests are `test_ai_think.gd` (from the code) and
`test_ai_vm.gd` (the captures).

Notation: o = f's opponent (`+0x22cc`); flag n = byte `+0x2370 + n`; value n = u16 `+0x2574 + 2n`; last value n = byte `+0x25ce + n`
(the previous frame's low byte); dist = `+0x3b30`; stun = float `+0x3a48`; the attack record = `+0x3b5c` (its first active frame
s16 `+0x36`); clock = channel 1's `+0x430`; d = the attack's first frame - o's clock (only while the clock is below it).

**Helpers** [C code]:

* **band(f)** `FUN_00251120(d, f)`: d (f's dist when 0), plus 0.75 against an o in a motion of `FUN_00251008` or with value 0x2a
  0x10; then 0 up to 1.5, 1 up to 2.5, 2 up to 3.5, else 3. `FUN_00251008`'s motions by o's character id: 7: 0x111; 0xb: 0x183,
  0x1a5; 0xc: 0x156, 0xf0, 0xed, 0xee; 0x11: 0x10f; 0x15: 0x171, 0x110, 0x139, 0xf2, 0xfa; 0x17: 0x180, 0x181, 0x175, 0x162, 0x14d,
  0x14c; 0x23: 0x10f.
* **left(x, ch)** `FUN_00250df0`: int(ch's frames `+0x10`) - x's script register 5 - int(ch's start `+8`), -1 when ch has no motion
  (`FUN_001b5480`). The register is x's even when ch is the other fighter's (`FUN_0023fcf8` below).
* **istun(x)** = cvt.w.s(x's stun + 0.5). **timer(x)** `FUN_0023f538`: x's flag 0x23 frames (0x452910 + side x 8), 0 while the flag is
  clear; **timer4(x)** `FUN_0023f500`: its flag 4 frames (0x452920 + side x 8). **bound** = (6 - level) x 2 + 1 frames (`FUN_0022daf8`).
* **reaches** = `FUN_002509a0(f)` == 1 (1.8); it also writes its copies of o's bearing and motion, so the keys 3, 4, 0xf .. 0x11 and
  0x72 have that side effect.
* **STAND** = value 0xa in {2 .. 7}; **standing(x)** = x's value 0 5 with value 0xa 1, 8 or in STAND.

**The keys** [C code]:

| key | holds when |
|---|---|
| 1 | o's flag 0x1c and own flag 0x14 |
| 2 | own flag 0x4e |
| 3 | 4 when o's resource `+0x2322` is 1 with value 3 8 and value 0x16 9; else o's attack reaches, o's flag 0x23 clear and o's sensor 0x1f: 1 with o's sensors 0x15 and 0x10, 3 with 0x15 alone, 2 with 0x10 alone, else 4 |
| 4 | as 3 on o's sensor 0x20 (no resource case) |
| 5 .. 8 | own flag 0xe; o's channel-1 s16 `+0x52` set, or o's value 0x16 (now or last frame) 6 or 0x21, or d at most 16; then 1 without an attack record, else 5: d <= 20, 6: 20 < d <= 35, 7: d > 40 and the attack's height (`FUN_002304d0`: id & 0xfff up to 8 -> 1, 0x10 .. 0x18 -> 2) not 1, 8: d > 40 and not 2 |
| 9 .. 0xb / 0xc .. 0xe | o's / own value 0x10 in {2, 5}, {0x32, 0x35}, {0x1d, 0x22} |
| 0xf .. 0x11 | 1 against o's value 0x16 0x2c within dist 2.5; else o's value 0x16 not 0x23, own flag 0xf clear, an attack ahead that reaches: 0xf d <= 16, 0x10 16 < d <= 30, 0x11 d > 30 |
| 0x12 | own sensor 0x2a |
| 0x13, 0x14 / 0x15, 0x16 | own / o's flag 3 clear; the words h+4 and h+8 not both below 0.001 (the word 0x3a83126e); dist up to 3.2 (0x404ccccc); with M = h+8 and N = h+4 for 0x13, 0x14 (`FUN_00240ed0`) but M = h+4 and N = h+8 for 0x15, 0x16 (`FUN_00240d20`): \|N\| < \|M\|; M positive (0x13, 0x15) or negative (0x14, 0x16); with \|N\| below 0.001 \|h+0xc\| (0x13, 0x14) or \|h+0x10\| (0x15, 0x16) below 2.3, else \|M\| - \|N\| past 0.3 [C code; C capture, 1.13] |
| 0x17 .. 0x1a | `FUN_0023fe80` (0x17, 0x19) / `FUN_0023ff98` (0x18, 0x1a) in band 0 (0x17, 0x18) or 1 (0x19, 0x1a), below |
| 0x1b .. 0x1e | o's flag 3 without its flag 0xe (`FUN_0023fe50`), band 0 .. 3 |
| 0x1f .. 0x22 | `FUN_0023fba0` (0x1f, 0x21) / `FUN_0023fcf8` (0x20, 0x22) in band 0 / 1, below |
| 0x23 .. 0x26 | own flag 3 without own flag 0xe, band 0 .. 3 |
| 0x27 .. 0x29 / 0x2a .. 0x2c | own / o's value 1 0xf, 0x10, 0x11 |
| 0x2d / 0x2e | timer(o) at least the bound; own flag 2 / 4; then o's value 0x16 0x23, own flag 0xe clear, or left(f, own channel) + 1 < 1 |
| 0x2f | timer(o) at least 1 or o's value 0x16 0x23; own value 0 5 with value 0xa in STAND |
| 0x30 / 0x31 / 0x32 | timer(o) at least the bound; own value 0 5 with value 0xa 8 / value 0 5 with 0xa 1 / value 0 1 or 3 with value 1 1, flags 0xe and 4 clear |
| 0x33 / 0x34 | timer(f) at least the bound; o's flag 2 / 4; then o's flag 0xe clear or left(o, its channel) + 1 < 1 |
| 0x35 | own channel 1 live, timer(f) at least 15, o's value 0 5 with value 0xa in STAND |
| 0x36 .. 0x38 | timer(f) at least the bound; o as 0x30 .. 0x32 |
| 0x39 | o's value 0xd 1 .. 3, its height `+0x4454` above 1 and its vertical inertia `+0x4474` above 0 |
| 0x3a / 0x3b | own value 0xd 2 and \|h+4\| not 0 / below 0.001 (both hold for a tiny word) |
| 0x3c / 0x3d | own flag 0x4c or 0x4d (0x4d only from level 3), own value 0x2c not 10; 0x3c in band 0 / 1, 0x3d in 2 / 3 |
| 0x3e .. 0x41 | own value 0x29 0; own flag 5 or own value 0xa 1, 8 or in STAND; o's flag 5 clear or its value 0xa 0; 0x3e + band |
| 0x42 .. 0x45 | own value 0x29 0; own flag 5 or standing(f); o's flag 5 or standing(o); 0x42 + band |
| 0x46 .. 0x49 | own value 0x29 0; own flag 5 or standing(f); o's value 2 1; 0x46 + band |
| 0x4a .. 0x69 | the frame advantage n (below) in the key's window, in the key's band |
| 0x6a .. 0x6d | o's value 0x2a not 0x11, timer4(o) at least 25; o's band (on o's dist) = key - 0x6a |
| 0x6e .. 0x71 | value 9 0 and no stun on either side; band = key - 0x6e |
| 0x72 | o's attack reaches, o's flag 0x23 clear, an attack record, o's value 0x16 8 |
| 0x73 .. 0x76, 0x7b | o's hit class `+0x3a68` 6, 3, 8, 8, 1 with o's flag 0x11 and own flag 0xe clear |
| 0x77 .. 0x7a, 0x7c | own hit class 6, 3, 8, 8, 1 with own flag 0x11 and o's flag 0xe clear |
| 0x7d / 0x7e | own / o's flag 0xf |
| 0x7f / 0x80 | o's / own flag 0xe with value 9 0x16 |
| 0x81 / 0x82 | own / o's value 0 2 or 4 |
| 0x83 | own flag 0x4c or 0x4d with own value 0x2c 10 |

The pair tests [C code; the listing settles the branch-likely slots the decompile loses]:

* `FUN_0023fe80`: o's flag 3; then 1 when o's flag 0xe or left(o) + 1 > 0, with own value 1 1 and own flag 0xe clear; else both
  channels live, left(o) 0, left(f) + 1 at most 0x10 and own value 1 2.
* `FUN_0023ff98`: o's flag 3 with its flag 0xe clear and left(o) + 1 <= 0; then both channels live, left(o) == 0 and left(f) + 1 above
  0xf. left(o) cannot be both, so **the keys 0x18 and 0x1a never hold** [C code].
* `FUN_0023fba0` / `FUN_0023fcf8`: own flag 3; 1 at once when own flag 0xe is clear (fba0) / set (fcf8), own channel has no frame left
  (fcf8 counts it on o's register) and o's flag 0xe is set (fba0) / clear (fcf8); else, with value 2 3 on either side and flag 0xe
  on either side, n = istun(o) - (left(f) + 1) when own flag 0xe is clear, else left(o) + 1 - istun(f): fba0 holds for n < 0, fcf8 for
  n > 0.

**The frame advantage `FUN_00241648(f, lo, hi)`** (keys 0x4a .. 0x69 through `FUN_00241a28`) [C code]. In an exchange (value 2 3,
flag 0x22 or flag 0x39 on either side, and flag 0xe on either side): with own flag 0xe clear mine =
left(f) + 1, theirs = istun(o), n = theirs - mine; else mine = left(o) + 1, theirs = istun(f), n = mine - theirs. It holds only
while the counted channel is live and the smaller of the two is below 6. Then n += `sc3_ai_rand(2s + 1)` - s with s = 5, 5, 2, 1,
0, 0, 0 by the level (s 0 still draws `sc3_ai_rand(1)`); with own flag 2 and \|n\| <= 12, n -= 5 x `sc3_ai_rand(2)`; then n -= 3
against o's value 0x2a 0x1a with a pending attack (`+0x474`'s motion record has an attack word `+0x3c` other than -1), else when
n is 0 and own value 9 is 0. Outside an exchange n = -3 with own flag 0xa (but for resource 5) or that pending attack, else it
fails. Last, flags 3 and 0x20 clear on both sides and own value 0x10 0. The windows: 0 [0x18, 1000], 1 [0xd, 0x17], 2 [8, 0xc],
3 [2, 7], 4 [0, 0], 5 [-6, -1], 6 [-11, -7], 7 [-22, -12], 8 [-1000, -23]; the keys 0x4a .. 0x52 take the windows 0 .. 8 in band 0,
0x53 .. 0x5b in band 1, 0x5c .. 0x62 and 0x63 .. 0x69 the windows 0, 1, 2, 4, 6, 7, 8 in the bands 2 and 3. Each query of these
keys draws, whatever its band, so the event table's order of keys moves the AI's generators [C code].

Two more facts [C code]: the keys 0x75 / 0x76 and 0x79 / 0x7a test the same class 8; `FUN_00240488`, among the recognisers but
behind no key, is a predicate of the tactic `FUN_0024a118` (timer(o) at least 15, own flag 3, own flag 0xe clear or no frame left).

**The fight tick's words** [C code; C capture]. `sc3_phase2_fight` runs `FUN_00242940(0x452910)` on the phase's first tick (its
time `DAT_0041972c` 0: the flag timers, their motion words and the move memory `FUN_00242b70` cleared) and `FUN_00242978(0x452910)`
on every tick, the first included, while the pause controller's word `FUN_001997d0(0x419754)` is 0 (always in the arcade; the first tick's `FUN_001995d0(0x419754, 3)`, not in mode 7, resets the controller and delays nothing) [C code, 2026-11-27; corrected: earlier "on each later tick once its start delay has run out"]:

* `FUN_00242840`: per fighter, at 0x452910 + side x 8: 0 without an attack record; a new channel-1 motion moves the s16 at +6 to +4,
  stores itself at +6 and clears the f32 at +0; while flag 0x23 is 1 the f32 grows by the tick's step (`DAT_00398f70`).
* `FUN_002428e8`: per side, at 0x452920 + side x 8, the f32 grows by the step while the fighter's flag 4 is 1, else 0.
* `FUN_00242bd8`: the move memory 0x452930 (`06` 9.4; 32 entries of 12 bytes a side: u32 stamp, s16 motion, u16 count, u32 value
  0x16; then the words +0x300 / +0x308 / +0x310 + side x 4: the opponent's flags 0x22 / 0x39 / 0x23 as last seen). For each side,
  when its opponent has an attack record and a live channel 1, a flag rising from 0 adds 5 (0x22), 2 (0x39) or 1 (0x23; of
  several rising together the later in this order counts) to the entry of the opponent's motion (stamp = the VSync counter, value
  0x16 renewed), or replaces the entry with
  the lowest stamp (count 1). The last-seen words are stored every tick.

It runs **before the fighters' tasks** [C capture]: on frame k's fighters it gives frame k + 1's words on every captured tick,
on frame k + 1's not always. Think therefore reads the timers of its own tick.

**Against the game** [C capture, 2026-11-25]. `test_ai_vm.gd` (1.8) now runs the keys; on the think frames whose words before the key
scan are the game's it compares the key `+0x1a24` and the action `+0x151c` think leaves; and on each fight tick it runs
`FUN_00242978` (on the first after `FUN_00242940`; the check ran the reset alone there until 2026-12-23) on frame k's words and fighters with the tick's VSync:

| Result | `ai_attract3.json` | `ai_standard1.json` |
|---|---|---|
| Think frames with the key and action compared | 5940 | 4445 |
| Equal | 5850 | 4337 |
| After an action update the port skips (6.6: it may end the action, think then chooses anew) | 90 | 108 |
| Off | 0 | 0 |
| Fight ticks | 2974 | 4455 |
| `FUN_00242940` on the phase's first tick, equal | 3 | 2 |
| `FUN_00242978` equal on frame k's or k + 1's fighters | 2750 | 4328 |
| Equal only on frame k's fighters | 221 | 125 |
| Equal only on frame k + 1's fighters | 0 | 0 |
| Off | 0 | 0 |

Of the Standard ticks 21 stamp the move memory with the VSync counter as captured, not one less: no pad call tells the tick's
VSync there, and that capture reads the counter mostly in the tick's own vblank (1.7). The captures start actions on 47 of the
keys (1, 2, 3, 5, 6, 0xa, 0xf .. 0x12, 0x16, 0x17, 0x19, 0x1b .. 0x1d, 0x23 .. 0x25, 0x38, 0x3c, 0x3e .. 0x41, 0x44, 0x4a, 0x4b, 0x4d,
0x4f, 0x51, 0x53 .. 0x56, 0x58 .. 0x5a, 0x5d, 0x60, 0x61, 0x6a, 0x6c, 0x6e .. 0x71); every frame's scan evaluates the keys before its
match, so the others answer 0 there as the game's do.

### 1.10 The command tactics (actions 1 .. 0x1d) and the command picker in B03 **[C code, B03; checked on captures, 2026-11-25]**

Think's step 10 (1.8) calls `FUN_0024f1e0(b)`, which runs the update of the current action `+0x151c` (an action out of 1 .. 0x45
ends, `FUN_00243380`, and returns 0). Port: `remake/engine/ai_tactics.gd` (`AiTactics`) and `ai_pick.gd` (`AiPick`), tests
`remake/tests/test_ai_tactics.gd` (from the code) and `test_ai_vm.gd` (the captures).

| action | update | action | update | action | update |
|---|---|---|---|---|---|
| 0x01 .. 0x1d | 0x244c70 | 0x2a | 0x249ed0 | 0x39 | 0x247428 |
| 0x1e | 0x249da0 | 0x2b | 0x24a040 | 0x3b | 0x249c68 |
| 0x1f | 0x244f00 | 0x2c | 0x249f70 | 0x3c | 0x24a460 |
| 0x20 | 0x245668 | 0x2d | 0x24a118 | 0x3d | 0x24a628 |
| 0x21 | 0x245950 | 0x2e, 0x2f | 0x24a340 | 0x3e | 0x24b068 |
| 0x22, 0x24, 0x3a | 0x2483f0 | 0x30 .. 0x33 | 0x245038 | 0x3f | 0x24ae48 |
| 0x23 | 0x247eb8 | 0x34 | 0x245410 | 0x40 | 0x24ba60 |
| 0x25 | 0x245b28 | 0x35 | 0x247678 | 0x41 | 0x24e4c8 |
| 0x26 | 0x2461d0 | 0x36 | 0x2477f8 | 0x42 | 0x24cca0 |
| 0x27 | 0x246a48 | 0x37 | 0x247950 | 0x43 | 0x24bfa8 |
| 0x28 | 0x246f30 | 0x38 | 0x247bd0 | 0x44 | 0x24a860 |
| 0x29 | 0x2472b0 | | | 0x45 | 0x24a938 |

**The command tactic `FUN_00244c70(b, action)`** (f the own fighter, o the opponent, c = int(f's channel-1 clock `+0x430`)):

1. The delay `+0x157c`: for the actions 13 .. 15 (their bit `+0x14ec` is 0x1000, 0x2000 or 0x4000), by o's value 0x10 (`+0x2594`):
   2, 5, 0x1d or 0x22 -> 15 - c, 0x32 or 0x35 -> 27 - c.
2. The delay is 0 while f's value 3 (`+0x257a`) is 6, 8 .. 0xb, 0x10 .. 0x14, 0x18, 0x20, 0x22, 0x24, 0x25, 0x28, 0x31, 0x33, 0x34,
   0x38 .. 0x3a, 0x3c, 0x3d, 0x40, 0x41, 0x48, 0x49, 0x4c, 0x4d, 0x58, 0x62 .. 0x66 or 0x70 .. 0x78.
3. The timing gate `FUN_00243640` (state `+0x1574`); closed, the update returns 0. State 0: `+0x1574` = `FUN_00243428(b, &+0x1578)`
   (so an unknown timing is asked again next frame). State 1: with a delay >= 1 and bit 0 of f's u32 `+0x3a9c` clear one frame is
   taken off `+0x157c`; with no delay left or the bit set the state becomes 2 (open).
4. While `FUN_00244c18` allows (f's value 0x2c is not 7 or 10, and not: o has an attack record `+0x3b5c` with f's stun `+0x3a48`
   above 8) and no command was picked (`+0x156c` 0): `+0x156c` = `FUN_00244b80(b, action)` (below).
5. Action 0x10's count `+0x165c` (drawn at its start, 1.8) runs down first.
6. f's value 9 set with its flag 0xf clear: the end. No command picked: 0.
7. The action's time `+0x1520` grows by the frame's time (`DAT_00398f70`, 1.0). While the VM runs the command (`+0x10b0`): one
   `sc3_ai_step`, `+0x1578` = 0, return 1.
8. Else `+0x1578` counts the frames since the command stopped; from 8 on the action may end: "done" is 1 without a channel-1
   motion, else `FUN_0023f410(f)` (the attack under way meets the other's stun on its last frame: f's own with flag 0xe clear, else
   o's; n = its frames left, s = int(the other's stun + 0.5): s == 1 when s < n + 1, else n + 1 == 1) or 1 when f's channel has at
   most 1 frame left; sensor 0x2a also gives 1, and an action time above 240 gives 2. It ends when (`+0x1658` set and done) or
   done == 2. The end: the VM stopped (`+0x10b0`), `+0x15ec / +0x15f0 / +0x1654 / +0x1658` 0, state `+0x1524` 2.

**The timing `FUN_00243428(b, out)`.** Without a channel-1 motion on either side: out = `+0x157c` = 0, returns 1. Else the attack
under way is f's (value 9 0, flag 0xf clear, a live channel): e = its frames left + 1, s = int(o's stun + 0.5), gap = e - s; else
o's (the same tests on o): e = its frames left + 1, s = int(f's stun + 0.5), gap = s - e. When the smaller of s and e is below 6:
out = `+0x157c` = gap, returns 1; otherwise nothing is written and it returns 0 (the code's two "0 frames" results are
overwritten by that test).

**Picking `FUN_00244b80(b, arg)`.** With the command file in (`+0x840`) and a command >= 0 from `FUN_00243740(b, arg)`: the brain is
bound (`FUN_00233d88`), the VM starts the command (`+0x10ac` = it, the pc `+0x1440` = the entry's record start, `+0x10b0` = 1),
`+0x1654` = `+0x1658` = 1. Else `+0x1658` = `+0x1654` = 0 and the action ends (state 2). Returns 1 or 0.

**The picker `FUN_00243740(b, arg)`** (arg the action; some tactics pass 0x45) -> a command, -1 for none:

* the frame's cache: `+0x1a34` 1, `+0x1a3c` == arg and `+0x1a38` != 0 gives it again (think's clear resets it each frame);
* the candidates are a u16 list `+0x48` (count `+0x80c`, a copy `+0x428` before a filter that may empty it). A command entry is the
  0x30 bytes from `+0x40` (= section 1 + 4) + c x 0x30; its fields (`formats/root-a1-data-tables.md` 3.2): `+0x28` range in mm (the
  record's B), `+0x2a` state mask, `+0x2c` stance, `+0x2e` rank (the entry's "A"), `+0x2f` frames needed ("C"), `+0x2` the record's
  start / 4. Section 4 (`+0x3c`) has rows {u16 weight, pad, u32 tactic mask}, 0x1f0 rows a block;
* `FUN_00233f80`: every command with a weight in block `+0x884` (the second level's copy, 0 .. 12);
* `FUN_0022d0a8` + `FUN_00234350` / `FUN_00233ff8`: f's state mask and stance. A stance is f's value 3 in the list of
  `FUN_00233f38` (6, 8, 9, 0x10 .. 0x14, 0x18, 0x23, 0x25, 0x28, 0x31, 0x40, 0x41, 0x48, 0x49, 0x4c, 0x4d, 0x58, 0x62 .. 0x66,
  0x70 .. 0x78) and then the mask is 0; without one the mask comes from the sensors (1.7), first match: 6 and 0x24 -> 0xc, 6 -> 1,
  0x24 -> 0xc, 9 -> 2, 0x25 -> 0x101 with 0x24 else 0x41, 0x26 -> 0x201 with 0x24 else 0x81, 7 -> 1, none 0 (a branch for a stance
  0x30, mask 4, is dead: `FUN_00233f38` never returns 0x30). Kept: with mask 0 the commands whose state mask is 0, else those
  sharing a bit (every command while f holds a stance); then those whose stance field equals the stance;
* for arg 0x45 the closing draw (below) at once;
* `FUN_0022d228`: o's state for the range: 1 sensor 6, 2 sensor 9, 0x20 sensor 7 (the last that holds), 0x10 with o's flag 0x20
  or 4;
* `FUN_00243140`: the commands whose tactic mask in block `+0x1604` (the second level) has the action's bit `+0x14ec`
  (`FUN_0024f4a0`: 1 << (action - 1) for 1 .. 0x1c, else 1, so action 0x1d shares action 1's bit);
* the distance d = f's `+0x3b30`, jittered below level 3: with a draw f0 above (5 - level) x 0.05, two draws a, b:
  d + (b x (5 - level) x 0.5 x a + a);
* `FUN_00234590(d)`: d first grows: by o's value 0xa while its value 0x10 is 0 (6, 7: + 0.8 below 2.0 else + 3.5; 8: + 1.0 below 2.0
  else + 2.0), + 1.5 when f's move memory 0x452930 holds a motion with value 0x16 0x2a counted at least 6, + 0.75 when o's value
  0x2a is 0x10 or `FUN_00251008(o)` (the far motions of Siegfried and others) holds (+ 0.3 more for both). The first pass keeps,
  with r = range / 1000: against o's state 0x10 / 0x20 r above d; from d 4.0 on \|r - d\| <= 1.0; below 4.0, within 0.5: r above
  1.5 or above d, else on a draw below 0.01; farther: r above d with d and r up to 3.0. While the list is empty and f holds a
  stance, up to 4 more passes keep \|r - d\| <= 1 + 2 x pass of the copy. A kept list with the memory's count spends it (-2);
* the frame limit: `FUN_00230538` - 1 (the opponent's channel frames left while it has an attack record, else 200), replaced by
  o's frames left - int(f's stun) while its channel is live; the action's frame limit `+0x152c` (s16, from the tactic's start)
  when it is 0 .. 99 replaces it, and from 9 on `FUN_00234080` keeps the commands with 0 < frames <= limit; with `+0x152c` below 0
  there is no filter;
* action 0x10 from level 3 on: `FUN_00234190` keeps the best ranked 8 (level 3) or 6 commands (at most 16, best first, rank 0 and
  command 0 dropped);
* the closing path: with an empty list and sensor 0x24 (but for resource 5, Voldo), or with sensor 0x2a (but for 0x27, Night
  Terror), or with f's flag 3, the list is dropped: without sensor 0x2a the result is 0; with it the candidates start again from
  `FUN_00233f80` and the state / stance filter, and the closing draw picks;
* else the weighted draw `FUN_00234b80`: `sc3_ai_rand(sum of the weights in block +0x884)` walks the list; -1 without
  candidates, command 0 counts as none (-1). A command above 0 is cached.

The start of these actions is in 1.8 (`+0x14ec` the action's bit, `+0x14f0` the action, `+0x152c` the frame limit, `+0x156c / +0x1574 /
+0x1578 / +0x157c` cleared).

**Against the game** [C capture, 2026-11-26]. `test_ai_vm.gd` runs both thinking sides' whole AI steps with the ported tactics on
one memory (the sides share the generators) and compares the whole brain and the pad words wherever the actions that ran are
ported (1.10 .. 1.12: every action the captures run). A frame enters the check when think's words before its key scan are the
game's. The levels `+0x884 / +0x15fc / +0x1604` are the game's (the attract's schedule writes them outside think), and the second
pad word's buttons come from the pad words of frame k (the fighter task's `sc3_fighter_read_pad` rewrites `+0x22e8 / +0x22ec`
before the AI step). Until 2026-11-26 the frames whose think check differed only after a tactic's update were left out; taking
them in found the area keys 0x15 / 0x16 wrong in the port (1.9).

| Result | `ai_attract3.json` | `ai_standard1.json` | `ai_training1.json` (1.14) |
|---|---|---|---|
| Frames compared (both sides) | 5938 | 4445 | 1037 |
| Equal | 5866 | 4372 | 1012 |
| Equal with other code's draws of the generators before think | 72 | 66 | 21 |
| Read between think's words and the update (or the frame after) | 0 | 2 | 0 |
| Read torn (see below) | 0 | 5 | 4 |
| Off | 0 | 0 | 0 |
| Frames with an action not ported (left out) | 0 | 0 | 0 |

Frames of the compared steps spent in a tactic (action: frames): attract 0x20: 215, 0x23: 153, 0x24: 1728, 0x25: 124, 0x2c: 72,
0x2d: 26, 0x32: 287, 0x33: 73, 0x34: 55, 0x35: 97, 0x39: 188, 0x3d: 24, 0x44: 40; Standard 0x20: 96, 0x24: 81, 0x35: 308,
0x36: 23, 0x39: 48, 0x3c: 9, 0x44: 2065, 0x45: 182; training 0x20: 147, 0x24: 267, 0x44: 137 [C capture]. The attack tactics
0x3e .. 0x43 never run there; `ai_attract4` runs 0x41, the scripted bouts of 2026-12-23 the others (1.14).

The "other draws" frames equal the game once one generator is moved on by up to 48 draws, but 27 (attract 5, Standard 18,
training 4; the test's `DRAWN_KNOWN` lists each frame's offsets): they need more draws of one generator, or draws of several,
up to about 2900 (e.g. attract 611 TT800 + 55, 1039 Park-Miller + 1361 and TT800 + 17; Standard 4818 MT + 54, 4901 MT + 2275,
Park-Miller + 1458 and TT800 + 644; training 323 TT800 + 1902). Heavy ticks draw 800 .. 2900 words of every generator around the
AI (effects) [C capture]. A new wait `+0x14f4` often fixes one of the offsets: cos(draw) x span + base gives the game's bits at
a single draw of one generator. Where a frame needs several generators, the offsets found (a search of pairs, or random offsets
around the wait's) are one set that gives the game's brain and pad words, not the only one. The draws are those that sc3_frame's idle
wait still made after the capture had read the states [C capture, "The exact captures" below]. A frame read
between think's words and the update keeps frame k's action time `+0x1520` and still count `+0x1578`, and the next frame then
holds two updates (counted apart). Torn reads [C capture]: Standard 945 and 1126 caught the brain inside the picker (the
candidate list half filtered), 1142 / 1143 the VM's words half written, and 5758 starts from frame 5757's taus88 state read torn
(its third word one step past the other two); training 110 holds the pad frame 111's step wrote, 367, 369 and 370 were read
inside the tick (1.7).

**The exact captures** [C capture, 2026-12-23]: four captures with the generators' states at each AI step (`--exact`, 1.7). Every step
equals the game bit for bit, with no other draw, no torn frame and no late read:

| Checked | `ai_exact4.json` (attract) | `ai_exact2.json` (Standard) | `ai_exact3.json` (training) |
|---|---|---|---|
| Think with the tactics: equal | 4901 of 4901 | 1494 of 1494 | 836 of 836 |
| Command steps: equal (alone, or in the whole step) | 1152 of 1152 | 280 of 280 | 223 of 223 |
| Dummies (STAND, RANDOM GUARD): equal, the guard's draw too | - | - | 1310 of 1310 |
| Fight tick `FUN_00242978`: equal | 2459 of 2459 | 1521 of 1521 | 2519 of 2519 |
| Ring probes: equal | 12 of 12 | 2 of 2 | 1 of 1 |

The fourth, `ai_exact6.json` (training again, with every tick's pads), on its own: 99 of 99 command steps, 680 of 680 thinks with the
tactics, 1,014 of 1,014 dummy frames and 1,879 of 1,879 fight ticks.

Whole bouts too: with both sides driven by the port's computer players, each step from its captured states, a free run equals the
game to its end, every pad, action, position and hit (`08` 5.1, phase 6).

### 1.11 The guard tactics (0x22, 0x24, 0x3a), 0x44, 0x45, the ring probes and the VU trigonometry **[C code, B03; checked on captures, 2026-11-26]**

Port: `remake/engine/ai_tactics_guard.gd` (`AiTacticsGuard`), `ai_tactics.gd` (`AiTactics`, the helpers) and `vu_trig.gd`
(`VuTrig`). Tests: `remake/tests/test_ai_tactics.gd` (from the code) and `test_ai_vm.gd` (the captures; the numbers in 1.10).
Below, f is the own fighter, o the opponent, "value n" `+0x2574 + 2n`, "flag n" `+0x2370 + n`, "new value n" the value with the
previous frame's low byte `+0x25ce + n` different, lv `FUN_0022daf8` and "draw" `sc3_ai_float` x 100 unless stated.

**0x44** (start `FUN_0024a7a8`, update `FUN_0024a860`): the deadline `+0x14f4` = 45 / 25 / 23 / 20 frames at the levels 0 .. 3, 0
above; `+0x1654` = 0. The update runs the action's time (`FUN_002433a0`) and past the deadline clears `+0x15ec / +0x15f0 /
+0x1654 / +0x1658` and ends the action (state 2). **0x45** (start `FUN_0024a8b8`): the deadline 30 (not read by its update),
`+0x1654` = `+0x156c` = 0; the update `FUN_0024a938` is `FUN_00244c70(b, 0x45)` (1.10).

**The guard start `FUN_00247fd0`.** The words: state `+0x1548`, `+0x154c` (frames before the block, state 0xb's count),
`+0x1554` (state 0xb's direction), `+0x1588` (its phase), `+0x158c` (o's value 0xa was 1), `+0x159b` (a command was drawn),
`+0x159c` (a count, 3), `+0x159d` (command 0x10 was drawn), `+0x159e` (state 8 was drawn), `+0x15a0` (state 1's tries), `+0x166c`
(the command to run).

1. d = `sc3_ai_float`; deadline `+0x14f4` = 50 + cos(d turns) x 9.999999 (0x411fffff).
2. State 7 with f's flag 0xe 1, else 0.
3. t = counter C `+0x150c` when o's value 0x2a is 0xe, else 0. With o's value 0x16 0xf or 0xd, lv += 2. The guard opens with f's
   flag 3, or when a draw <= t x a + b with (a, b) by min(lv, 6) of (0, 25), (2, 35), (5, 55), (5, 68), (5, 80), (5, 95),
   (0, 105). Closed: the request `+0x15f0` 0, state 9.
4. Open: the request 0x40; with o's value 0x2a 0xe and lv >= 2 a second draw <= t x a + b ((0, 1), (15, 5), (30, 15), (45, 25),
   (40, 40), (50, 50)) makes it 0x80.
5. s = counter B `+0x1508`, the cap 0.5: with o's value 0x2a 0x16 (or character 0x12 in motion 0x1a8, 7 in 0x198) the cap is 0.7
   and s grows by 2 lv; o's value 0x2a 0x19 adds lv to s. With s >= 4 a draw (0 .. 1) below min((s - 3) x 0.2, cap) takes request
   0x40 and state 1.
6. `+0x166c`, `+0x158c`, `+0x154c`, `+0x159b`, `+0x159d`, `+0x159e`, `+0x1654`, `+0x1658` = 0, `+0x159c` = 3.

**The guard update `sc3_ai_guard_update` 0x2483f0** (`06` 9 item 5):

1. `+0x1658` set: it counts down, never below 1; at 1 the frame is `FUN_00244c70(b, +0x166c)`.
2. f's flag 3 set, its value 1 not 0xb / 0xc and the state not 9: the request is 0x80 with o's sensor 0x18 else 0x2000, state 7
   from level 3; return 0.
3. The action's time runs. **Command 0xc**: while no command was drawn, o's value 0x16 is 3 (or o is character 0x12 in motion
   0x144 within 1.8 m) and the state is not 9, `+0x159c` runs down; below 0, `+0x159b` = 1 and a draw <= (5, 10, 20, 30, 50)[lv]
   (the last above) picks command 0xc ahead (`FUN_002436d8`: the action's bit, the picker, the frame's cache). With a command:
   `FUN_00243320(b, 0xc, -1)`, `+0x1658` = `sc3_ai_rand(8 - lv)` + 2, `+0x156c` = `+0x1654` = 0 and the update returns 0 at
   once. In every other case of this step (counting too) the deadline moves 30 frames on.
4. o's value 0xa 1 sets `+0x158c`.
5. **The turn.** o reels = `FUN_00242e20` (below) and o's value 0x16 not 7. State 7: past the deadline, or from time 10 on with
   o's flag 0x39 or 0x23, turn 2, or, when o reels, a draw of state 8. State 8: past the deadline or with o's flag 0x22, 0x39 or
   0x23, turn 4 unless o reels. Other states: past the deadline, or held (`FUN_002433c0(b, 3)` with f's value 0x2c not 0x14), or
   o's flag 0x39: turn 1, or, when o reels, one draw of state 8 (`+0x159e`, not in state 9). A draw of state 8: <= (10, 50, 65,
   75, 90, 100)[lv] takes state 8 and the deadline time + 60.
6. **The answer.** A react flag from draws of 0.5 on: o new value 0x2a 0x1e or 0x14; new value 3 0x14 unless o's motion record
   has a word `+0x3c` other than -1; character 0x11 new value 3 0x13, character 7 new value 3 0x12; set at once for character
   0x11 in motion 0x15b past frame 35, character 1 in motion 0x152, and character 0xc in the motions 0x162, 0x177, 0x179 ..
   0x17b with o's bearing `+0x3b34` above 0.05 or below -0.6 (which also clears `+0x159d` and o's value 0x16 6). With neither the
   flag, a new value 0x16 0x23 nor a key 0x2d .. 0x32 the turn stays. Else, unless `+0x1658` or `+0x159d` is set, o's value
   0x16 is 6, or f has flag 0xe with flag 0xf not 1: `+0x159b` = `+0x159d` = 1 and a draw x (33 with the stun gap below 0, else
   100) <= (20, 40, 50, 70, 80, 95)[lv] picks command 0x10 ahead: none -> turn 1; else `FUN_00243320(b, 0x10, -1)`, `+0x1658` =
   `sc3_ai_rand(12 - lv)` - min(lv, 4) + 5, `+0x156c` = `+0x1654` = 0, turn 3.
7. A turn: with `+0x1658` 0 the action ends (`FUN_00243380`), at 1 the command runs; else 0.
8. **No turn.** o's flag 0x39 without a new motion (`+0x16a0`) sets `+0x16c4`. States 0 and 7 with o's flag 0x39 clear: with o's
   sensor 0x15 (else 0x18) and no attack record or live channel: state 1, `+0x154c` and `+0x15a0` 0, return; with them the block
   (below); then, under the same condition, sensor 0x14's block. In state 0, sensor 0x10's step aside. Then the state's work.

**Sensor 0x15's block.** e = the record's `+0x36`, n = e - o's clock; n above 200: n = 10 r + 13, e = n + clock. w = max(counter
A `+0x1504`, 0) x max(lv, 3), + max(C, 0) x 10 with o's value 0x2a 0xe, -100 with 0x2a 0xf. late = b - a r - w < e with (a, b) of
(30, 50), (20, 40), (10, 35), (5, 30), (5, 30), (5, 25), (10, 20) by min(lv, 6). Not late and the request not 0x80: state 2.
Else n -= clamp(n - 9, 2, 9) x r + 6.1; with o's value 0x2a 0xe: with C not 0, n -= 4 r + 5, and when late with f not held C
counts down. A counts down, state 1, `+0x154c` = n, `+0x15a0` 0.

**Sensor 0x18's block.** e, n as above (no 200 rule). share = max(B, 0), + lv with o's value 0x2a 0x19 or 0x16 or the special
motions of step 5 of the start; w = min(share, 3) x max(lv, 2); (a, b) of (20, 45), (10, 38), (10, 33), (5, 28), (5, 25),
(5, 20), (10, 20). Not late: state 2. Else the same lead, B counts down, state 1.

**Sensor 0x14's block.** d a draw: below level 4, d < (0, 0, 5, 20)[lv] with `+0x158c`; at 4 and 5, d < (30, 50) or `+0x158c`;
from 6 on `sc3_ai_float` < 50 (always). Yes: state 1, `+0x154c` = 5 r; no: state 2.

**Sensor 0x10's step aside** (not with o's value 0x2a 0x12 or sensor 0x18; with an attack record and a live channel): n = e -
clock, above 200: 20 r + 13. With (a, b) of (6, 40), (5, 40), (4, 35), (3, 30), (2, 30), (2, 27), (0, 25) and d = `sc3_ai_float`,
s = 2 d at levels 4 and 5, else a d: b - s < n steps aside (`+0x1554` = 1 or 2 by `FUN_002309a0`, `+0x154c` 0, state 0xb, phase
0), else state 0xc.

**The state's work** (the feint word 0x452c50 + 4 x o's side is drawn `sc3_ai_rand(2)` while o's flag 0x21 is set). State 1:
`+0x154c` counts down; at 0 or below the request is 0x80, and with o's sensor 0x16 `+0x15a0` counts, from 6 on at level >= 3 the
request 0x40. States 7 and 8: the guard request `FUN_00242f30`; with o's value 0x2a 0x19 (or character 0xb in motion 0x185) and
the feint word set: 0x80 and state 1. State 9: request 0. State 0xb: `+0x154c` counts up; phase 0 holds the direction
`+0x15ec` = `+0x1554` and from 2 on releases it (phase 1, count 0); phase 1 releases it and from 2 on holds it again; other
phases hold it. Other states: request 0x40.

**The helpers** [C code]:

| Function | What it does |
|---|---|
| `FUN_00243040` / `FUN_00243090` / `FUN_00243108` | one off a guard counter: B while not negative, A and C while positive |
| `FUN_002436d8(b, a)` | `FUN_00243320(b, a, -1)`, the picker; a command above 0 into the frame's cache; false otherwise |
| `FUN_00242e20(b, o)` | o reels: value 0x16 6 or 0x21, character 0xb in motion 0x184 or 0x11 in 0x15b, or in value 0x2a 0x1c the word 0x452c48 + 4 x o's side, drawn `sc3_ai_rand(2)` while o's flag 0x21 is set |
| `FUN_00242f30(b, f)` | the guard request: o's sensor 0x15 with f's flag 2 -> 0x80; else 0x17 -> 0x40; else 0x18 -> with 0x1d or 0x1e a draw (0x40 below 0.8, else 0x80), without 0x80; else 0x40 |
| `FUN_00250e90(f)` | the stun gap: 0 unless a fighter's value 2 is 3; with f's flag 0xe o's attack: end = frames left + 1, stun = int(f's stun + 0.5), end - stun; with o's flag 0xe f's attack: stun - end (o's stun); neither: 0; -999 without that channel or unless the smaller of end and stun is below 6 |

**The ring probes `FUN_00230768(b)`**, once a frame (`+0x1718`, cleared by think): the yaw `FUN_00100c28`(o.x - f.x, o.z - f.z)
on the positions `+0x4450`, its rows `FUN_001012b0`; for i = 0 .. 7 the point rows x 2.5 x `FUN_00100ae0`((i - 4) x -0.125 + 0.5)
(`FUN_00102f28`) + f's position; v = |`FUN_001fd378`| on the area polygon (1.6) into `+0x16f4 + 4i`, and bit i of `+0x1a40` for v
<= 0.99. The word `+0x1714` takes the smallest value below 0, so stays 0. **`FUN_002309a0(b)`** (the step's side): direction 1
weighs the bits 0x20, 0x40, 0x80 by 1, 2, 1, direction 2 the bits 2, 4, 8 by 1, 2, 1; a single side with a bit is taken, else
the heavier, a tie by `FUN_00250898(o)` == 1 ? 1 : 2, the byte 0x452c7a + 3 x resource (index 0 outside 1 .. 83).

**The VU trigonometry** [C code + capture: the probes' nine words equal on 12 attract and 15 Standard frames]. Products and sums
round toward zero (VU0, and the FPU's add.s / sub.s); angles are turns. The sine polynomial of the programs 0 and 7 is x + t x,
t = x^2 c4 + (x^4 + x^2)(c1 + x^2 c2 + x^4 c3), c = 0x3c0bd0f0, 0xb9526c8f, 0x362e9bf5, 0xbe3367b3.

| Function | Program | Result |
|---|---|---|
| `FUN_001009b8(x)` | 0 (scale pi/2) | sine: q = 4 \|x\|, n = int(q), f = q - n (1 - f for n odd), poly(f pi/2) with the sign of x flipped for n & 2; sin(1/4) = 0x3f800001 |
| `FUN_00100aa8(x)` | 0 | cosine: `FUN_001009b8(x + 1/4)` |
| `FUN_00100ae0(a)` | 7 (scale 2 pi) | (sine, cosine): for v = a + 1/4 and a + 1/2, fr = \|v - trunc(v)\|, u = 3/4 - fr past 1/2 else fr - 1/4, poly(2 pi u) |
| `FUN_001012b0(a)` | 7 | the y rotation's rows (c, 0, -s), (0, 1, 0), (s, 0, c) with the phases folded into [-1/4, 1/4] |
| `FUN_00100c28(y, x)` | 0x1e (atan, then x 1/2 pi) | atan2 in turns: q = (\|y\| - \|x\|) / (\|y\| + \|x\|) (the VU divide toward zero [L]), pi/4 + a polynomial in q, then the quadrant (y, x negative: t - 1/2; y: -t; x: 1/2 - t); 0 for two zeros |

The world step's word `DAT_0041adec` (0 the thrower carries a throw's momentum, 1 the victim; `FUN_001dccb0`) is read by action
0x34's start `FUN_002451f0` for the resources 2 and 0xc.

### 1.12 The movement and attack-wait tactics (0x1e .. 0x3d) in B03 **[C code, B03; checked on captures where run, 2026-11-26]**

Port: `remake/engine/ai_tactics_moves.gd` (`AiTacticsMoves`; 0x22, 0x24 and 0x3a are the guards of 1.11). Tests:
`remake/tests/test_ai_tactics.gd` (from the code) and `test_ai_vm.gd` (the captures; the numbers in 1.10). The captures of
2026-11 run 0x20, 0x23, 0x25, 0x2c, 0x2d, 0x32 .. 0x36, 0x39, 0x3c and 0x3d; those of 2026-12-23 (1.14) the others but 0x1e, 0x1f,
0x21, 0x29 and 0x38, which the arcade never starts (1.13 "Coverage"). f, o, "value n",
"flag n", lv and "draw" as in 1.11; "side" 1 or 2 is also the direction word `+0x15ec`.

**Shared steps.**

* *The wait*: a start's deadline `+0x14f4` = cos(`sc3_ai_float` turns) x span + base. Such starts also clear the gate words
  `+0x1574 .. +0x157c` (`FUN_00243630`), but for 0x23 and 0x2d. 0x21 and 0x30 .. 0x34 clear the gate too; 0x2a, 0x2b, 0x2e and
  0x2f keep it. Every start but those of 0x30 .. 0x34 clears `+0x1654`.

| action | span, base | action | span, base | action | span, base |
|---|---|---|---|---|---|
| 0x1e | 17.5, 35 | 0x27 .. 0x29, 0x2d | 8.999999, 30 | 0x39, 0x3c | 8.999999, 30 |
| 0x20 | 13.499999, 45 | 0x35, 0x36 | 11.999999, 40 | 0x3b | 6.9999995, 35 |
| 0x23 | 8.999999, 30 | 0x37, 0x38 | 5.9999995, 30 | 0x3d | 5.9999995, 20 |
| 0x25 | 11.999999, 60 | 0x26 | 10.999999, 55 | | |

* *The update* first adds the frame to the action's time `+0x1520` (`FUN_002433a0`). *Past* below: `+0x14f4` < `+0x1520`.
  *Held n*: `FUN_002433c0(b, n)`, value 9 set with flag 0xf clear and the time above n (n below 0 counts as 1). *Gate*: the
  update returns until `FUN_00243640` (1.10) opens.
* *The endings*: `FUN_00243380` alone only sets the state `+0x1524` 2. "Ends" below clears `+0x15ec`, `+0x15f0`, `+0x1654` and
  `+0x1658` first (as 0x44's); "walk end" clears `+0x15ec` and `+0x1654`; "stop" clears `+0x15ec`, `+0x15f0` and `+0x1654`.
* *Pick c*: `FUN_002436d8(b, c)`; with a command, `FUN_00243320(b, c, -1)`, `+0x1658` = the count (1 unless stated),
  `+0x156c` = `+0x1654` = 0. While `+0x1658` is set the frame is `FUN_00244c70(b, c)`.

**The tactics** (start / update addresses):

* **0x1e** (0x249d48 / 0x249da0, gate): past with `+0x1658` 0, or held, ends. The key 0x2d with `+0x1658` 0 sets `+0x166c` =
  0x10 and picks 0x10. Without a command the request is 0x80.
* **0x1f** (no start / 0x244f00): `FUN_00243380` after 30 frames or when held (no time bound).
* **0x20** (0x245538 / 0x245668, gate): the start takes the open side (`FUN_00230a90`) into `+0x1554`; the state `+0x1548` is 4
  from level 3, at the levels 1 / 2 on a draw below 0.2 / 0.7, else 0; the phase `+0x1550` and its ticks `+0x15a0` 0. The step:
  phases 0 and 2 stand 3 frames and walk on the 4th (next phase), phase 1 walks 3 more and stands (phase 2), phase 3 walks; a
  phase past 3 writes no direction. In state 4 against o's value 0x2a 0x12 without sensor 0x18: no direction, request 0x40. Past
  with `+0x1658` 0, or held 2, ends. The key 0x2f with `+0x1658` 0 from the time 11.9 (0x413e6666) picks 0x1b with the count
  `sc3_ai_rand(0xc - lv)` - min(lv, 4) + 5; the count runs down to 1, and at 1 the command runs.
* **0x21** (0x245908 / 0x245950, gate): walks 8 for 30 frames (`+0x1554`, deadline 30); past with `+0x1658` 0, or held, ends.
  The key 0x30 picks 0x1b.
* **0x23** (0x247e58 / 0x247eb8, no gate): `+0x1548` = `+0x154c` = `+0x166c` = 0. Past with `+0x1658` 0, or held, ends. o's
  flag 0x39 without a new motion (`+0x16a0` 0), or flag 0x23, sets `+0x16c4` and picks 0x10. Without a command the request is
  0x80.
* **0x25** (0x245a68 / 0x245b28): against o's value 0x16 0xf the deadline grows 20. State 4 with f's flag 0xe and value 0x2c
  not 0x14, else 0; the answer flag `+0x1500` 1, the lead `+0x14fd` 2, `+0x14fe` 0, `+0x166c` 0.
  * State 4 (no gate): past or o's flag 0x39 ends, else the guard request (`FUN_00242f30`).
  * Gate. over = 1 with o's value 0x10, 3 with f's flag 0xe. State 0xe: `+0x14f8` += 1; above 1 without f's value 0x16 over = 2;
    above 90 over = 1; with over 0 the request is 0 and the update returns. Past or over ends; state 0xe returns.
  * Out of state 0xd, the aim: the row `3 x +0x1a30 + lv` of 0x4d0f50 (answer %, lead %, span): (0,0,6), (0,0,6), (0,30,6),
    (60,50,4), (70,70,2), (100,90,0), (100,100,0), the last past 6. `+0x1500` = draw < answer; draw < lead takes `+0x14fd` =
    `sc3_ai_rand(span)` + 2, else `+0x14fe` = 1 (at once); against o's value 0x16 0xf or 0xd `+0x14fe` 0 and a new lead. State
    0xd.
  * A frame step above 1 turns a lead of 2 into 3. With o's attack record: end = its `+0x36` (against value 0x16 0xf by f's
    character: 8, 11, 37 0x3f; 18 0x3d; 19, 21, 34 0x40; 36 0x3e; 38 0x3c; else 0x41), left = end - int(o's clock) - lead (999
    without a record); clock >= end - lead sets `+0x14fe`.
  * `+0x14fe` set: the answer (below; `+0x1500` 1 reads the sensors, else any), `+0x14f8` 0, state 0xe. Else the request is 0
    until the time passes 10 or f's flag 1 of the previous frame (`+0x241d`) is set, then 0x40 while left > 6, else 0.
  * **The answer** on o's sensors: 0x1a: 0x2000 with 0x1b else 0x4000; else 0x17: any with 0x16, else 0x8000 or 0x2000
    (`sc3_ai_rand(2)`); else 0x18: 0x10000 or 0x4000; else 0x19: any; none keeps the request. *Any*: `sc3_ai_rand(4)` of
    0x2000, 0x4000, 0x8000, 0x10000.
* **0x26** (0x2460f8 / 0x2461d0, no gate): lead 2, answer 1, state, timer `+0x14fe`, `+0x14ff`, `+0x14f8`, `+0x1599`,
  `+0x159a`, `+0x166c` 0; the base `+0x1598` by f's value 0x10: 2, 5, 0x1d, 0x22 0x1b; 0x32, 0x35 0x27; else kept.
  * State 0xe: `+0x14f8` += 1; above 1, over = 2 (0 with f's value 0x16; 2 again without f's value 0x10), and o's value 0x10
    once (`+0x159a`) moves the deadline to time + `+0x1599`; past with the timer below 0 and no own value 0x10: 1; `+0x14f8` above
    90: 1. With over 0 the request is 0 and it returns.
  * Past in state 0xd without f's value 0x10: 1; time above 1 with f's value 0xc: 1; time above 0 with f's flag 0xe and value
    0x2c not 0x14: 3. Past and over ends; state 0xe returns.
  * Out of state 0xd, the aim: `+0x14ff` 1; the row lv of 0x4d0ff0 (early %, answer %, span %, two %): (0,0,0,0), (20,0,0,0),
    (40,40,20,0), (50,50,40,0), (60,70,70,0), (80,80,100,0), (100,100,100,100). draw < early: `+0x14ff` 0, `+0x1500` = draw <
    answer, then draw < two: lead 2; else draw < span: lead `sc3_ai_rand(4)` + 2; else the timer `sc3_ai_rand(6)` + 3. A timer
    above 0 becomes timer + base - int(f's clock) and the deadline time + timer + 1. State 0xd.
  * With `+0x14ff` 0 an attack record whose end - lead the clock has reached sets the timer 1. A timer other than 1: request 0,
    the timer one less (a byte). Else the answer, state 0xe, `+0x14f8` 0 and `+0x1599` = 0x14 after 0x2000 / 0x4000, 0x20 after
    0x8000 / 0x10000.
* **0x27 / 0x28** (0x246878, 0x246d60 / 0x246a48, 0x246f30, gate): the start takes the side `FUN_002309a0` (`+0x1554`); state 4
  at the levels 1 .. 5 on a draw below 0.2 / 0.7 / 0.9 / 0.95 / 0.98, always from 6, never at 0; in state 4 a second draw below
  `FUN_0022f240` x 0.25 makes it 0xe. The update walks `+0x1554` (none without f's sensor 3). State 4 against o's value 0x2a
  0x12 without sensor 0x18: no direction, request 0x40. State 0xe against value 0x2a 0x12: n = o's record end - clock (999
  without), with o's channel rate `+0x440` below 1, n += n / rate x 0.5 x draw (drawn without a record too); 0 <= n <= 4: the
  request by o's sensors in order, the last wins (0x15 0x2000, 0x16 0x4000, 0x18 0x4000, 0x19 0x2000); n >= 6: 0x40. It ends
  past the deadline, held, or near the edge: e = |`+0x18`| <= 0.01, or e < |`+0x1c`| with |`+0x1c`| - e < 0.3.
* **0x29** (0x247240 / 0x2472b0, gate): walks 8; the start keeps the area word `+0x20` in `+0x1584`. It ends past, held, when
  |`+0x20`| passes 3.6 or moved more than 1.5, or f's distance `+0x3b30` is above 3.0.
* **0x2a** (0x249ec8 / 0x249ed0, no gate): with flag 3 and value 1 not 0xb / 0xc the request 0x80 (o's sensor 0x18) or
  0x2000; after 30 frames or without flag 3, `+0x1654` = 0x40 and `FUN_00243380`.
* **0x2b** (0x249ff8: the side `FUN_002309a0` into `+0x15ec` at once / 0x24a040): walk end after 300 frames, without flag 3 or
  held.
* **0x2c** (no start / 0x249f70): walks 8; walk end after 120 frames, without flag 3 or held.
* **0x2d** (0x24a0c0 / 0x24a118): state 4 stops; in state 0, once `FUN_00240488(f)` holds, state 4 and request 0x40; stop
  without flag 3, held or past.
* **0x2e / 0x2f** (0x24a220 / 0x24a340): r = `sc3_ai_rand(5)`, s the side `FUN_002309a0`: the second direction `+0x1570` is 5 /
  6 for s 1 / 2, in 0x2e only with r not 0 (r 0: 1 / 2). k = `sc3_ai_rand(20)`: the first `+0x1554` = (4, 0, 0, 0, 8, 8, 8, 8)[k]
  below 8, else the side again. The update counts `+0x154c` frames and walks `+0x1570` while f's combo counter `+0x3a5c` is
  positive, else `+0x1554`; from 8 frames on it goes on only while value 0x2c is 0xe or 7 with flag 3 clear and the time is at
  most 180, else walk end.
* **0x30 .. 0x33** (0x244f60 / 0x245038): the request `+0x1558` and state: 0x30 0x20000 / 0x12, 0x31 0x100000 / 0x13, 0x32
  0x40000 or 0x80000 (a draw below 0.5) / 0x14, 0x33 none / 0x15 with `+0x15ec` 0. Busy = flag 0x4c or 0x4d. State 0x15: request
  0 while busy, else it ends. State 0x16: value 1 0xb / 0xc, or not busy past 30 frames, gives 0x17; request 0. State 0x17: in
  value 1 0xb / 0xc it waits for the gate; then `+0x15ec` 0, ends. Other states: 0x16, the request `+0x1558`, `+0x1654` 0.
* **0x34** (0x2451f0 / 0x245410, gate): deadline 15; the row lv of 0x4d0f10 (grab %, share %, one %, four %): (0,0,0,0),
  (25,50,0,0), (50,50,0,40), (80,37,2,60), (90,40,5,80), (100,50,10,90), (100,90,100,100). A draw below grab takes the state
  `FUN_00245170(o, share)` (a draw below share: 0xf with o's value 0xf 1, else 0x10; above: the other), else 0. The delay
  `+0x157c` is 1 (draw below one), 4 (below four) or 9, + 9 against o's resource 0xc or 2 while `DAT_0041adec` is 1; the gate
  `+0x1574` = 1. The update ends without the key 1; state 0xf asks 0x200000, 0x10 0x400000 (then 0x11, `+0x1654` 0); 0x11 sets
  state 0, `+0x1654` 1, clears the pad (`sc3_set_fighter_pad(b, f, 0)`) and the request; state 0 ends past the deadline.
* **0x35** (0x247560 / 0x247678, gate): r = `sc3_ai_rand(6)`: 3 .. 5 back (4), 0 / 1 back and the side, 2 the side alone; back
  alone against o's character 0x12 in motion 0x1a8 or value 0x2a 0x16. The band `FUN_00251120(f)` is kept in `+0x155c`. It walks
  (a side bit 2 not with f's flag 2) until band 0, or the band changed and f's distance is inside its reach; held or past end it.
* **0x36 / 0x37** (0x247780, 0x2478d8 / 0x2477f8, 0x247950, gate): walk 8; 0x36 ends at band 3 or on a changed band outside
  the reach, 0x37 at band 3; held or past too.
* **0x38** (0x2479f8 / 0x247bd0, gate): within 1.5 m of the centre no direction and a frame's wait; else the bearing
  `DAT_004197d8` (A10 `DAT_00419dd8`, side 1 -> side 2; + 0.5 for side 1), d = atan(-z, -x) - bearing wrapped: |d| < 1/8 gives
  4, d in [-3/8, -1/8) 1, [1/8, 3/8) 2, else 8. State 0xb, the band kept; it ends in state 0, held or past.
* **0x39** (0x2473a0 / 0x247428, gate): the open side (`FUN_00230a90`); a still frame, then it walks. Past with `+0x1658` 0, or
  held 2, ends. The key 0x2f picks 0x1b.
* **0x3b** (0x249bd8 / 0x249c68, gate): walks the side `FUN_002309a0`; held or past ends; o's flag 0x39 without a new motion
  sets `+0x16c4`; the key 0xf ends it.
* **0x3c** (0x24a408 / 0x24a460, gate): ends on the key `+0x1a24` (the key that chose the action), held or past.
* **0x3d** (0x24a518 / 0x24a628, no gate): the period by lv (0x4d11e0: range, plus: (0,61), (0,61), (3,6), (4,3), (3,3), (2,2),
  (0,2): plus + `sc3_ai_rand(range)`) into `+0x1580` and `+0x157c`, `+0x1570` = 1. Under flag 0x4e `+0x157c` counts down; at 0
  or below the direction is 1 while `+0x1570` is 1, else 2 (and `+0x1570` = 2), and the count restarts; other frames 0. Without
  flag 0x4e: after a frame with it (`+0x246a`) the deadline is time + 10 + `sc3_ai_rand(6)` - 2 lv; without the flags 0x4c / 0x4d
  the request 0x40, state 4, `+0x15ec` = `+0x1570` = 0, else it ends. Past ends it too.

**The helpers** [C code]:

| Function | What it does |
|---|---|
| `FUN_00230a90(b)` | the open side: `FUN_00250898(o)` == 1 ? 1 : 2; the probes' weights (`FUN_00230768`, the bits 2, 4, 8 against 0x20, 0x40, 0x80 weighted 1, 2, 1) differing by 2 or more take 1 when the bits 2 .. 8 weigh less, else 2; below level 4 a draw below 0.5 - 0.1 lv swaps it |
| `FUN_002508d0(f)` | the reach in metres: byte 0x452c79 + 3 x resource (index 0 outside 1 .. 83) / 10 |
| `FUN_00240488(f)` | free to step: o's flag-0x23 timer (0x452910) at least 15, f's flag 3, and flag 0xe clear or f's channel 1 with no frame left |
| `FUN_00251120(f, 0)` | the band 0 .. 3 of f's distance (1.9) |

### 1.13 The attack tactics (0x3e .. 0x43) in B03 **[C code, B03, 2026-11-26; checked on captures, 2026-12-23]**

Port: `remake/engine/ai_tactics_attacks.gd` (`AiTacticsAttacks`). Tests: `remake/tests/test_ai_tactics.gd`. The bouts of
the attract, Standard and training run none of them but 0x41 (the 281 frames of action 0x40 at the start of `ai_attract3.json`
are the second side's brain left over from before the capture: its time `+0x1520` stands at 11.0 and its state `+0x1524` turns
0 -> 2, never an update); **five scripted bouts of 2026-12-23 run the other five, and every checked frame equals the port**
[C capture] (1.14, "The special keys' bouts"). The keys that choose them are in 1.9. Notation as in 1.12; also S = `+0x1548` (the
tactic's state, a request bit in 0x41 / 0x42), the phase `+0x1550`, the held directions `+0x1554`, the mode `+0x1590`, the
branch `+0x1592`, the count `+0x1594`, the period `+0x1596`, the ending flag `+0x1588` (all u16 from `+0x1588`), the command's
argument `+0x166c`. "dirs d / request r" write `+0x15ec` / `+0x15f0`. *Ahead* = the frames left of o's attack: the record's
`+0x36` less int(o's channel-1 clock), 0 without a record; *slowed* ahead, with o's channel rate `+0x440` below 1: ahead +
ahead / rate x 0.5 x draw. *Commit c (arg)*: pick c; with a command `FUN_00243320(b, c, arg)` and `+0x1658` = 1, and from the
next frame the update returns `FUN_00244c70` of `+0x166c`. The tactics pick commands only through `FUN_002436d8`, so from
section 4 (1.10).

**Starts** (the deadline cos(draw) x span + base; the counts are `sc3_ai_rand(range)` + plus by lv, 0 .. 6):

| action | start / update | span, base | the count `+0x1594` |
|---|---|---|---|
| 0x3e | 0x24a950 / 0x24b068 | 11.999999, 40 (the deadline doubled) | (65,35) (58,25) (20,10) (10,8) (7,7) (6,6) (3,4); - 3 with f's flag 0xe, - 6 with flag 4 (u16, wraps) |
| 0x3f | 0x24ac48 / 0x24ae48 | 8.999999, 30 | (35,25) (38,22) (20,10) (10,8) (7,7) (6,6) (3,4); - 3 with flag 0xe |
| 0x40 | 0x24b758 / 0x24ba60 | 13.499999, 45 | as 0x3e |
| 0x41 | 0x24d928 / 0x24e4c8 | 71.999992, 360 | by the period (below) |
| 0x42 | 0x24c578 / 0x24cca0 | 71.999992, 360 | by the period |
| 0x43 | 0x24bd08 / 0x24bfa8 | 8.999999, 30 | none |

* **0x3e** (gate cleared): the open side (`FUN_00230a90`) into `+0x1554`, phase and mode 0. Against o's value 0x16 0x24 .. 0x28 the
  mode becomes 1 on a draw below 0.02 / 0.05 / 0.4 / 0.7 at the levels 0 .. 3, always from 4. Branch 0; from level 2 on a draw below
  min(0.5, 0.1 (lv - 2) + 0.2) it is 10 (*late*), cleared again against o's value 0x16 0x20 or 0x2a 0x1b.
* **0x3e update** (gate): a picked command runs. Without o's sensor 0x1f it ends, but not for Yoshimitsu's (character 0xf)
  motions 0x161 / 0x15b or Ivy's (0xb) 0x177 / 0x192 / 0x18e. It waits until the time reaches the count. Then, with the mode 1
  against value 0x16 0x24 / 0x27, the *answer*, else the *close*; a pick returns 1. Past with `+0x1658` 0, or held 2, ends.
  * The answer: S = 0. Ahead (not slowed) above 32: with f's flags 3, 0x20 and 4 clear, S = 0xb, dirs 4, request 0. Else ahead
    grows by max(0, draw x (6 - lv) x 5); past 4.5 m (`+0x3b30`) S = 0xb, dirs 4; inside 4.0 m with ahead below 28 and o's
    channel-0 clock `+0x28` below 64, S = 0xb, request 0x10, `+0x1654` = 1; with f's flag 3 S, dirs and request 0. Dirs 4 are
    dropped when the time passes the deadline - 4. In the band 0 or 1 with f's flag 4 and not 0xe, a draw below 0.01 (lv - 3) +
    0.01 sets S = 0xa. S 0xa commits 0xc with the argument int(ahead) (dirs and request 0).
  * The close: the first step writes no direction (phase 1), later ones `+0x1554`. From level 1 command 0xc is picked
    (`FUN_002436d8`); with o's attack record and a live channel, ahead (slowed) above 30 at the time count + 50 from level 4
    redraws *late* (below min(0.2, 0.1 (lv - 4) + 0.1)). It is started with the argument max(ahead, 14) once o's bearing
    `+0x3b34` is past 0.15 (0x3e199999) turns either way, or late with ahead above 16 (`+0x1658` 1; the dirs, `+0x156c` and
    `+0x1654` 0). Else on the key 0x2f, with `+0x1658` 0 and not against Ivy's three motions, command 0x1b is committed.
* **0x3f** (no gate clear): S = 0x18 against o's record with the bits 0x41 in `+0x32` and sensor 0x10, else 0; `+0x1554` the side
  `FUN_002309a0`, request 0x80, `+0x154c` = `+0x1654` = 0; branch 0, from level 2 on a draw below min(0.5, 0.1 (lv - 2) + 0.2)
  10.
* **0x3f update**: without o's sensor 0x1f it ends; past, held or on o's flag 0x23 too. Once the time reaches the count: S 1
  holds the request 0x80; S 0 runs a picked command, else 0x80; S 0x18 waits with request 0 and dirs `+0x1554` until o's
  attack has fewer than 20 frames left (not slowed), then S 1 and 0x80. A block that would pick 0x10 on o's flags 0x39 and 0x23
  cannot run (0x23 has ended the tactic) [C code].
* **0x40** (gate cleared): *low* = key 0x15 or 0x16. By lv: 0: side 8 on a draw below 0.1, else *still*; 1: r = `sc3_ai_rand(10)`:
  1 strikes, 2 .. 4 side 8, else still; 2: with `sc3_ai_rand(4)` not 1, low strikes, else side 8; 3: with `sc3_ai_rand(2)` not 1,
  side 8; 2 (on a 1), 3 (on a 1) and 4: strikes inside 2.7 (0x402ccccc) m or low, else side 8; from 5 on nothing is chosen.
  Still writes `+0x1554` 0 and shortens the deadline by 30; a side writes `+0x1554`, otherwise the old word stays. S = 0xa (strike)
  or 0xb. `+0x1654` = `+0x166c` = 0, the band kept in `+0x155c`; against o's value 3 8 the deadline is 120.
* **0x40 update** (gate): a picked command runs; it ends unless key 3 answers 4 or o is Mitsurugi (1) in motion 0x172. Past the
  count: S 0xa without f's flag 3 commits 0xc; S 0xb without flag 3 walks `+0x1554`. Then past the deadline, held or on o's
  flag 0x23 it ends (but not for that Mitsurugi motion); otherwise `+0x1554` is cleared in the band 3 and written to the dirs.
  This last write also overwrites the dirs 4 that a failed commit sets past 1.8 (0x3fe66666) m [C code].

**0x41 / 0x42** share the period, the effective level and the branches. The period `+0x1596` by lv is `sc3_ai_rand(range)` + plus
and the first count int(period x draw x scale) + extra: (15,15; 2, 11), (5,9; 1.5, 8), (4,8; 1.2, 7), (4,7; 1, 7), (4,6; 1, 6),
(3,4; 1, 6) for the levels 0 .. 5; from 6 both are 1. The *effective level* of the branch draw is lv, one up when
`sc3_ai_rand(100)` is below the remembered-move weight w = `FUN_0022f240(b, 0)`; mode and branch are cleared.

* *The low branch* (effective 0 .. 2): on a draw below 0.1 / 0.5 / 0.7 the mode is 3 and the branch: at 0, 6 when
  `sc3_ai_rand(3)` is 2, else 3; at 1 from {3, 3, 4, 6, 2}; at 2 from {3, 3, 4, 2} (0x41) or {3, 3, 4, 6} (0x42). 0x41 at 2 turns a 4
  into 3 on sensor 0x16; 0x42 at 2 first takes 4 on sensor 0x18 with the guard count `+0x1508` at least 3, then the same.
* *Sensed*: o's sensors 0x15, 0x16, 0x18, 0x19 in turn set the branch 4, 3, 4, 3 (the last wins).
* *Seen enough* (after the branch): a draw x 100 below w / 4 overrides: mode 3, branch 7 and S = 0x2000; 0x41 instead takes the
  branch 8 with S = 0xb on a further draw below 0.4 when f is calm, free and the margin is above 6. *Calm*: f's flags 3, 4, 0x20
  clear, value 0 not 0xc, value 1 not 0xb / 0xc.
* **0x41 start** (no gate clear): S = 4 and request 0x40 after the states 4 / 1 or with f's flag 0xe, or with the pad bit 0x40
  held on a draw below 0.1 / 0.3 / 0.5 / 0.7 / 0.9 (always from level 5); else S 0. Ahead is slowed. With flag 0xe the margin =
  ahead - f's `+0x3a48`; up to 10 means not *free*, and then inside o's first 5 frames with ahead above 10 the tactic's state
  `+0x1524` is 2 at once. `+0x1554` = the open side, 1 with f's flag 2. From effective level 3 (mode 3): sensed; against Ivy in
  motion 0x219 / 0x216 branch 3; each test below may overwrite the branch, in this order, and each draws:
  1. ahead above count + 10, a draw below 0.5 and free: branch 0 on (a draw below 0.3 and o's distance below 2.5) or low, else
     2 on a draw below 0.5, else 1;
  2. a draw below 0.1 and calm: 9 (S 4 becomes 0xa);
  3. below 0.15 and calm: 8 (S 4 or o's value 3 0x18 becomes S 0xb);
  4. below 0.01 and o's value 0x16 not 0x10: 7;
  5. against value 0x16 0x10: below 0.1: 10; then a draw below (o's distance - 1.5) x 0.25 and calm: 8 with S 0xb, from level 4
     `+0x1554` also takes the bit 4;
  6. against value 3 0x18, a draw below 0.15 and calm: 8, S 0xb;
  7. a draw below 0.125 and 1 <= margin <= 6: 7, from level 4 S 0x2000.
* **0x42 start**: S = 4 / request 0x40 after the states 4 / 1 or with flag 0xe, else 0; ahead not slowed. From effective level 3
  (mode 3): sensed; ahead above count + 16 and a draw below 0.7: 0 on a draw below 0.5 or low, else 6; below 0.05: 9 (S 4 becomes
  0xa); below 0.01: 7. Then seen enough, and `+0x1554` the open side.
* Both starts end with `+0x166c` = 0, phase 0 and the ending flag 0.

**The updates of 0x41 / 0x42** (0x24e4c8 / 0x24cca0): a picked command runs. 0x41 slows ahead, and against o's resource 0x4c
with value 0x16 not 0x10 adds (distance - 1.5) x 8; 0x42 takes ahead as it is. The chance c by lv: 0.5, 0.6, 0.7, 0.725, 0.75,
0.8, 0.98.

* *The count*: `+0x1594` less 1; the branch runs only in mode 3, and in S 0 not at the count's end (there only a draw below c
  turns S to 4). *Turn to x* (at the count's end): a state other than x becomes x on a draw below c. *S 4* holds the request 0x40.
* Branches **0, 9** (0x41: 0, 9): turn to 0xa; there (branch 0 only) a draw below c, ahead at most 14 and a second below c turn S
  to 4 and sense again. In S 0xa command 0xc is committed; 0x41 holds the request 0x40 either way, 0x42 writes dirs 0 and holds
  0x40 only without a command.
* Branches **1, 2, 6, 8** (0x41 also 10): turn to 0xb. At that turn 0x41 commits 0xc for 1 / 8 with o's bearing past 0.15 and a
  draw below c (request 0x40); branch 10 turns to 4 on a draw below c inside 1.7 (0x3fd99999) m (and senses); but for 8, ahead at
  most 2 x period + 3 and a draw below c: sensor 0x18 sets branch 4 and S 4; ahead at most period + 3 and a draw below c: S 4,
  sensed. 0x42 commits 0xc for 1 with 16 < ahead < 28 on a draw below c (S 0xa, dirs 0); but for 8 on a draw below c: ahead at
  most 24 and a draw *not* below c turn S to 4 (sensed); ahead at most 3 x period + 8: branch 4 as above; ahead at most period +
  3: S 4 as above. In S 0xb the dirs are `+0x1554` (6: 8; 0x41's 10: `+0x1554` | 4); with f's flag 2 0x41 adds the request 0x40,
  0x42 writes no direction.
* Branch **3**: at the count's end turn to 4; holds 0x40.
* Branch **4**: at the count's end in a state other than 1: from S 4 a draw below c^3 turns to 1 (0x42 then, on sensor 0x18, a
  draw below 0.35 c leaves for branch 5); otherwise, and from any other state, a draw below c turns to 4. S 4 holds 0x40, S 1 0x80.
* Branch **5**: turn to 1; in S 1 with the phase set the request is 0x800000 (phase 1) or 0x10; else 0x40, with ahead at most 14
  and a draw below c the request 0x10 and phase 1 or 2 by a draw below 0.5; ahead at most 6 and a draw below c: 0x80, branch 4.
* Branch **7**: turn to 0x2000; there, with 0 <= ahead <= 4 and f's flag 1 of the previous frame clear, dirs 0 and the request by
  o's sensors, the last wins: 0x15 0x2000, 0x16 0x4000, 0x18 0x4000, 0x19 0x2000.
* *The end*: with `+0x1588` set, at the count's end on a draw below c^2, or at once with the phase set: command 0x11 on o's flag
  0x23 (committed with `+0x16c4`), else the tactic ends. `+0x1588` is gathered after every step: o's flag 0x22, 0x39 or 0x23, past,
  o's value 0x2c 0x14, value 0x16 7 or flag 0xe, f's flag 4; also, in 0x41, ahead at most 0 with o's sensor 0x20 and flag 0x21
  both off, in 0x42 o's sensor 0x20 off. A count at 0 reloads from the period.

* **0x43** (no gate clear): S 0, `+0x154c` = `+0x1654` = `+0x1658` = 0, mode and branch 0; at the levels 1 / 2 on a draw below 0.5 /
  0.7 mode 2 and a branch from {9, 8, 7} / {9, 8, 7, 7, 9, 3, 2}; from 3 mode 2 and {5, 3, 2, 1, 0}, where 5 turns into 1 on the
  key 4 or 3. `+0x1554` the open side.
* **0x43 update**: lasts only against o's value 0x16 8; ahead x 3 against o's resource 0x14. In mode 2 the phase, dirs and request
  are cleared and the branch steps (*walk d*: phase 1, dirs d, S 0xb; *turn b, S, r*: branch b, S, request r):
  * 0, 1: ahead above 20 walks `+0x1554`, else branch 5 / 7;
  * 2: ahead above 20 and |bearing| below 0.125 walks `+0x1554`, else branch 3;
  * 3: ahead above 16 commits 0xc (argument int(ahead), S 0xa), else turn 8, 4, 0x40;
  * 4, 5: on the key 4 or 3 from level 3 branch 1; then ahead above 20 walks 4 / 8 (by the branch drawn), below 16 S 4 / 1 and
    branch 8 / 9;
  * 6: the action ends and 0x25 starts with the key 0x72;
  * 7: with ahead below 20 and (the time at least 4 or ahead below 4): ahead at most 6 gives branch 9, else request 0x10 and S 4;
    otherwise S 0;
  * 8, 9: on the key 4 or 3 from level 2 branch 1; once the time is 4 or ahead below 4: 8 turns to (9, 1, 0x80) past 0.1 turns of
    bearing or 2.3 (0x40133333) m, else S 4 and 0x40; 9 holds S 1 and 0x80 past 0.75 turns or 1.5 m, else turns (8, 4, 0x40).

  Past the deadline, or held with ahead above 6 or at most 0, it ends. On o's flag 0x39 without a new motion command 0x11 is
  committed (`+0x16c4`); a picked command runs.

**Coverage.** With 1.10 .. 1.13 all 69 tactics are ported: `test_ai_tactics.gd` starts and updates every action 1 .. 0x45 and
finds no gap. **Seven of them never run in the arcade** [C code + data, 2026-12-23]: 0x16, 0x17, 0x1e, 0x1f, 0x21, 0x29 and
0x38 stand in no event table of the 51 command files that a settable tactic uses (tactic 2's table names two of them, and nothing
sets tactic 2), and the code starts none of them. The other 62 all ran in the captures of 1.14.

### 1.14 The training's CPU modes and the dummies in B03 **[C code, B03; checked on a capture, 2026-11-26]**

The port is `remake/engine/ai_dummy.gd` (`AiDummy`), set up by `remake/engine/training.gd` (`Training.apply_mode`) and
`AiBrain.input_reset`; `test_ai.gd` checks the modes and both steps from the code, `test_ai_vm.gd` compares them with the capture below.

**Who sets the computer's side.** The training task (`FUN_002fa430`, `03` 2.4.1) keeps the CPU mode at task `+0x54` (0 EASY, 1 NORMAL,
2 HARD, 3 STAND, 4 RANDOM GUARD). It calls `FUN_002f9dc8` at the frame 0 of every round's phase 1 while `DAT_0041974c` is 0, and after
each change of the mode (Start held and left / right pressed; not during the first 0x1f frames of phase 1, not while `DAT_0041974c` is
set). `FUN_002f9dc8` acts on the computer's fighter (the human's `+0x22cc`):

| mode | effect |
|---|---|
| EASY / NORMAL / HARD | the brain's two levels (`FUN_0022c8a0`, `FUN_0022c918`) become 1 / 2 / 4, `+0x2318` = 2 |
| STAND | `+0x2318` = 5, then `FUN_00237b18(side)` (through `FUN_00237c10` / `FUN_00237c30`) |
| RANDOM GUARD | `+0x2318` = 0x60, then `FUN_00237b18(side)` |

Every frame the same task writes 1 to the computer's `+0x3db0` (its hit-class override). In RANDOM GUARD, while the combo damage (task
`+0x60`) is 0, it then calls `FUN_002f9bf0`: `sc3_ai_rand(2)` giving 0 writes 6, 1 writes 1. This draw comes before the frame's AI
steps.

**Which control types the arcade writes.** The stores of `+0x2318` in the B03 decompile write 1, 2, 5, 0x41 and 0x60 only [C code;
the search covers stores written as `+ 0x2318`]. So only two dummies run in the arcade. The factory `FUN_00237138` still knows the types
5 .. 0x2c and 0x42 .. 0x66, with behaviour tables at 0x4b39d8 .. 0x4b4668 (a leftover of the console's training [H]); the other tables
are not ported.

**The dummy object** is `0x452740 + side x 0xd0 + 0x50`, pointed to by `+0xc0` of the side object; its table pointer is at `+0x5c`
(default 0x4b4668, `FUN_00236fc0`). `FUN_00237b18(side)` first looks at the fighter's control type: below 3 it clears the command VM
(`FUN_00233d48`) and writes 0 to the status value 0x1d; 0x2b does nothing; otherwise the factory `FUN_00237138` picks the table (the
group with type 5: the default; 0x60: 0x4b3b28) and `FUN_00237008` sets the object up: `+0x10` the fighter, `+0x14` the opponent
(`FUN_00237ce0`), `+0x28 / +0x30 / +0x34` = 0, the table's init (`+0x1c`: the stand's 0x237d00 keeps the flag-e byte `+0x237e` at
`+0x28`, the guard's 0x23e0a0 at `+0x30`), `+0x54 / +0x44 / +0x40 / +0x4c` = 0. The dispatcher's step is `FUN_002370a8`, the table's
`+0x24`.

**STAND** (table 0x4b4668, step `FUN_00237d18`): G (0x40) while sensor 3 is false (value 0 not 1 or 3, or value 1 4; 1.7) and the status
value 0 is not 0; else no input.

**RANDOM GUARD** (table 0x4b3b28, step `FUN_0023e0b8`):

1. Sensor 7 (flag 3): G.
2. Else, while the opponent has no attack record (`+0x3b5c`) or its motion clock (`+0x430`, truncated) is below the record's first active
   frame `+0x36` - n (n = 3 when the frame step `DAT_00398f70` is above 1, else 2): draw `sc3_ai_rand(2)` into `+0x28`, no input.
3. Else, when the draw was 1: the opponent's sensor 0x17 or 0x1a gives G; else 0x18 gives down + G (0x1040); else 0x19 gives G.
4. In every other case the pad words keep their values.

Both steps write through `sc3_set_fighter_pad`, which stamps the dummy object (`+4 x slot`, the last pad at `+8`). Both end the same
way while `DAT_004528e0` is 0 (no store of it was found [L]): the fighter's flag-e byte is kept (`+0x28` stand, `+0x30` guard) and a rise
writes 1 to `+0x4c`, which no reader was found for [L]. With `DAT_004528e0` set, the stand step runs a timer at `+0x34` instead.

**Captured [C capture, `tools/motion_capture.py --ai --training`, `work/captures/ai_training1.json`: 3700 frames, 5 unstable, none
missed, 2026-11-26].** The tool picks TRAINING on the mode select, then cycles the CPU mode with Start + right: EASY 500 frames, NORMAL
300, HARD 300, STAND 800, RANDOM GUARD 1500, EASY 300. The player's side (id 0x24, control type 1) walks forward, attacks (A, B, K) and
sweeps (down + A); the computer's (id 0x23) switches between the control types 2, 5 and 0x60; both command files are the a1 slots (288,
280). The frames of the mode changes themselves are not in the capture.

* The AI side (EASY / NORMAL / HARD) stepped on 1072 frames: of 210 command steps 203 equal, 2 only after libc draws first, 1 is
  think's work and 4 differ on frames read inside the tick (1.7); think equal on 1037 of 1040 frames, none off; the tactics equal on
  1012 of 1037, 21 behind other draws and 4 torn, none off (1.10); the fight tick's words equal on all 3134 frames; the 3 ring probes
  equal.
* The dummies stepped on 1722 frames (STAND 713, RANDOM GUARD 1009): 1647 equal the port byte for byte (the side object's dummy part and
  the pad words); 75 differ only in the guard's draw, because the idle wait draws the generators on after the capture has read them
  (1.7; from the states at the step itself all 1310 dummy frames of `ai_exact3` are equal) [C capture]; none differs otherwise. The game's dummy pads were 0 (1242 frames) and G (480); down + G
  came up in `ai_training3` (below).
* **The combo condition** of the task's draw [C capture, 2026-12-23]: in `ai_exact3`'s RANDOM GUARD the computer's class `+0x3a64` is 6 on
  489 of 947 ticks whose head finds no combo and on none of 268 inside one (`test_training.gd`, `SC3_TRAINING_CAPTURE`). A K.O.'d
  body's hits (damage kind 0x400, `06` 12) do not count as a combo: the class is drawn on the tick after one.
* A second training capture (`ai_training2.json`, 2026-11-26, 3700 frames, 8 unstable; taken for the statistics, `06` 12)
  [C capture]: think equals on 1057 of 1060 frames, the other 3 (452, 455, 3488), key and action too, with one generator moved
  on first (452 `tt_int` 1, 455 `pm_int` 1, 3488 `tt_int` 3); the tactics equal on 1024 of 1060, 30 behind other draws and 6
  on frames read inside the tick, none off otherwise; one command step differs (196); the dummies equal on 1531 of 1651 frames,
  the other 120 only in the guard's draw.  The frames 107 / 108, 195 / 196 and 207 / 208 were read
  inside the tick (the action's time stands still, then moves by two); 192, 677, 707, 745 and 797 equal bit for bit with the
  generators moved on first (707 `tt_int` 591; the others with offsets below 3000 in two or three generators, one set that
  gives the game's state, found at random, not the only one).
* Three captures of 2026-12-23 (`ai_attract4`, `ai_standard2`, `ai_training3`, packed `.sc3cap`: `tools/capture_pack.py unpack`)
  [C capture]:

  | Result | `ai_attract4` | `ai_standard2` | `ai_training3` |
  |---|---|---|---|
  | Command steps: equal / with other draws or think's work / off | 1439 / 6 / 3 of 1448 | 256 / 2 / 0 of 258 | 78 / 0 / 1 of 79 |
  | Think's words: equal / explained / off | 7333 / 10 / 0 of 7343 | 4575 / 4 / 0 of 4579 | 1302 / 3 / 0 of 1305 |
  | Think with the tactics: equal / behind other draws / read torn / off | 7250 / 81 / 0 / 0 of 7331 | 4537 / 38 / 0 / 0 of 4575 | 1272 / 27 / 6 / 0 of 1305 |
  | Fight tick (`FUN_00242978`): off | 0 of 3690 | 0 of 4581 | 0 of 3051 |
  | Ring probes: equal | 29 of 29 | 4 of 4 | 4 of 4 |
  | Input flag 0x1e (6.6): equal | 9962 of 9962 | 10902 of 10902 | 7374 of 7374 |

  The four command steps off start from a frame read inside the tick (`ai_attract4` 43, 46 and 49, `ai_training3` 115; 1.7).
  `ai_attract4` adds the tactics 0x22, 0x27, 0x30, 0x31 and the attack tactic 0x41 (34 frames) to those a capture ran, `ai_training3`
  0x22, 0x25, 0x34, 0x35 and 0x45 in training. Its dummies (STAND 495, RANDOM GUARD 812 frames) are equal on 1245 frames, the other 62 off only
  in the guard's draw, and down + G (pad 0x1040) came up on 28 frames.
* **The special keys' bouts** [C capture, 2026-12-23]: five bouts of `tools/motion_capture.py --ai --world --pads
  tools/pad_scenarios.json:ai_<fighter>`, in which player 1's pad repeats the attacks that raise the sensors 0x1f / 0x20 or value
  0x16 8, and the computer's Mitsurugi thinks (the script leaves that side to the AI; in the first two bouts only from each attack on):

  | Bout, P1's input | Tactics it adds (checked frames) | Command steps: equal / explained / off | Think with the tactics: equal / behind other draws / read before the update / torn / off |
  |---|---|---|---|
  | `ai_astaroth` (6A then B, A A, 2 1 4 A; the bout twice) | 0x3e (211), 0x3f (15) | 448 / 0 / 0 | 1769 / 37 / 0 / 8 / 0 of 1814 |
  | `ai_nightmare` (Soul Charge, then 1A, also held) | 0x40 (112), 0x42 (370) | 56 / 2 / 1 of 59 | 681 / 16 / 0 / 6 / 0 of 703 |
  | `ai_cervantes` (2 B+K held) | 0x43 (139) | 168 / 6 / 2 of 176 | 1297 / 26 / 2 / 7 / 0 of 1332 |
  | `ai_xianghua` (2 B+K held) | 0x43 (118) | 70 / 2 / 0 of 72 | 944 / 15 / 4 / 2 / 0 of 965 |
  | `ai_hwang` (A+K) | 0x42 (104) | 124 / 1 / 0 of 125 | 992 / 9 / 0 / 3 / 0 of 1004 |

  The fight tick's words, the ring probes (39) and think's words before the key scan are equal on every frame but those read inside
  the tick. The three command steps off follow a frame read inside the VM's step (1.7). Two of `ai_cervantes`' frames (826, 1080) need
  MT19937 as sc3_frame's waiting loop **seeded it anew** between the frames (`03` 4.1), not moved on: the seeds 823 and 701, read from
  the words the frame itself holds, with the AI's draw the 1883rd of 1885 and the 1482nd of 1485 [C capture]: the AI draws among a
  tick's last.
* **The rare actions** [C capture, 2026-12-23]: attract bouts whose command files are changed in RAM, so that the event tables name
  chosen actions (`tools/motion_capture.py --ai-actions`: on the keys whose own tables hold them; `--ai-any-key`: on every key, for
  actions whose own keys are rare: a ring edge, a jump). The code that runs is the game's; the capture keeps the changed bytes and
  the tests apply them to the DVD's file. `ai_ability3` is the capture with forced ability fields (`06` 12.1).

  | Capture | Actions it adds (frames) | Command steps: equal / explained / off | Think with the tactics: equal / behind other draws / read before the update / torn / off |
  |---|---|---|---|
  | `ai_rare1` | 0x6 (1100), 0xb (1066), 0x11 (175), 0x14 (1033), 0x18 (270), 0x19 (46), 0x1d (502), 0x2b (99), 0x2d (40), 0x2e (35), 0x36 (166), 0x37 (66), 0x3a (45), 0x3b (748) | 1286 / 26 / 6 of 1318 | 7693 / 124 / 0 / 11 / 0 of 7828 |
  | `ai_ability3` | 0xd (464), 0xe (216), 0x26 (139) | 761 / 2 / 0 of 763 | 4824 / 46 / 5 / 5 / 0 of 4880 |
  | `ai_rare2` (`--ai-any-key`) | 0xf (1843), 0x12 (797), 0x1b (1230), 0x1c (955), 0x28 (242), 0x2a (175), 0x2f (255), 0x3c (424) | 1624 / 10 / 7 of 1641 | 6193 / 209 / 4 / 4 / 0 of 6410 |

  The 13 command steps and 3 think frames (one of `ai_rare1`, two of `ai_rare2`) off follow a frame read before or inside the AI's step (1.7). The ring probes
  (47, 6 and 154) are equal, the fight tick too. `ai_rare2`'s frame 972 shows the limit of polling: frame 971's Park-Miller word had been
  read after tick 972's draws, and from frame 970's word the AI's draw is the 1700th [C capture].

## 2. Frame/time base **[C]**

`DAT_00399558==0` (NTSC/60 Hz mode, set up at 0x12d1d8+): `DAT_00399578 = 59.94`, `DAT_0039956c (dt) = 0.01668335`, `DAT_00399570 = 1.0` (per-frame "tick" multiplier), `DAT_00399574 = 1.0`,
`DAT_0039957c = 0.1634968 (= 9.8 * dt, per-tick gravity step)`, `DAT_0039955f = 60` (ticks/s used for round timers). PAL/50 Hz: `DAT_00399570 = 1.1988`, `DAT_00399574 = 0.8341675`, `DAT_0039957c = 0.196`, `DAT_0039955f = 50`.
All gameplay frame counters are expressed in 1/59.94 s units; at 50 Hz every real frame advances by 1.1988 units (time-based, not frame-based).

## 3. Fighter object *(draft)*

### 3.1 Allocation **[C]**
Two fighter objects live statically in `.data`: **P1 = 0x003dd980, P2 = 0x003fbb00** (stride 0x1e180). Pointer table `DAT_0041b310[2]` (`DAT_00419dd0` = the one human player's fighter, 0 with two or no humans, `DAT_00419dcc` = the computer's beside it, written by `FUN_001af6c8` [B03 0x1af708]; `DAT_00419dd4` = the incumbent, the player who holds the cabinet: the human on a one-player start (`FUN_001af6c8`), the versus winner (`FUN_0019e9e0` / `FUN_001ad178`); `FUN_001af6c8(side)` also sets the `+0x22c6` bytes, the human's 0 and the other 1, and `DAT_00419d15` / `0x419d16` / `0x419d18` = the computer's / the human's / the human's side, `DAT_00419d12` = 1 with two or no humans or in the modes 3, 0xb, 0xd, 0x15, 0x19, where the pointers are 0 (kept in mode 0xb)) [C code + capture].
`sc3_fighter_spawn` (0x1d6280) `(player, charId, costume, priorityBase, weapon)` creates two scheduler tasks named `"%dP_1ST"` (update, `0x1d72b0`, init `0x1d7e88`, exit `0x1d7ef8`)
and `"%dP_2ND"` (hit-reaction pass, `0x1dacc0`), both with `task+0x4c = vtable 0x4b1790`, `task+0x50 = player`, `task+0x54 = fighter`.
Per-frame pipeline of `1ST` (`0x1d72b0`): pad read -> AI/commands -> `0x1e0598/0x1e28e8` -> the landing (flag 0x15 cleared on a touching probe, `06` 8.0.3) -> flag-diff snapshot -> movement/collision (`0x1e4b38`, then `0x1e6490 0x1e7188 0x1e4090`: guard mode, hit knockback (`06` 8.0.1), integration) -> `0x1e8910` (the stun gauge, `09` 3.1; with the training option 0x4b `0x1d49e8` instead) -> `0x1daac0` (hit/guard resolution input) -> `0x1df448` (motion update).

### 3.2 Field map (offsets from fighter base) **[C unless noted]**

| offset | type | meaning |
|---|---|---|
| +0x08 + ch*0x408 | motion channel (ch = 0,1), size 0x408 | `+0x0a` s16 current motion id, `+0x0c` frame/int, `+0x14/+0x18` float frame / length, `+0x10/+0x1c` speed, `+0x26`, `+0x2e` state, `+0x50`, `+0x54` ... (see 5.3) |
| +0x410 | motion player sub-struct (ptr compared with NULL for "no fighter") | `+0x412` s16 move id; `+0x420` float length; `+0x430` float current frame |
| +0xb90 / +0xb94 / +0xb98 | int / ptr / ptr | bone-matrix triple buffer: index of the current array, current array (bone i at +0x80 + 0x40 i), previous frame's array (`formats/model.md` 5.6) |
| +0xbc0 | struct | spring-physics context (`sc3_collision_pass`); +0xc40 = the wind vector of this fighter (context + 0x80, written by `WindRoot`) |
| +0x1180 | struct | pose object of the bone table (FUN_001c4a48): per slot `+0x10 i` the rest translation; +0x3c0 (= fighter + 0x1540) `x(slot 1) / 0.13`, **+0x3c4 (= fighter + 0x1544) the weapon scale** `x(slot 13, momo_r) / 0.16` that FUN_001c73a8 applies to bones 21..29 (Setsuka 1.0476, Raphael 1.03), +0x4e0 + 0x10 k per-slot scale vectors (1, 1, 1) [C, emulator] |
| +0x2391 | u8 | status flag 0x21 (flag array +0x2370): attack inside its active window; its rising edge starts the attack's wind gust (`formats/model.md` 5.6) |
| +0x3b68 | int | **attack class** 1..4 set by `sc3_motion_start` from the attack record (3 = no weapon hit zone; 2 = weapon attack with `rec+0x4e & 0xbfff` >= 0x10; 1 = other weapon attacks; 4 = kind 0x10 thrust with group-0 yaw 0, \|pitch\| < 20), overridden by the motion command `SET_ATTACK_CLASS` (20); class 2 gives the attack's wind gust the vertical preset [C] |
| +0x3ac0 .. +0x3af8 | int / f32 | hit knockback (`06` 8.0.1): `+0x3ac0 / +0x3ac4` frame counters, `+0x3ad8` kind 1..3, `+0x3adc` the impulse index kept, `+0x3ae0 / +0x3ae8` the push added to x / z by the integration, `+0x3af0 / +0x3af4 / +0x3af8` its speed, decay and cap factors |
| +0x4274 | ptr | character motion table (KH11 chunk 0), see 5.1 |
| +0x4388 | u32 | frame counter of the fighter task (the capture tools' sync word) |
| +0x43d4 | f32 | facing (turns) = `atan2(Z.x, Z.z)` of the root slot matrix (P1 capture); added to the attack gust direction; set by the start placements FUN_001e3738 (`06` section 2.3) [C] |
| +0x4420 / +0x4450 | vec4 | +0x4420 = root position (x, floor y, z; P1 capture: y = -0.008 on stage 0358), +0x4450 = the body point (same x, z when standing, y about 1.1) that the wind root samples for this fighter (previous frame's value when the root runs); both set to the start position by FUN_001e3670 (`06` section 2.3) [C] |
| +0x2350 / +0x2354 | f32 | screen anchor of the player's status text (140 / 500, 16 px; `06` section 2.2) [C] |
| +0x54d0 + 0x4000 * (+0xb90) | mat4[] | the matrix arrays themselves: slot k at +0x40 k, bone i = slot i + 2 (the two slots before bone 0 = the root blocks); FUN_001e8190 / FUN_001bc8e8 index slots, the physics bones; each array is 0x4000 bytes, 256 slots, and the large skeletons use slots past 127 (Astaroth up to 0x90, Siegfried 0xad, Amy 0xbc) [C data]; the slots past a skeleton hold stale matrices; some helper bones the game collapses in the array: Siegfried's (id 7) `SIRI_r01__SHIT` / `SIRI_l01__SHIT` (slots 152 / 154) hold zero rows, Amy's (id 48) `hit08` .. `hit10__SHIT` the EE's largest float 0x7f7fffff in every row (no mesh hangs on them) [C capture, the saved states of `formats/motion-commands.md` 5 "The strong hit's light"] |
| +0x22c0 | s8 | player slot (0/1) |
| +0x22c1 | s8 | slot+1 |
| +0x22c2 | s8 | pad index |
| +0x22c4/+0x22c6/+0x22c7 | s8 | flags: demo etc. [L]; `+0x22c6` = 0 a human player, 1 the computer (`FUN_001af6c8`; the Legend capture `legend_rules1.json`: player 0, computer 1) [C] |
| +0x22cc | ptr | opponent fighter |
| +0x22d8 | u32 | pad HOLD word (internal pad bits, 3.3) |
| +0x22dc | u32 | pad PRESSED edge |
| +0x22e4 | u32 | pad RELEASED edge |
| +0x22e8 / +0x22ec | u32 | decoded button bits (A=1,B=2,K=4,G=8) hold / pressed: a computer's from `sc3_pad_to_buttons` 0x1d7ff8 (Start = 0x10), a player's from `sc3_pad_remap_buttons` 0x1fda98 with the raw Start and direction bits 0xbc00 beside them (7.1) |
| +0x22f0 / +0x22f8 | u32 | direction (numpad 0..9) of hold / raw direction nibble |
| +0x2300 .. +0x2314 | u32 | direction nibble / numpad dir of pressed, previous, and 16-bit direction masks (`0x4c4a58`) |
| +0x2318 | u32 | controller type: the CPU input step's switch (3.3); 1 human pad, 2 the AI (the attract demo too), 0x41 the demo input |
| +0x2320 | s16 | **fighter id** (character id passed to `sc3_fighter_spawn` 0x1d6280; tested everywhere as `== 0x25`, `== 0x2a`, ... - NOT an action state; the earlier "188 uses" are comparisons with fighter ids) [C, corrected] |
| +0x2322 | s16 | resource fighter id (the id used to load the package: B03 `FUN_001d5fa8` writes the fighter's own id into it and `+0x2324`, remapping only `+0x2324` for 0x28 / 0x29 / 0x2a; the KH11 lookup `sc3_motion_slot` 0x1d5f38 maps 0x26-0x2a to base ids, so Abyss and Night Terror hold their own ids here [C code; C capture: `nt_ring_vm2.json`, Night Terror's `+0x2320` .. `+0x2326` all 0x27, corrected 2026-12-07]); +0x235a = weapon id (spawn param 5) [C, corrected] |
| +0x2358 | u8 | opponent index (1-slot) |
| +0x2370 + i | u8[0x56] | **status flag array** set by `sc3_set_flag(fighter, idx, value, mode)` (0x1b3870); +0x241c = previous-frame copy, +0x2472 = delta (0 same, 1 set, 0xff cleared) |
| +0x2574 + 2*i | u16[0x2d] | **status value array** set by `sc3_set_value` (0x1b3cd8); +0x25ce = byte copy of low bytes; value 0x21 (+0x25b6) is Tira's mood (`05` 5.4 "Voice lines") |
| +0x25fc/+0x2634/+0x266c | f32[14] x3 | blend channels (value, weight, target) updated by `0x1b3d68/0x1b3da0` |
| +0x26ec | ptr | current move/attack descriptor |
| +0x3994..+0x39a4 | | character tables from KH11 chunk 6/7/8 |
| +0x39b4..+0x3a30 | | **life/gauge block** (3.4) |
| +0x3a68.. | | hit-reaction state (see `06` section 3) |
| +0x3b5c | ptr | current **attack data record** (0x58 bytes, see 5.2) |
| +0x3c14/+0x3c18 | u32 count / ptr | KH11 chunk 3 table (entries 0x34 bytes) |

Pad word bits (internal): `0x2000` up, `0x1000` down, `0x0800` back, `0x0400` forward, `0x0200` A, `0x0100` B, `0x0080` (alt K), `0x0040` G, `0x0020` K, `0x8000` start-ish.
Direction nibble (`(pad & 0x3c00) >> 10`) -> numpad via table `0x4c4a38` = {0,6,4,0,2,3,1,0,8,9,7,...}.

### 3.3 Pad pipeline **[C]**
Hardware -> per-slot 0x34-word records at `0x398a90` (hold, press, release, ?) -> `sc3_fighter_read_pad` (0x1d8080) copies them into the fighter (`+0x22d8..`) for human/demo controllers; for CPU fighters the AI VM writes the pad via `sc3_set_fighter_pad` (0x251758)
which computes edges: `press = (new ^ old) & new`, `release = (new ^ old) & old` and keeps a one-frame history per slot at `0x452d40 + slot*0xd0`. Button remap tables: `0x42f518` / `0x42f548`, per-player config `0x55bd30`.

**The CPU input step** **[C code, B03 addresses in brackets]**. The bout's tick FUN_001ddc78 (B03 0x1ddc58), outside the
fighters' tasks, calls FUN_00237ee8 (B03 0x237a00) for each fighter whose byte `+0x238e` is set, unless `DAT_00419d02` is 2.
FUN_00237ee8 is a 68-byte wrapper: it computes the slot's history `0x452d40 + slot x 0xd0` and calls the dispatcher
FUN_00237f30 (B03 0x237a48; the `jal` at B03 0x237a30) with (history, fighter). The dispatcher switches on `+0x2318`:

| `+0x2318` | input |
|---|---|
| 0, 1, 3, 0x2a, 0x2d | none (a human's pad was read by the 1ST task, `sc3_fighter_read_pad`) |
| 2, 0x2e..0x40 | the AI: FUN_00231b38 -> `sc3_ai_think` (0x22e1c8) and the command VM (`sc3_ai_step`, section 1) |
| 4 | a copy of the opponent's pad words `+0x22d8 / +0x22dc / +0x22e8 / +0x22ec` |
| 0x41 | the demo input FUN_001a44d0 |
| others (5..0x2c, 0x42..0x66) | the training dummies: `FUN_002370a8`, a virtual call on the side's dummy object (1.14); the arcade writes only 5 and 0x60 of them |

Every AI pad goes through `sc3_set_fighter_pad`. Besides `sc3_ai_apply_pad` (the INPUT tokens) about 60 tactic functions call it
directly, so a replacement of the AI's pads belongs in front of the dispatcher, not in `sc3_ai_apply_pad`. The attract bouts
run type 2 on both sides (`motion_world2` / `motion_world4`); `+0x238e` is 0 on part of the frames (then no one writes the pad
and the words keep their values). The AI's other effects on the bout: `06` section 9, item 6.

### 3.4 Life/gauge block (fighter+0x39b4..0x3a30) *(draft)* **[L]**
+0x3a0c float **life** (max 240.0 = 0x43700000; `life/240` is used everywhere as the life fraction), +0x3a10 float life reset value, +0x3a14 float KO threshold (life below it = KO),
+0x3a18 float "displayed/recoverable" life bar, +0x3a04 float damage scale (VIT / difficulty), +0x3a1c u32 bitmask of HUD events (0 at each frame's head, 05 4.4),
+0x3a20/+0x3a24/+0x3a28/+0x3a2c/+0x3a30 float pools used by the damage pass, +0x39c8 s16 rounds won, +0x39cc s16 rounds needed, +0x39d8 int round-result code, +0x3a5c combo/juggle counter, +0x3a68 hit strength class (0..8), +0x3a70 float damage ratio.

## 4. Where the data comes from (character package) *(draft)*

`sc3_fighter_spawn` fetches chunks of the loaded character/common motion package through `sc3_container_chunk(pkg, i)` (0x1a5c20; `u32 count; u32 off[]`):
chunk 1 -> sound/FX refs, **chunk 3 -> table (count + 0x34-byte entries) at fighter+0x3c14/0x3c18**, chunk 6 -> 24-byte header + pointers at +0x3994.., chunk 7/8 -> +0x39a0/+0x39a4, chunk 9 -> weapon data.
The package is the KH11 container of `root.olk` a5 (see section 5): in file a5/0000 (common set) chunk 7 = `CmdFDash`.. names (118 common commands), chunk 8 = their Shift-JIS descriptions, chunk 6 = command-descriptor table.

## 5. KH11 motion table as consumed by the engine *(draft)*

### 5.1 Chunk 0 header (0x28 bytes) **[C]**
```
+0x00 'KH11'   +0x04 build date   +0x08 build time   +0x0c u32 ?
+0x10 u32 offset of the ATTACK-DATA array (records of 0x58 bytes)           (a5/0608: 0x2eb68)
+0x14 u32 offset of the u16 "defence data" array                              (a5/0608: 0x33290)
+0x18 4 x { u16 bank_base ; u16 bank_count }   -> motion id = bank<<12 | index
+0x28 motion records, 0x40 bytes each, record index = bank_base[bank] + (id & 0x7ff)
```
`motion record(id)` = `table + (bank_base[(id & 0xf000)>>12] + (id & 0x7ff)) * 0x40 + 0x28` (see `sc3_motion_record`, e.g. in 0x1b4710). Example a5/0608: banks base/count = 0/497, 497/568, 1065/1327, 2392/597 (2989 records).

### 5.2 Motion record (0x40 bytes) **[L; clip A id and +0x3c C]** (fields used by `sc3_motion_start` 0x1b4710)
The clip A id is the index of the clip in KH11 chunk 1 (the `clip_NNN` of the motions glb): 206 of the 207 distinct attack windows
of a5/0608 lie inside the frame count of the clip their record names (`a5_parse.kh11_clip_attacks`).
```
+0x00 clip A { s16 clipId; s16 first frame (0 = 0); s16 last frame (> 0: min with the clip's frames); s8 slot-weight profile;
               u8 flags (low nibble: root mode 1 / 2 / 3 -> layer +0xa0..+0xa8, 0x80: layer +0x14 := 1);
               f32 layer weight in percent (0 or 100); f32 speed in percent (100) }    16 bytes  -> pose layer 0 of the channel
+0x10 clip B {same}                                                                                      16 bytes  -> pose layer 1
+0x20 8 bytes  -> copied to channel+0x3f8
+0x28 8 bytes  -> copied to channel+0x400
+0x30 f32 channel speed in percent (>= 0: value / 100 to the channel speed ramp 0x1b55b8, set at once)
+0x34 s16 length in frames (-2 = take from clip)
+0x3c u32 attack-data index (0xffffffff none; bit 0x1000 = index into the u16 defence array instead of the 0x58 array)
```
The two clips go to the channel's pose layers through FUN_001b5908 [C code]: clip, first / last frame and speed, the start frame
`first + t0 x speed` (t0 = the time argument of `sc3_motion_start`), and the layer weight: FUN_001b5c28 sets the per-slot weights of
slots 1..23 to `profile[k] / 100 x w` (profile table 0x423378, 0x5c bytes = 23 percentages per profile; for w > 1 the profile is
lerped towards 1 by w - 1; values >= 0.99 become 1) and slots 24..32 to the layer's +0x38 when its flags +0x10 have bit 0x100, else 0.
The motion start does not cross-fade: it replaces the layers' clips at once and clears their weight ramps (`animation.md` 2.3).

Attack data record (0x58 bytes, `fighter+0x3b5c` after a hit-box motion starts): **fully decoded in `09-hit-resolution-and-stun.md` section 2** (hit-zone mask, 7 knock-back groups of 3 x s16 at `+0x08`,
attack flags `+0x32` (hit/guard height bits), kind `+0x34`, active window `+0x36/+0x38`, damage `+0x3a`, **stun frames `+0x3c..+0x46`**, reaction table index `+0x48/+0x4a`, hit-effect kind `+0x4c`, range `+0x54`).
The earlier reading "`+0x32` = hit type id" was wrong: it is a bit field (the values 0x1b, 0x41, ... tested by the AI sensors are bit combinations).

## 6. Motion script VM (the real "move bytecode") **[C]**

Every motion record (5.2) has a **script** at `table + rec[+0x38]` (`0xFFFFFFFF` = none; all 2989 records of a5/0608 have one; a5/0609-style "small" files have 11-22). Scripts run
(a) **every frame** of the motion (`sc3_motion_step` 0x1b41e0 runs the running motion's script once a tick; query 16 tells the first run apart), (b) once more when the motion starts
(`sc3_motion_start` 0x1b4710, channel +0x26 = 1) and when it ends (FUN_001b45d8, channel +0x28 = 1, query 84), (c) from other scripts via `CALL_SCRIPT`, and (d) for the scheduled
commands when their frame is reached (`0x1b3680` scans the 16-slot event queue at channel+0x19c and calls the command executor 0x174e18) [C code; corrected 2026-10-18: "once when
the motion starts"]. **This is where a move decides what happens next: attack cancels, follow-up presses,
sound/effect triggers, flag changes, transitions to the next motion.** `tools/ee_motionvm.py` disassembles all scripts (verified: 2989/2989 scripts of a5/0608 decode with zero invalid opcodes).

### 6.1 Machine (`sc3_mscript_run`, 0x1b71e8) **[C]**
* Byte code, **big-endian 16-bit immediates**; `op = byte & 0x7f`; **bit 7 = "push the result of this op onto the value stack"**. Jump targets are offsets **relative to the script start**.
* Value stack: ring buffer of u16 (`0x42424c`: `u16 fp, sp, mask; u32 buffer@0x424258`, 0x400 entries; push = `sp=(sp-1)&mask`); pops sign-extend (`lh`), so comparisons,
  shifts and divisions see s16 values (C truncating division); results are 32-bit until pushed. Native arguments are popped into the global buffer `0x424a58` (16 s16; entries past
  argc keep older values, which queries 37 / 52..55 / 145 read: they loop one entry past argc) [C asm]. `reg[0..255]` = per-player 16-bit registers at `0x423a40 + slot*0x200`
  (also readable by the engine through `0x1b6e68(fighter, i)`; cleared by `0x1b7108` at round start); variable ids >= 0x100 address frame-local slots `local[id-0x100]` (`fp`-relative).
* After a native call, if the abort flag `DAT_00424a78 != 0` (set by `ABORT*` ops or by natives that start a new motion, `0x1b7b28`) the script terminates immediately returning the native's result.

| op | mnemonic | semantics |
|---|---|---|
| 0, 0x2b-0x3c | NOP | |
| 1 | ENTER n | push fp; `sp-=n; fp=sp` (n local slots) |
| 2, 6 | RET | pop locals + fp, return 0 |
| 5 | RET_POP | return popped value |
| 7 / 8 | ABORT_POP / ABORT | set abort flag (stop all script levels), return popped value / 0 |
| 3, 4, 0x2a | JMP t | |
| 9, 0xb | PUSH imm16 (signed) | |
| 0xa | LOAD var | |
| 0xc..0x10 | + - * / % | `b op a` (a = top) |
| 0x11 / 0x16 | NEG / NOT | |
| 0x12 / 0x13 | POSTINC / POSTDEC var | result = old value |
| 0x14 0x15 0x17 0x18 | & \| << >> | |
| 0x19 | STORE var | `var = pop` |
| 0x1a..0x1e | += -= *= /= %= var | |
| 0x1f..0x24 | == != < <= > >= | (`b` second-from-top, `a` top: `b < a` for 0x21, `b <= a` 0x22, `b > a` 0x23, `b >= a` 0x24) |
| 0x25 | CALL native, argc | pops argc values into args[0..argc-1] (first pushed = args[0]), calls `table[native](fighter, argc, args)` |
| 0x26 | DUP (push last result) | |
| 0x27 | POP | |
| 0x28 / 0x29 | JZ t / JNZ t | pop condition |

### 6.2 Native function table (0x4239a8, 38 entries) **[C table, L semantics]**
| idx | function | meaning |
|---|---|---|
| 0, 1 | 0x18d130 | **QUERY** (args[0] = query id; returns value/bool): input history, state flags, distances, frame windows (6.3) |
| 2, 3 | 0x174e18 | **CMD**: engine command executor (args[0] = command id: sound/effect/camera/physics/hit-window commands, 6.4) |
| 4, 25 | 0x1b3730 | **SCHEDULE** `(frame, cmd, args..)`: put a command into the 16-slot event queue (slot = {s16 frame, s8 argc, s16 args[]}, stride 0x24, at channel+0x19c); fired by 0x1b3680 when `frame <= motion frame` |
| 5,6,7,8 | 0x1b3000/20/40/60 -> 0x1b2de8 | **NEXT_MOTION(id [,blend [,delay]])** for channel = this / 0 / 1 / other (argc 1..3); stores id (+0x5a), blend (+0x64), delay (+0x68) in the channel; applied at the end of the frame (0x1b4078 compares against channel frame) |
| 9 / 10 | 0x1b3b08 / 0x1b3b38 | SET_FLAG(i) / CLR_FLAG(i): `fighter.flag[i]=1/0` (setter 0x1b3870, `mode` = channel bit mask) |
| 12 | 0x1b3df8 | SET_BLEND(channel, value): float16-encoded blend target (0x1b3d68) |
| 13 | 0x1b3080 | **CALL_SCRIPT(motionId)**: run another motion's script inline (bank 3 = shared subroutine library, ids 0x3000+) |
| 21 | 0x1b30d8 | CALL_SCRIPT_TIMED (records the call time) |
| 14,15,16,17 | 0x1b34e8/10/38/60 -> 0x1b3458 | END_MOTION [frame] for this/ch0/ch1/other channel (posts marker 0xfffd = end) |
| 20 | 0x1b3d38 | **SET_VALUE(i, v)**: `fighter.u16[0x2574 + 2*i] = v` (0x1b3cd8) |
| 22 | 0x1b31c0 | COMMIT_TRANSITION: start the queued next motion if `fighter+0x39d8 == 0` (no hit-stun/round result pending) |
| 23 / 24 / 26 | 0x1b3350 / 0x1b3390 / 0x1b31a0 | latch / restore / clear the pending-transition block (+0x64..+0x7c) |
| 27-34 | 0x1b35a8.. -> 0x1b3588 | SET_REG(i, v): channel scratch `u16[0x54 + 2*i] = v` (this/ch0/ch1/other) |
| 35 | 0x1b6df0 | RANDOM: argc 1 -> uniform integer 0..args[0]; else raw RNG |
| 37 | 0x1b6dd8 | QUERY #8 shorthand (`query(8, args...)`): the most frequent native (frame-window / counter tests) |
| 11,18,19,36 | 0x1b6d80 | NOP (return 0) |

Time/argument encodings: frame-count arguments `< 0x6000` are literal; values `0x6000..0x7fff` are *time expressions* resolved by `0x1b57e8` (e.g. `0x7800+k` = current frame + k, `0x7600+k` = motion length + k, `0x7a00+k` = frames remaining + k).
Many fractional arguments are IEEE **half floats** (`s16 -> sign, 5-bit exp+0x70, 10-bit mantissa`), then `/100` or `/1000` (angles `/360`).

Natives 23 / 24 (0x1b3350 / 0x1b3390, not split by Ghidra) latch the running channel's pending block +0x64..+0x70 into +0x74..+0x7c and back; the restore writes +0x6c into
+0x7c again instead of restoring the blend (the game's code). Natives 5..8 pass the channel index (this = +0x425c, other = +0x4260), 14..17 / 27..34 the channel pointer
(+0x4254 / +0x4258 / fighter + 8 / fighter + 0x410) [C asm].

### 6.3 Query ids (native 0/1, `sc3_mscript_query` 0x18d130) **[C]** - complete table in `formats/motion-commands.md` section 4 (113 ids, `data/mscript_queries.csv`)
Summary of the frequently used ids (hex as in the first draft; the complete table uses decimal):
`0x06` OR of the pad-press bits over the last N history entries, `0x0b` `fighter.flag[args1]`, `0x1c` `opponent.flag[args1]`, `0x09` motion record word at +0x24, `0x14` distance window (`args[1..2]` in mm, 0x7fff = open) vs `fighter+0x3b30` (distance to opponent),
`0x1a` float window test on `+0x3a48/+0x3a4c`, `0x1f` word +0x1e of the current motion, `0x20` button test with history length (`pad & 0x22e8` bits A/B/K/G `0x1/0x2/0x4/0x8`; `0x8000/0x8001/0x8002` = any/none/...), `0x22/0x23` compare `fighter.u16[0x2574+2*i]` (own/opponent state value) with a constant,
`0x24/0x25` **direction/button pattern match** over `+0x22f0/+0x2304/+0x22f8/+0x230c/+0x2310/+0x2314` (pattern words: top nibble 0x1000 = direction held, 0x2000 = direction pressed, 0x3000 = 16-bit direction mask, 0x4000 = raw nibble mask; low 12 bits = numpad digit, 5 = any, 10 = nonzero),
`0x26..0x29` direction/button state tests, `0x2a` stance class of the opponent (`+0x3b4c`), `0x2b` `sc3_8578(fighter,args1,1)`, `0x52/0x53` direction changed this frame, `0x54` word +0x28 of the current motion, `0x55` `DAT_00423994`, `0x57` weapon-trail/body-part contact test (`0x1c9770`).
The **input history** is a 320-entry ring buffer at `fighter+0x2a94` (stride 0xc bytes, write index `+0x2a8c`; entry: pad bits at +0x2 ... `0x2a96`), so a script can ask "was A pressed N frames ago" - this is how human command inputs are recognised.
The frequency table of the query ids used by all 54 packages is `docs/data/mscript_usage.csv` (kind `query`); the semantic table is `docs/data/mscript_queries.csv`; ids >= 1000 select other query families.

### 6.4 Command executor (native 2/3 -> `sc3_cmd_exec`, 0x174e18) **[C]** - all 122 ids used by the scripts are specified in `formats/motion-commands.md` (`data/mscript_commands.csv`)
One 98 KB function (`switch` as a binary decision tree on `args[0]`, argc in `param_1`); the same function executes the *event-scene script* commands (a3 package `Sn...` functions) - it is shared.
Command ids seen in motion scripts by frequency: 2000 (sound `0x27b4b0`), 1006/1010/1014/1008 (spawn effects, `0x213868`), 2001, 14, 2015, 6016, 6022, 11, 16 (`0x227ae0` camera shake, up), 6, 13, 42, 62, 1007, 1019, 40, 1003, 1004, 1000, 24, 18, 28, 27 ...
Ids 1000-1999 = screen/effect objects, 2000-2999 = sound/voice, 3000+ channel state, 4000+ scene objects, 5000+/6000+ bone-attached emitters and particle systems; small ids (< 100) = fighter-state/physics/combat commands
(velocities, tracking, stun clock, damage release, throws, input consumption) - decoded, see the command document.

### 6.5 Motion channels, clip players and pose layers **[C code; C capture]**

Channel ch = fighter + 8 + 0x408 ch (`sc3_motion_start` 0x1b4710, `sc3_motion_step` 0x1b41e0, FUN_001b3f18 / FUN_001b4020 / FUN_001b5908, FUN_0037aa90): +0x00 index, +0x02 motion id,
+0x04 ticks, +0x08 frame, +0x0c previous frame, +0x10 length, +0x14 start time, +0x1a frame unchanged (ids >= 1000 are skipped then), +0x1c integer step of the last advance (query 8
tests every frame it passed), +0x1e same motion restarted (query 31), +0x20 frame at the last script run, +0x24 passed its end (query 9), +0x26 in the start script (query 16), +0x28 in
the end script (query 84), +0x2c started this step, +0x30 speed (+0x34 target, +0x38 step, +0x3c approach factor, +0x40 frames: commands 24 / 25), +0x48 may advance, +0x4a root mode,
+0x4c recursion depth, +0x4e reference channel and +0x52 next motion (+0x54 / +0x56 / +0x58 alternatives under flags 0x39 / 0x22 / a strong hit, +0x5c blend, +0x60 delay: natives
5..8), +0x64..+0x70 the pending block (CALL_SCRIPT_TIMED, native 22), +0x74..+0x7c its latch, +0x84 the scripted reaction (command 43 on the opponent), +0x88 / +0x8c its two clip
players, +0x90.. a 32-entry history, +0x19c the event queue, +0x3e0..+0x3f8 the record's flag masks (+0x20 set / +0x28 clear of the record, applied at the start and restored at the
end, FUN_001b3b68 / FUN_001b3c50), +0x404 the frame-skip fraction.

**The flags' snapshot** [C machine code, B03 0x1b3c0c / 0x1b3c1c; C capture, 2026-12-23]: FUN_001b3b68 [B03 0x1b3ba8] is meant to keep all 64 status flags in the
channel's +0x3e0, but its loop stores each flag's `(s32)(flag << (i & 31))` over the last one instead of or-ing it in, so only flag 0x3f's is left: 0, or bits
31 .. 63 (`shake_slams1.json`: 0 on 12,491 of 12,616 channels, 0xffffffff80000000 on the other 125). FUN_001b3c50 [B03 0x1b3c90] at the motion's end so takes every flag
of the record's masks (+0x3e8 = set | clear, and what FUN_001b3aa0 added) **off**, whatever it was before, but for those of bits 31 .. 63 while flag 0x3f was on; and the ground
pass's test of the snapshot's bit 4 (FUN_001de698: a second x 0.7 of the inertia) never holds. Port: `MotionVM.apply_record_flags`, `SNAPSHOT_FLAG`
[corrected 2026-12-23: the port kept all 64].

A motion start replaces the clips of the channel's two clip players (fighter + 0x820 + 0xb0 p, p = 2 ch + 0 / 1; player 4 = an extra layer): +0x02 clip id (bank nibble << 12 | index),
+0x0a ended, +0x0c root mode, +0x0e weight profile, +0x10 weight (+0x18 frames, +0x1c step: command 2), +0x14 record flag 0x80, +0x16 channel, +0x20 frame, +0x24 clip frames,
+0x28 / +0x2c first / last, +0x30 span, +0x3c the frame the pose takes, +0x40 speed (+0x44..+0x50 ramp / approach: commands 21 / 22), +0x60 / +0x70 the root motion's previous
sample / delta, +0x92..+0xa8 a yaw ramp (command 41). Every frame each live player's clip and time go to the pose layer of the same number (fighter + 0x1940 + 0xb0 p, FUN_001decd8:
+0 pack of the bank (fighter +0x427c + 4 bank; banks 1..3 = a5/0000's pack in a bout [C capture]; bank 4 = a5/0003's, IVY COMMON MOTION, for every fighter (`sc3_fighter_spawn`: FUN_001e33c0(f, 4, chunk 1 of DAT_00429d88); Ivy's own moves play its clips 0x4000 .., `root-a5.md` 1) [C code + live, 2026-11-28; corrected: the port left it empty, so those moves had 0 frames]; a mirrored clip, bit 15 (sc3_motion_start's mirror argument: the throw victim's clip), reads slot 8 + its bank: slots 8 .. 12 hold the opponent's slots 0 .. 4 (its own pack, the common one three times, IVY COMMON MOTION) and 5 .. 7 / 13 .. 15 none, in all 10 tables read live from the attract's bouts (fighters 5, 6, 9, 21, 34 .. 37; slots 8 / 9 also every set of `motion_world1.json`) [C capture, 2026-11-28; corrected: "[L: a copy of the opponent's slots 0 / 1]"]; **their writer is the opponent's load** (`sc3_player_load_task_update` A10 0x1e28e8 / B03 0x1e28e0, state 3: once its model is in it sets its bank 0 (FUN_001e33c0(f, 0, chunk 1)) and copies its slots 0 .. 4 into the opponent's 8 .. 12 and its 16 .. 20 into the opponent's 24 .. 28, five words each, through the opponent pointer +0x22cc (one loop, the second word 0x40 bytes on: A10 0x1e326c / B03 0x1e2d84); slots 16 .. 31 (+0x42bc .. +0x42f8) are dead: no instruction of A10 or B03 but that copy loads or stores at +0x42bc .. +0x42ec (every load, store and addiu immediate in +0x42b8 .. +0x42f8 is that loop or a global address), the setter (B03 FUN_001e2ed8: `sw a2, 0x427c(a1 = f + 4 bank)`) writes slots 0 .. 4 only, and the table's two readers (FUN_001b5b40 / FUN_001b5bb8, the clip players' set-up) index it by the clip id's top nibble `(id & 0xf000) >> 10`, slots 0 .. 15, so the copy moves words nothing writes or reads [C code, 2026-11-28; corrected: "their purpose is not known"]; no other store reaches +0x429c .. +0x42ac, and the setter's 20 calls pass banks 0 .. 4 only) [C code, 2026-11-28; corrected: "the writer is not found"]; so slots 10 / 11 hold the opponent's banks 2 / 3 **at its load**: in a bout the common pack (`sc3_fighter_spawn` sets bank 2 from DAT_00429d84, which the select's exit puts back to the common container, B03 0x264a80 / 0x19b40c), and an a3 scene's later bank 3 (FUN_001e33c0(f, 3, chunk), the scene functions) leaves the opponent's slot 11 the common pack; the select (scene 0xb) never reaches state 3 (state 1 goes to 5, which waits there), so its previews' slots 8 .. 12 are not written, and no select clip is mirrored [C code + data, 2026-11-28; corrected: "[L]"]: of sc3_motion_start's 23 calls (11 functions) only FUN_001b5378's passes the mirror argument, the throw victim's start of DAT_005239d8, which only THROW_HOLD (command 26, FUN_001b51c0 from the command interpreter at A10 0x18b6a0) sets; FUN_001b5908's other two calls are START_SUB_CLIP (12) and the event motion 4020 (n | 0x3000); the previews run the common KH11 a5/0000 alone, whose 832 scripts call neither 26 nor 4020 / 4027 and give 12 only constant bank-1 clips (180 calls; `tools/test_kh11_cmds.py` `test_common_pack_starts_no_mirrored_clip`); the remake's pose read the select's or the scene's pack for the mirrored nibbles 10 / 11 while one was loaded (`FighterPose.bank_of`, corrected 2026-11-28, regression `test_bout.gd`); the 53 KH11 tables' clip ids use banks 0 .. 4 only), +4 clip index, +8 time, +0x10 slot mask, +0x18 slot weights (FUN_001b5c28: 17
weight profiles at 0x423378), +0x94 / +0x98 yaw offsets (commands 29 / 41), +0xa0..+0xa8 the root axis scales of the root mode (1 none, 2 y, 3 x z, else all)). The channel's frame
advances by speed x the fighter's speed scale +0x3a38 (FUN_001e6d10: in battle phase 2 the stance class slows it, table 0x426bb8); a player's frame by its speed x the channel
speed (FUN_0037aec8). Passing the length clamps, sets +0x24 and steps the channel again (16 deep at most, then channel 0 restarts motion 0 and channel 1 ends).

**Root motion** (FUN_001df050): the root slot's sample of each live layer (scaled by the axis mask, +0x4348 and +0x434c[channel], weighted by the product of (1 - w) of the layers
above) moves the fighter's x z by its change since the last frame, turned by the facing. The pose keeps only the root's height: the captures show the root slot's world matrix at
(position.x, position.y + height, position.z) with the facing's rotation in every frame (40 samples, 2 fighters) [C capture].

**Pose blend** (command 14, `WEAPON_TRAIL` in the first reading): FUN_001e3dc8 sets 32 slot weights +0x2018 to 1 with mask +0x2098 and a fade step 1 / length (+0x433c), FUN_001e3e58
fades them a frame; at the end of the leg pass in the world step's ground pass FUN_001c73a8 moves every slot's world matrix toward last frame's (+0x20a0) by the weight (x / y rows lerped
and re-orthonormalised, origin lerped, FUN_00101938; the placement slot 0 slerps instead when its lerped axes vanish; `formats/animation.md` 2.3). The scripts issue it at their motion starts: it is the cross-fade of a motion change [C code].
The port (`PoseBlend.run`, `engine/pose_blend.gd`, at the end of the world step's ground pass) blends each masked slot with its own weight toward the previous frame's array
(`+0x20a0`); the viewer draws a degenerate slot with the frame's own axes (`PoseBlend.drawable`), since Godot keeps a node's zero scale for good (2026-11-26; before, a half turn of
the blend left Godot with a zero basis, and the bones below the root were blended twice).

### 6.6 The fighter's frame **[C code]**

`sc3_fighter_task_1st` (0x1d72b0) per fighter: the weight share and the last value 0xa that was not 0 (DAT_00523a30[side], B03 0x1d7288: the damage ratio's row, `06` 8.0.9), the value snapshot, the side / bearing flags (FUN_001e3930 [B03 0x1e3448]: flags 0xa / 0x2f = the opponent more than a quarter turn off the facing / the relative bearing, left alone while the pause DAT_00419d00 is on; that word is a **halfword**, and the memory profile beside it is 1 in every running bout [C machine code]; FUN_0037bcb8), the reset of the hit counters (without flag 0xe or with flag 0xf: throw count `+0x3a60`, hit class `+0x3a68` and its maximum `+0x3a6c` = 1, combo `+0x3a5c` and hit count `+0x3a58` = 0; otherwise without flag 0x14 only `+0x3a60`; B03 0x1d7288, `MotionVM.hit_counters` [C code and capture, 2026-11-01]), flag 0x1e (the fighter takes input, below), the pad (a human or
inactive pad cleared; FUN_0037b748: the input matches unknown, the command budgets +1; an active fighter decodes its raw pad, `sc3_fighter_read_pad` 0x1d8080: NIBBLE_DIR /
TURN_DIR / DIR16 tables 0x4c4a38..0x4c4a58, 2 turn steps or 6 when backturned; and pushes the history, 0x1d84d0), the floor cache cleared, in P1's task the fighters' relation for
both (FUN_001d92c0: tracked point, distance +0x3b30, bearing +0x3b34, tracking turn FUN_001e3b40 at most 1/6 turn a frame), the flag deltas, channel 0 then channel 1 steps, the stun
clock, the blend channels, the speed scale +0x4348, the guard state, the movement (FUN_001e4090: the anchor's spin, `06` 8.0.1; x z += inertia x scale + script velocity, y clamped to -0.6..0.999 a tick, every sum rounded toward zero, `06` 8.0), then
the pose step (FUN_001df448: weight ramps, yaw ramps, root motion, the look flags 0x17 / 0x18, the pose). The AI writes the raw pad after the motion step (its own decoded words with
it, FUN_00231b38), so the next frame decodes what the frame before left [C capture: the decoded buttons match the previous frame's raw pad in 9,483 of 10,248 frame pairs, the rest are
the AI's own words]. The battle scene (`sc3_scene08_update_battle` 0x1a73b8, before the fighters' tasks [C capture: 9 vs 31 mismatches of value 2 the other way round]) settles the
attack (FUN_001b66d8) and updates the attack's phase (FUN_001b5ed0: value 2 = 1 / 2 / 3 before / in / after the active window, flags 0x21 / 0x23, the guard-impact windows
+0x3b82..+0x3bb8); `sc3_motion_start` runs the same update once on a new attack record (`06` 8.0). The hit pass (`%dP_2ND`), the collision response, the AI and the round logic are not part of the motion system.

**Flag 0x1e, the fighter takes input** (B03 0x1d7504 .. 0x1d7788) [C code + capture, 2026-12-11].  In the battle scene (`DAT_0041a708` [0x41ad08] = 8) by the memory profile
`DAT_00419d02`: in profile 1 by the battle phase `DAT_00419d28`: phase 1 (the intro) battle rule 0x4f on the fighter's side (console-only) in the phase's last 60 frames
(`DAT_00419d2c >= DAT_00419d30 - 0x3c`); phases 2 and 3 (the fight and the round-end hold) a fighter with no round result of its own (`+0x39d8` = 0), not over a ring-out void
(flag 0x32) and not below its K.O. line (`+0x3a0c < +0x3a14`), unless the round's result `DAT_00419d4a` is time up (4) or the draw (0xc); phase 5 the winner's side
(`DAT_00419d1a`) where a player plays it (`+0x22c6` = 0); phase 7 the side entering (`FUN_001a9c88` [B03 0x1a9cc8]: `DAT_0041a888`); the phases 0x16 / 0x17 / 0x19 (the a3 scenes) a player's
side past the phase's frame 2; no other phase.  In profile 2 (the battle load), once both fighters are in (`sc3_fighter_ready(f, 1)`): in Standard (mode 1) unless a boss
(Inferno, Abyss, Night Terror: `FUN_0022c5e8` [B03 0x22c100]) fights, in mode 0x14 while `DAT_00419d24` is 1, in every other mode.  The result lock `DAT_00419d4c` clears it in every case;
every other scene but 0x26 sets it.  So after a K.O. or a ring out the **winner keeps its pad through phase 3** (90 to 180 frames) and the loser has none; after a time up
neither has.  A fighter without the flag gets its pad cleared and pushes no history entry (7.1), unless the pause controller 0x419d54's state word is 4 (then it pushes an empty
one); its state 4 with `DAT_004556e8` set also takes a player's input away in phases 2 / 3.  The state is 4 only in mode 0x10, which the arcade never stores (`03` 2.4), so both
are dead in the arcade.  Checked against the game: the rule gives the captured `+0x238e` on every frame of the phases 0 / 1 / 2 / 3 / 5 of `ai_attract3.json`,
`ai_standard1.json` and `ai_training2.json` (27,980 fighter frames, 728 of them a winner's input in phase 3; the round result, the void flag and the life of the frame before,
since the 2ND task and the world step write them after the 1ST task); phase 7 of `ai_standard1.json` is consistent with it (P1's flag set for 240 frames, one entrance's
length; `DAT_0041a888` is not captured).  A player's winning side in phase 5 (2026-12-25, `work/captures/legend_skills_wins.json`, Legend battles P1 won): his flag is
set and the loser's clear on 6,033 of the 6,034 phase-5 frames read from the phase's frame 1 on; the other is a battle's last frame, polled between the flag's clear
and the winner's byte going back to -1 [C capture].  From the code only: the
a3 scenes' phases, rule 0x4f in phase 1, mode 0x14's load and the scenes other than 8.

**The input cleared at the round's end** (`FUN_001aba88` [B03 0x1abac8], from `sc3_phase3_round_end` [B03 0x1abba8] on phase 3's frame 0) [C code + capture, 2026-12-11].
For each fighter, when the round result `DAT_00419d4a` is time up (4), a double K.O. (0xa), a double ring out (0xb) or the draw (0xc), or the fighter has a result of
its own (`+0x39d8` != 0, the loser): flag 0x1e to 0 (`sc3_set_flag(f, 0x1e, 0, 4)`), the 120 command budgets `+0x299c` to 0 (`FUN_001d8548` [B03 0x1d8528]) and the
input history emptied (`FUN_001d8490` [B03 0x1d8470], 7.1: index, count and all 320 entries).  Those are the fighters that take no input in the hold, so their histories stand
still from here; emptied, the command matcher `FUN_001d8578` (7.2) finds nothing of the last inputs in them.  The winner of a K.O. or a ring out keeps its history, budgets and pad.
Captured (`work/captures/timeup_taps1.json`, `tools/pad_scenarios.json` `timeup_dash_repeat`: Rock vs Astaroth on stage 0, P1 taps forward two frames on, two off, into
the time up at fight frame 2398, result 4): on phase 3's frame 0 (phase time -1 -> 0) both fighters' history index and count are 0 and every budget 1 (0, then the
frame's increment), while P1 is still in its dash 0x38; the dash ends at phase time 5 (the stand record 0), the time-up stand 0x1010 follows at 6 and holds to phase 5;
no second dash.  `motion_byte0_1.json` (both neutral to the time up) clears on the same frame; in `motion_world1.json`'s K.O.s the loser's history is empty from phase 3's
start and the winner's grows through the hold (its pad kept) until its reset at phase 5's frame 0 (below).  Without the clear the port found the frozen
forward-neutral-forward again: P1 dashed again where the game's dash ended (0.9 m off in the hold; a forward tapped into a drawn time up dashed every 31 frames).
After the clear `FUN_001e5cd8` [B03 0x1e57f0] runs on P1, then P2 [C code, both builds]: a fighter with a result of its own (`+0x39d8` != 0) calls `FUN_002dfd28` on the HUD
object `DAT_00422d64` [B03], an empty function in A10 and B03; a rung-out one (`+0x39d8` = 3; Night Terror's ring out is 8 and flies back, 06 section 2) has its life bar
`+0x3a18` set to 0 and, while the HUD flag `DAT_00419818` [B03] is set, bit 0 of its HUD bits `+0x3a1c` (05 4.4 "The life bar": the feed breaks the rest of the bar off
as a jolting chip).  Captured [C]: the bar is 0 from phase 3's frame 0 in `motion_pads3.json` set 0 (42.8 -> 0), `motion_attract1.json` and `motion_attract3.json` set 15
(240 -> 0); all of them attract bouts, whose HUD is off, and with the HUD on in a Legend battle won by a ring out (2026-12-25, `work/captures/legend_ring_words.json`):
the bar 240 -> 0 and the bit set on phase 3's frame 0, the bit gone on frame 1.  Ported: `RoundFlow.ring_out_bars`
(2026-12-12; before, the port left the bar where it stood): a free run of `motion_pads3.json` set 0 from fight frame 640 (`SC3_FREE=0 SC3_FREE_FROM=640
SC3_FREE_DIFF=804`) holds the game's `+0x3a18` / `+0x3a1c` on phase 3's frame 0 (without the port: 42.8 for the game's 0).  Phase 3's frame 0 also copies `DAT_0041a640` / `0x41a648` -> `0x41a650` / `0x41a658`, the midpoint that the later rounds stand
around (`06` 2.3 "The kept midpoint"; ported 2026-12-23), and calls `FUN_001995d0(0x419754, 6)` and `FUN_00255658` [B03], which close the pause controller's
menus: the arcade opens none (`DAT_004550e8` stays 0), so there is nothing to port [C code].
The two clears have more callers [C code, B03 call graph]: the fighter's reset `FUN_001d6918` [B03 0x1d68f0] ends with both (`+0x299c`, then the history), so every round's
set-up (`FUN_001b13a8`, which also empties the history before it), the K.O. replay's start (`FUN_001e3d88` on both), phase 5's frame 0 and phase 0x1c's restart
(`FUN_001aa100`) start without the input before; a challenger's window (`FUN_001a8898` [B03 0x1a88d8], its frame 0) takes flag 0x1e and both clears from both fighters
(the port stops the bout's frame there instead, so nothing of it runs); `CONSUME_COMMAND` without an argument (`sc3_cmd_exec`) empties the history alone.
The remake: `RoundFlow.takes_input`, called by `Bout._step_fighters` for each fighter (`MotionVM.pad_frame`), `RoundFlow.input_clear` (`MotionVM.clear_budgets` /
`clear_history`) on phase 3's frame 0 and both clears at `FighterMotion.round_init`'s end (the reset); `tests/test_bout.gd` `_input_flag_test` / `_input_clear_test` / `_ko_input_test` / `_ko_taps_test` / `_timeup_taps_test`,
`tests/test_ai.gd` `_input_capture` (`SC3_AI_CAPTURE`), `tests/test_motion_vm.gd`'s free run from the time up (`SC3_FREE=0 SC3_FREE_FROM=2320` on `timeup_taps1.json`, floors
`FREE_FROM_FLOORS`: the motion ids equal through the whole hold).

### 6.7 Port and capture check **[C capture]**

`remake/engine/motion_vm.gd` (MotionVM) ports the machine, the natives, the channels, players and layers and the motion part of the 1ST task as written, on a byte model of the EE
memory (`remake/engine/ee_mem.gd`: the fighters at their B03 addresses 0x3dd380 / 0x3fb500, B03 data = A10 - 0x600); `motion_query.gd` all query ids (input matcher
FUN_001d8578 included), `motion_cmd.gd` the commands that change the motion state (the effect, sound, camera and hit commands go to a hook). `tools/motion_capture.py` reads both
fighters' motion state, the globals and the random generators every frame of an attract bout through PINE; `remake/tests/test_motion_vm.gd` loads frame k, steps both fighters
with frame k + 1's inputs and compares. Two captures (8,663 steps, 31 bouts of 14 fighters): on the steps without a hit or round event the channel 0 motion id differs in 1 of
5,146 and 1 of 3,321 steps, the script registers in 0 (P1) / 3 (P2) of 2.2 M words, the event queues in 2, the channels' frames in 3..6 per 1,000; the positions (root motion from the
clips' root tracks) within 1 mm in about 78 % of the steps (the rest: the hit pass's push and the inertia damping of FUN_001de698, which this VM-only step does not run; the world step is ported (`engine/world_step.gd`, `engine/ground_pass.gd`) and checked with `SC3_WORLD=1`). Not reproduced on their own:
flags 0x7 / 0x2a / 0x2f and values 0xd / 0x11 (collision, AI and hit pass; 0x2f was the port's own misread pause word, fixed 2026-12-23, above), the attack class after the window (the hit pass resets it). The look of FUN_001e50b8 (targets,
switches, flags 0x17 / 0x18; `formats/animation.md` 2.3) is ported: on `motion_attract3.json` P1's targets +0x44f0 / +0x44c0 match in all but 2 of 3,388 steps and flag
0x17 in all but 9; P2 reads P1's matrices of the same frame (P1's pose is evaluated in its own task before P2's), which the capture holds only partly (77 % of P2's steps
match). The loaded model's parts +0x3d90 / +0x3db4 / +0x3db8 (outside the captured ranges) are set to 1 by the check. The pose the layers give is checked separately
(`remake/tests/test_fighter_pose.gd`, `formats/animation.md` 2.3).

## 7. Human input recognition: history buffer and common command table **[C structure, L matcher details]**

### 7.1 Input history (`sc3_input_history_push` 0x1d84d0, called once per frame from the 1ST task) **[C]**
Ring buffer of 320 entries x 12 bytes at `fighter+0x2a94` (`+0x2a8c` = write index, `+0x2a90` = total frames pushed). Entry layout (copied from the decoded pad fields of 3.2/3.3):

| entry off | source field | meaning |
|---|---|---|
| +0 | `+0x22e8` | buttons held: A=1, B=2, K=4, G=8; a computer's Start 0x10; a player's raw bits 0xbc00 (below) |
| +2 | `+0x22ec` | buttons pressed this frame (edge) |
| +4 | `+0x2304` | **facing-relative direction held, "3D numpad"**: 8 = toward the opponent, 2 = away, 4/6 = side steps (left/right), 0 = neutral |
| +6 | `+0x230c` | 16-bit direction code of the held direction (`0x4c4a58` table: `0x4000 | digit`): used as a bit mask `&0x1 right, &0x2 left, &0x4 back, &0x8 forward` by the patterns below |
| +8 | `+0x22f0` | raw (screen-relative) numpad direction held |
| +10 | `+0x22f8` | raw direction nibble (bit0 0x400 right, bit1 0x800 left, bit2 0x1000 down, bit3 0x2000 up; for the AI, always turned 2 steps, right is forward and left back) |

**Two decoders of the button word** [C code + capture, 2026-12-23]. `sc3_fighter_read_pad` picks by the control type `+0x2318`: the types 1, 4, 0x1e, 0x1f,
0x28, 0x29 and all above 99 (a player's) go through `sc3_pad_remap_buttons` (A10 0x1fda98, B03 0x1fd5b0), the rest through `sc3_pad_to_buttons` (A10 0x1d7ff8,
B03 0x1d7fd8).  The player's word keeps the raw word's Start and direction bits (mask 0xbc00) and adds the buttons by the port's 12 assignments
(B03 0x55b730; one default for both ports, which nothing changes in the arcade), the double and triple buttons among them (0x10 = A+B+K, 0x20 K, 0x400000 / 0x800000 A,
0x1000000 / 0x2000000 B); the computer's word holds nothing but A, B, K, G and Start 0x10.  So a pattern with an "all of" part sees a player's directions in the
history too.  All 322 pad states of the human's side of `ai_training3.json` give these words (the computer's decoder 243 of them); port: `MotionVM.player_buttons`, `pad_buttons`,
`decode_buttons` (`test_pad.gd`).  Before, the port decoded a player's word as a computer's.

The "3D numpad" is the screen numpad turned by 2 or 6 steps (90 / 270 deg) of the 8-neighbour ring `1,2,3,6,9,8,7,4` (table `0x4c4a48`) by the screen side byte `+0x22c7`: the arena is a 3D plane seen from the side, so the digit 8 of the move data is *toward the opponent*, which is screen right for the fighter on the left (byte 1, 2 steps) and screen left for the one on the right (byte 0, 6 steps).  The turn is a rotation, not a left / right mirror: up gives the side step 4 on the left and 6 on the right, so the same screen direction steps both fighters the same way into the picture.  While the fighter has its back to the opponent (`+0x237a`, or `+0x239f` under `+0x23a0`) the two turns trade.

**Who writes `+0x22c7`** [C code + capture, B03 `sc3_fighter_read_pad`, 2026-12-08].  A player (`+0x2318 < 2`) first takes the words of its port from the pad table (`0x398490 + 0xd0 x +0x22c2`: held, pressed, released, repeat; the port number is the side, `sc3_fighter_init_round`).  Then, unless `DAT_00523410[side]` is set (the fighter is within 0.3 m of the point it tracks, so the byte is kept), the byte becomes 1 when `FUN_001a6560()` returns the fighter's side, else 0.  `FUN_001a6560` returns `FUN_0022c5b0(P1, P2)`, or 0 when the heaviest sub-camera (`FUN_00136290(0x394040)`) is of type 2 / 3.  `FUN_0022c5b0(a, b)` is `(a.x - b.x)(eye.z - b.z) - (a.z - b.z)(eye.x - b.x) > 0` on the fighters' `+0x4450` / `+0x4458` and the view's eye (`DAT_00445230 + 0x10`, as the frame before left it): for (P1, P2) it is 0 while P1 is on the screen's left.  So a player's directions follow the screen when the fighters trade sides.  The other control types write `FUN_0022c5b0(+0x22cc, self)` into the byte and always turn 2 steps, so the AI's pad words are relative to its opponent.

Checked against the game [C capture]: the byte of the attract's computer fighters equals the formula on all 4090 fighter frames of the phases 2 and 3 (`camera_director2.json`) and on all 7614 of `camera_director3.json` / `camera_director4.json`; a player's byte obeys "kept when the latch was set on the frame before, else the opposite of the computer's" on all 10643 consecutive fight frames of `ai_standard1.json`, `ai_training1.json` and `ai_training2.json` (the last with two side changes and 8 latched frames; the pad is read before the tick's relation step writes the latch).  Those three hold no camera, so the player branch's use of the formula rests on the code.

**A fighter with a neutral pad does not turn after its opponent** [C capture, 2026-12-22, `motion_circle1.json`: the scenario `circle` of `tools/pad_scenarios.json`]: Mitsurugi walks almost one and a half times round another Mitsurugi, whose pad stays neutral for 380 frames; the idle one's facing `+0x43d4` keeps its value (-0.125 turns) all the way, its back to the opponent included, and it turns only once the computer's pads drive it again.  The port does the same (the viewer's `--pad=up --pad-frames=300`).

The remake: `MotionVM.read_pad` / `screen_order`, the eye from `Bout.player_pads` (the viewer: its camera of the frame before; the free and player-watch camera types are not tracked).  `Bout.player_pads` gives the sides the keys drive the control type 1; without it a bare `Bout` keeps every fighter at type 2, relative to the opponent.

### 7.2 Command definitions = KH11 common package chunk 6 (names chunk 7) **[C]**
`fighter+0x3994` = count (118), `+0x3998` = command table (8-byte entries `{u16 first_step, u16 n_steps, u16 C, u16 D}`; C/D are offsets into auxiliary arrays used by the AI/UI [H]), `+0x399c` = step array (8-byte steps `{s16 window_frames, s16 flags(=1), u16 patternA, u16 patternB}`).
Steps are stored **newest first**: step 0 must match the latest history entries within `window` frames, step k within its own larger window further back. Pattern word: `0` = no condition; `0x1000|d` direction held (entry +4) equals `d` (5 = any, 10 = non-zero, 0 = neutral);
`0x2000|d` raw direction (entry +8); `0x3000|m` / `0x4000|m` bit mask against entry +6 / +10; `0x8000` buttons none, `0x8001` any, `0x8002` always; other values: `(p>>8)&0xf` = buttons that must all be held, `p&0xf` = at least one of these held (entry +0).
Both patterns of a step must hold. `sc3_input_command_match(fighter, cmd, mode)` (0x1d8578; query id 0x2b) caches the result per command and frame in `fighter+0x2744+mode*0x78+cmd` (-1 = not evaluated), scanning the history backwards from the newest entry.
The 118 decoded definitions (`tools/ee_motionvm.py --commands a5/0000.bin`, `docs/data/common_input_commands.csv`) show the **tuning of the input system**: forward dash `CmdFDash` = neutral, forward, neutral, forward with windows 8/12/16/20 frames; back dash same with 2; step = neutral-dir-neutral (8/12/16);
fast variants `...Fast` (2-4 frames); 8-way run `CmdLv1..9Dash/Step`, side steps `CmdLvR/LDash/Step`; quarter circles `CmdN236` (8/10/10/10 f), `CmdHadou`, `CmdShoryu`, `CmdTatsumaki`; half circle `CmdLv412`; 360 `CmdScrew` (24 f per step); button buffers
`CmdBtnA10/A15/A20` (A pressed within 10/15/20 frames), `CmdBtnB15/B18/B20`, `CmdBtnK20`, `CmdBtnG15/G20`, `CmdBtnKG` (K+G within 20 f); level commands `CmdLevelF8/F10/F12/F15` (forward held <= N f); and joke/easter-egg sequences (`CmdNAMCO`, `CmdEmeraldia`, 50 frames per step).
Per-character move inputs are **not** in these tables: each character's motions query the history directly with `QUERY 0x24/0x25/0x20/0x2b` patterns inside their motion scripts (6.3).

## 8. Addenda and corrections
* **AI-script jumps address the flat section-0 dword array**, not only the current record: 3,586 of 3,600 jump targets land on an instruction boundary inside the same record; ~500 (`*_COMBO`, `*_RAND`, `crh*` trampolines such as `cmd_01_crh6A: OP3 +1614`) land inside *other* records (shared tails). `tools/ee_movevm.py --selftest <a1 dir>` verifies all 8386 records: 0 unknown tokens except 6 malformed records (an operand is missing: five `..BG` throw commands of file 240 and one `GOTO` of file 208, 1.7) and offset-0 jumps (target = the operand itself: logged as `ERROR COMMAND` and skipped = fall-through).
* `ATB` header dwords: `0x20003` (combo/"yarare" flag set) and for records with a follow-up press `0x20001, 0x20003`; their meaning is only visible in the debug string `ATB:combo=%x yarare=%x` (`yarare` = hit-reaction (やられ) class).
* Fighter id (`fighter+0x2320`; `+0x2322` = resource id) is the `fighter_id` of `docs/data/characters.csv` (1 Mitsurugi, 2 Seong Mi-na, 3 Taki, 4 Maxi, 5 Voldo, 6 Sophitia, 7 Siegfried, 8 Rock, 9 Hwang, 0xb Ivy, 0xc Kilik, 0xd Xianghua, 0xe Lizardman, 0xf Yoshimitsu, 0x11 Nightmare, 0x12 Astaroth, 0x14 Cervantes, 0x15 Raphael, 0x16 Talim, 0x17 Cassandra, 0x1a Yun-seong, 0x1e Li Long, 0x22 Setsuka, 0x23 Tira, 0x24 Zasalamel, 0x25 Olcadan, 0x26 Abyss, 0x27 Night Terror, 0x30 Amy); ids 0x26-0x2a map through `0x1d5f38` to base ids (0x24, 0x11, 0x54, 0x46, 0x17) for resource lookup.
* Resource pools of a battle (memory layout `0x1a4ec8`): `MODE DATA`, `COMMON MOTION`, `HITBONE` (0x14800 bytes per fighter), `MODEL` (0x232000), `MOTION` (0x32f000), `EFFECT`, `STAGE` - all carved out of the big heap `DAT_00422384`.
* Closed since the first draft: the query ids and command ids (6.3, 6.4), the chunk 3 reaction table (`09` section 7: 903 entries of a u32 header + 6 slots x 4 hit sides of motion ids) and the attack record (`09` section 2).
* Open: KH11 record fields `+0x20/+0x28` (8 + 8 bytes copied into the channel), collision shape data, naming of the status flags (`data/mscript_flags.csv`) and of the particle commands.
