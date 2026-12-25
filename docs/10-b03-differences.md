# 10 - Build B03 (DVD) vs A10 (dongle): what a remake must take from B03

Evidence tags: **[C]** confirmed (read in the code/data), **[L]** likely, **[H]** hypothesis.

**Source of the B03 code.** `SC3AC10.BIN` is decrypted offline by `tools/sc3ac_crypt.py` (the loader's own 16-bit stream obfuscation, constants in `SC3LOAD`; `01` section 6.2) - no emulator is needed any more.

**Decision.** The remake follows **B03** (build `SC3100-1-NA-DVD0-B03`, file stamp 2006-04-06): it is the build the emulator runs from the DVD, the DVD data (`root.olk`) is stamped
the same day and is newer than A10 (2006-03-22), and every difference found is a removal or a fix. All logic documented in docs 03-09 was reverse-engineered on A10; this document lists
**everything that deviates in B03**. Method and layout: `02-executable-analysis.md` sections 6.6-6.7; map: `data/b03_function_map.csv`, `data/ee_symbols_b03.csv`; tools `tools/fn_align.py`, `tools/pine_dump.py`.

## 1. Coverage of the comparison [C]

* The B03 image used here is the **statically decrypted `SC3AC10.BIN`** (`tools/sc3ac_crypt.py`, `01` section 6.2), i.e. the pristine initial state like A10 - not a running dump. It is byte-identical in `.text` to the live RAM.
* 9,048 of 9,051 A10 functions are paired with a B03 function (both function lists were completed with 4 entry points that auto-analysis misses because the game reaches them through run-time-relocated tables:
  `0x107700`, `0x1078b8`, `0x1078f0`, A10 `0x227780` = B03 `0x227298`). **9,034 pairs are identical in shape and size, with identical branch offsets** (no control-flow difference at all) and identical immediates except
  address constants shifted by the layout (data/bss -0x600, code -0x5c0 after ~`0x19b31c`). The 31 `jal`/`j` targets that do not follow the map are the stats counter (section 3) and tail jumps to non-function labels (same shift).
* 14 pairs differ in code (section 2/3); 3 A10 functions have no B03 counterpart (`sc3_patch_byte`, the stats counter `0x26c110` - rewritten as `0x26bb20` - and a task wrapper `0x273488`). The ~185 KB of `.text`
  that lies between functions (jump tables, padding, code Ghidra did not split) was compared as well: identical in shape except 8 epilogue fragments of the changed functions.
* **Static data (cold, both sides initial)**: of 352,634 words of `.data`, 333,690 are identical, 15,171 are pointers relocated by the layout, and **only 2 words differ: the build-date string `Mar 22 2006` -> `Apr  6 2006`
  (`0x4db3b8`)**. Every tuning table, move-id list, AI parameter, text and operator-menu record is bit-identical (earlier live-dump comparisons also showed run-time state, now excluded).

## 2. Gameplay differences - implement these [C for the code, L for the names]

| # | A10 | B03 (remake rule) | Where |
|---|---|---|---|
| G1 | The landing handler of `sc3_fighter_task_1st` runs whenever the airborne flag (status flag 0x15, `+0x2385`) is set, the vertical velocity sum `+0x4484 + +0x4474 <= 0` and one of the ground pass's probes of the list `0x429ac8` touches (slots 5, 1, 0x15, 0x11; `06` 8.0.3): snap height `+0x4424 := +0x4374` (ground), clear flags 0x12 and 0x15, call `0x1df360`. | **Additionally require status flag 0x32 (`+0x23a2`) != 1**: a fighter that is over a ring-out void triangle never lands. | `0x1d72b0` -> `0x1d7288` |
| G2 | The ground pass (`0x1de698`, `06` 8.0.3: height `+0x4424`, speeds `+0x4470/+0x4478`, then the leg pass `0x1c76a8(fighter+0x1180, +0xb94)`, `06` 8.0.6) always ends with the leg pass. | **Skip the leg pass (B03 `0x1c7680`) once status flag 0x33 (`+0x23a3`, ringed out) is set**: a rung-out fighter's legs, weapon slots and pose blend stay as the pose left them (no lift, lean, leg IK or blend) [C code; C capture for the blend, `motion_attract3.json`, and on the frame that sets the flag (the stage push's ground query, before the ground pass), `motion_world4.json` set 4 frame 1130; ported 2026-12-07, `GroundPass` with `PoseBlend` at the leg pass's end; corrected 2026-12-07: "the stage collision response ... a ringed-out fighter falls freely and is never pushed back onto the stage", a reading of the function's name]. | `0x1de698` -> `0x1de678` |
| G3 | `sc3_motion_step` has two character/move special cases: *Yun-seong* (fighter id `0x1a`) on the first frame (`record+0xc == 0`) of motion `0x116` calls `0x1e3dc8(fighter, 0)` (clear the 32-float time-warp table `+0x2018`, `+0x2098 = 0`, `+0x20a0 := +0xb98`); *Nightmare* (`0x11`) at motion `0x171` calls `sc3_set_value(fighter, 9, 0, 0xf)` (reset the reaction-state selector). | **Neither special case exists.** | `0x1b41e0` -> `0x1b4220` |
| G4 | `sc3_fighter_load_state_machine` applies the load-time **balance patches** (`sc3_patch_byte`, doc 06 section 7). | **No patch machinery** (state machine 2,740 -> 1,492 B). The DVD data already contains the intended values (the A10 patches match 0 of 35 sites on it). | `0x1e28e8` -> `0x1e28e0` |

Status flags involved (all in the array `fighter+0x2370+i`, set with `sc3_set_flag(fighter, idx, value, mode)`): **0x32** = the fighter's XZ position lies inside a surface-code `0xc` (void) triangle of the stage, above or
below it (set every frame by `sc3_stage_ground_query` `0x1bab80`, also initialised from bit 14 of the per-player battle-setup word in `0x1b1d30`); **0x33** = ringed out (below a void triangle's plane, or `y < -3.0`
in battle phase 3; `-> sc3_set_round_result(fighter, 3)`); **0x34** = standing in water (code 4). See `06-combat-logic.md` section 5.

Implementation sketch (engine-neutral):

```
update_fighter(f):
    ...
    over_void = stage.surface_code_at(f.x, f.z) == VOID          # flag 0x32 (any triangle of code 0xc under/over f)
    if f.airborne and f.vy_sum <= 0 and not over_void and f.move in LANDING_MOVES:
        land(f)                                                   # snap to ground, clear flags 0x12 / 0x15
    integrate_velocity(f)
    if not f.ringed_out:                                          # flag 0x33
        stage_collision_response(f)
```

## 3. Differences without gameplay effect (arcade operator / UI / engine) - no remake work

| Function (A10 -> B03) | Change | Relevance |
|---|---|---|
| `0x19d990 sc3_hud_credit_prompts` -> `0x19d998` (+36 B) | calls `sc3_format_join_prompt` (PRESS P1/P2 START) in a new case before `sc3_format_start_prompt`; otherwise the same prompts | arcade credit UI |
| `0x26c110` -> `0x26bb20` (stats counter, saturating at `0xffffff00`) and `0x26ff98` (stats list) | counter #5 is not incremented while the operator option **EVENT MODE** is on (`DAT_0055b765`, A10 `0x55bd65`, set in `sc3_settings_unpack`); the listing never shows row 5; event mode also routes the next scene (`0x1af988`: scene 5 instead of 1) and disables a flag in `0x29d0d8` | arcade operator statistics / event mode |
| `0x261a30` -> `0x261418` | a result-screen sub-state selects HUD variant 2 instead of 1 when `*(int*)(x + 0x39bc) > 0` | UI |
| `0x25dca8` -> `0x25d7c0` | one UI effect object (type `0x306`, scale `0x3fb33333`) is no longer spawned; the setup of the other is reordered | UI effect |
| `0x269f48` -> `0x269950` | also stores `8` into `param_1+0x23` when spawning a UI effect | UI effect |
| `0x19b278 sc3_scene02_update_setup` | `+0x74 = -1` written inline instead of by a helper; string pointers shifted | setup screen |
| `0x19b9e8` (attract demo, scene 0x0a) | stage index compared as `(x & 0xff) > 0x19` instead of the whole word | attract demo robustness |
| `0x272da0 sc3_cpudata_loader_task` and `0x273148` | an extra call `f(+0x68, +0x64, 0)` before the AI-data parse; a range call changed from `(addr, len, 0)` to `(addr, addr+len)` [L: data-cache flush/invalidate around in-place decompression - hardware only] | loader |
| `0x2fb0a8` -> `0x2faaf0` | round-result record tally (counters `+0x18/+0x1c/+0x20`, capped at 99): B03 counts result codes 10 and 11 (double KO / double ring-out) as draws (`+0x20`), A10 derived the draw from both fighters having `+0x39d8` set [L: arcade player records] | statistics |
| `0x30aaa8` -> `0x30a4e8` | an effect/sound call for id `0x7d6` gets arguments `(4, 6)` instead of `(3, 0x16)` | audio/effect parameter |
| `0x273488` (removed) | task wrapper (`sc3_task_create(.., 0x80, ..)`) | loader/UI |
| operator item flag, build date string | see section 1 | none |

## 4. What stays uncertain

1. ~~Where the removed G3 special cases went~~ **closed** [C data, 2026-12-25; corrected: "may have been moved into KH11 data [L], not checked"]: into the DVD's motion scripts, which the remake runs. Yun-seong's `0x116` (a5/0649) issues `POSE_BLEND 0` (command 14: the same `0x1e3dc8(fighter, 0)`) at the motion's start (query 16), and Nightmare's `0x171` (a5/0635) `SET_VALUE(9, 0)` (native 20) at its end (query 84).
2. Names "landing" / "airborne" (flag 0x15, `+0x2385`) and "collision response" (`0x1c7680`) are interpretations **[L]**; the guard conditions themselves are exact.
3. The data comparison covers the initial image only; values that either build computes at run time are covered by the code comparison.
4. ~~Nothing here was verified by playing the game~~ **closed**: B03 is what the emulator runs, and the port of its rules equals the captured fights to their ends (`08-remake-plan.md` 5.1), a fall over the edge among them (`stats_pads1.json` set 1: P2 rung out for 124 frames, no landing snap, no push-back) [C capture, 2026-12-25; corrected].
