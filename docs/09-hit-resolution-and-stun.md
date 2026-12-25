# 09 - Hit resolution, hit types, stun frames and reaction data (build A10)

Closes the "hit types / stun frames / reaction table" open item of `06-combat-logic.md` section 11 and `08-remake-plan.md` section 7.1.
Everything below was read from the decompilation of `sc3game_dec.bin` (load 0x00100000) and checked against the data of all 54 KH11
packages (5,792 attack records). Evidence tags: **[C]** confirmed (code + data), **[L]** likely (code read, friendly name inferred),
**[H]** hypothesis. Names of hit types are descriptive; the numbers and the code paths are exact.

## 1. Pipeline per frame and fighter

```
world step (0x1dccb0)  ->  sc3_collision_test (0x1b8d80)         contact masks per layer (fighter+0x3df0, count +0x3ffc)
1ST task  (0x1d72b0)   ->  0x1daac0 sc3_hit_class                 fighter+0x3a64 = hit-strength class of the DEFENDER state (section 4)
2ND task  (0x1dacc0)   ->  0x1da030 sc3_hit_resolve_contacts      fighter+0x3ac8 = hit type, per-contact spark codes (+0x3bc4..)
                       ->  switch(hit type)                       damage pool, stun, knock-back, reaction motion, state value 9, flags
                       ->  scripts of the reaction motion run     apply damage (cmd 36), count the stun down (cmd 18), leave the state
```
`0x1da030` is run first and decides *what* happened (type); `0x1dacc0` then *applies* it. Damage is **not** subtracted in one step: the
attacker's `damage` is stored in a pool (`+0x3a20/+0x3a24/+0x3a28`, section 5) and the reaction scripts release it with command 36
(`APPLY_DAMAGE_SELF`, percent of the pool) while they play; guard/impact types apply their share immediately (`0x1e59c8(f,100,1)`).
Battle rules (`DAT_0041a7f4 != 0`, the rule words `DAT_00465fd4`, `formats/stage-geometry.md` 6; the Legend skills and the lists of
table 0x4c8e68 set them) can force a type through `0x1d58f0`; they are the only source of types 2, 3, 0x10, 0x11 [C code; corrected
2026-11-22: called training / CPU-dummy options before].

## 2. Attack-data record (0x58 bytes, `KH11 chunk 0 + header.u32[+0x10] + 0x58 * index`) **[C]**

Referenced by motion record `+0x3c` (bit 0x1000 selects the u16 "defence data" array instead). Layout confirmed on all 5,792 non-empty records:

| off | type | meaning | data (all fighters) |
|---|---|---|---|
| 0x00 | u64 | **hit-zone mask**: bit set = collision shape of the attacker that can hit (matched with the contact masks, e.g. 0x100010, 0x25040) | |
| 0x08 + 6*g | 7 x {s16 speed, s16 yaw, s16 pitch} | **knock-back groups g = 0..6** (section 6); `speed/1000` x scale, `yaw/360`, `pitch/360` turns; `0x8000` = inherit group 0 | speeds 10..200, pitch -85/+85 = launch up/down |
| 0x32 | u16 | **attack flags**: bit0 hits standing, bit1 hits crouching, bit2 hits a downed fighter, bit3 blockable by standing guard, bit4 blockable by crouch guard, bit5 (0x20) and bit6 (0x40) special, bit7 (0x80) horizontal; 0x100 unblockable; `(f & 0x18) == 0x18` = throw-like; ids 0x1b,0x41,0x43.. are AI classes | 75 (1,870), 111 (1,194), 73 (1,136), 55 (751), 19 (209), 129 (161) |
| 0x34 | u16 | **hit height / kind**: 1, 2, 4, 8, 0x10 (+0x20/0x30 combos); the guard-impact pairing requires equal values | 4: 1,381; 1: 1,182; 2: 1,139; 16: 1,134; 8: 885 |
| 0x36 / 0x38 | s16 | active frame window start / end of the motion (999 = never) | median 20 / 23 |
| 0x3a | s16 | **base damage** on the 240 life scale | median 21, p90 38, max 140 |
| 0x3c | s16 | stun frames, *first set* #0: used by types 5 and 7 (heavy / down hit) | median 28 |
| 0x3e | s16 | stun frames #1: type 4/9 (normal hit); also the "special" variant of type 1 | median 30, p90 36, max 80 |
| 0x40 | s16 | stun frames #2: type 1 (**guard**, always the smallest of the three) | median 20, p90 26 |
| 0x42 / 0x44 / 0x46 | s16 | second set (same roles) used when the defender's hit class is >= 2 (section 4) | 28 / 30 / 20 (+0x44 up to 80 for launchers) |
| 0x48 / 0x4a | s16 | **reaction table index** (section 7) for hit class <= 1 / >= 2 | 0..902 |
| 0x4c | u16 | hit-effect kind -> `fighter+0x3a54` (0 none, 1, 2, 3, 7, 8, 9, 11) | 0 for 91 % |
| 0x4e | u16 | guard/level class (`&0xfff`, 1..0x57); used by the AI | |
| 0x50 / 0x52 | u16 | extra masks (bit patterns, e.g. 0x2c3b, 0xefff); [H] per-situation enable bits | |
| 0x54 | s16 | attack range in mm (a1 command field B) | median 2,625, max 9,999 |
| 0x56 | s16 | 0 | |

**Stun frames are literal frame counts in 1/59.94 s ticks** (section 3). A "plus frames" value for the remake is
`stun - attacker_remaining_frames`; the AI computes exactly this (`(int)(stun+0.5) - (attacker_recovery+1)` in `0x251bxx`).

## 3. Stun clock **[C]**

* On every hit the pass sets `fighter+0x3a48 = fighter+0x3a4c = stun` (float) and `fighter+0x3a50 = 0` (`0x1dacc0` tail, `iStack_80 != -1`).
* Each frame `0x1e9400` (called from the 1ST task) does: `if (stun > 0) { prev(+0x3a4c) = stun; stun = max(0, stun - elapsed(+0x3a50)); } elapsed = 0`.
* The reaction motion's script advances `elapsed` with **command 18** (`ADD_STUN_TIME`, `+0x3a50 += n * tick`) and polls the clock with
  **QUERY 0x1a** (`window test on +0x3a48/+0x3a4c`: stun still > 0, stun in [a,b), or the stun is exactly at a frame) to decide when to leave the reaction
  (typically `NEXT_MOTION(recover)` once the stun is over). Scripts can also *extend* the stun by adding negative elapsed time.
* While a fighter is stunned the engine also sets status flag 0x0e (`+0x237e`, "being comboed") for the combo counter (section 5) and blocks input.
* `fighter+0x3a58` counts the hits taken since the last neutral state (drives the spark size and the damage table); `fighter+0x3a5c` is the juggle/combo counter (max 10). The 1ST task restarts both (and `+0x3a60`, `+0x3a68` = 1, `+0x3a6c` = 1) every frame in which flag 0xe is off or flag 0xf is on (`07` 6.6); the 2ND task's hit reaction only raises them.

### 3.1 The stun level and its gauge (BEGIN_STUN) **[C code; the reading H]** (2026-10-31)

Not the hit-stun clock above. The stun level is the status value 0x13 (`+0x259a`); B03 addresses in brackets.

* **Sources.** FUN_001b1d30 [0x1b1d70] sets it from bits 6..8 of a state word -- not the battle start's: it is the K.O.
  replay's restore of a recorded frame's state word, called by the playback FUN_001b2500 alone (`06` 2 "The K.O. replay")
  [C code, corrected 2026-11-23], so it only puts back a level the fighter had; the motion scripts set the levels themselves:
  opcode 20 (set value) on value 19 in motions 0x8f / 0xa1 / 0xa2 of all 27 packages gives 1 / 2 / 3, and motion 0x90 the
  values 8 / 9 of battle rule 0x4b [C data, 2026-11-26; corrected: "no arcade code sets them"]. They are the Soul Charge
  [C capture, 2026-11-26, superseding the reading's L]: in the arcade's training (B03, CPU STAND, A + B + K, both channels'
  motions and value 19 polled through PINE every 1 .. 3 frames, `work/captures/train_charge2`) channel 1 runs motion 0x8f, whose
  script gives value 19 = 3 over its frames 0 .. 24, 2 over 25 .. 54 and 1 after (native 37's frame ranges); 80 frames in,
  BEGIN_STUN makes the level the state 4 and channel 1 ends. The capture's driver writes the pad's held and pressed words at
  each poll and the frames between read the hardware pad (0), so its "hold" is a press every 1 .. 3 frames: 4 frames after the
  state 4 such a press starts the attack 0x13b (then 0x13c / 0x13d), value 19 falls to 0 after 64 .. 128 frames, and the next
  press 70 .. 71 frames later charges again. The port equals all of it tick for tick (the steps 25 / 30 / 25, 0x13b 4 ticks
  after the state 4, the new charge 70 .. 73 ticks after value 0 on a press every 3 ticks); held without a new press, it keeps
  the state 4 for the gauge's 118 ticks and starts nothing (`remake/tests/test_soul_charge.gd`) [C capture + port; the pure
  hold is not capturable through PINE, L]. The window shots of that run (`work/captures/train_shots2`, 2026-11-26) show the effect light's
  tint on both fighters by level, 3 yellow-green, 2 green, 1 cyan, the state 4 blue-violet, as the port draws them (1014's colour
  codes 32 / 64 / 128 in 0x8f's script) [C visual]. (Corrected 2026-11-26: "the port's charge differs: steps 23 / 29 / 27, no 0x13b",
  a scratch run's sampling once per drawn frame of 4 ticks and the driver's re-presses.) the motion command 46
  `BEGIN_STUN` (FUN_001e8760 [0x1e8278], about 567 call sites in 27 packages) turns the levels 1 / 2 / 3 into the states 4 / 5 / 6
  and starts the gauge; any other level, and the ability reset FUN_001e8ac8 [0x1e85e0], make it 0. (FUN_001d49e8 [0x1d49c0],
  which battle rule 0x4b runs instead of the gauge step, works with the values 8 / 9 **[L]**.)
* **The gauge.** BEGIN_STUN writes the length in frames to `+0x26cc` (the counter), `+0x26c8` (the start) and `+0x26bc`, and sets
  `+0x3a84` = 1 and blend channel 8 to the share: levels 1 and 2: `int(share x 94.99999 + 24.999998)` with
  `share = (frame of the running motion - 25) / 55` (level 1 at most 1; level 2 unclamped), level 3: 24; any other level: -1
  (idle) with the ability reset, the hit level FUN_00210918 [0x210430] and `+0x3a84` = 0 (the gauge step below then divides the idle
  -1 by -1 and leaves `+0x3a84` = 1 each frame, after any BEGIN_STUN at another level **[C code, B03 decompile 2026-11-02]**; a fresh
  fighter has `+0x26c8` = 0 and the factor 0). Each frame FUN_001e8910 [0x1e8428]
  (the 1ST task, after the movement and before the hit class) counts `+0x26cc` down by the frame step DAT_00399570 (1.0 at
  60 Hz); `+0x26bc` follows it, and the expiry below is checked, except while an attack runs free (flag 0x238b on; 0x238c, 0x2393
  off; byte `+0x2493` >= 0), when both are skipped. `+0x3a84` = `+0x26bc` / `+0x26c8` (0 without a start, never below 0). When
  `+0x26bc` is above 0 and the counter has run out, the ability reset and the hit level end the state (value 0x13 = 0). While a battle
  rule is set and rule 0x4b is on for the fighter's side, FUN_001d49e8 runs instead (logged, not ported).
* **Uses [C code].** (1) FUN_001e8b30 [0x1e8648], at every motion start with an attack: the state 4 sets the attacker's hit
  level bonus `+0x3a7c` = 7, its count `+0x3a78` = 2 and the damage factor `+0x3a88` = 1.1 (the word 0x3f8ccccc, one ulp below the float nearest 1.1), the states 5 / 6 the same with 5, 1 and 1.1;
  `+0x3a74` and `+0x3a80` follow the attack's window counters `+0x3bb6 / +0x3bb8`: state 4 sets `+0x3a74` = (`+0x3bb6` > 0)
  and `+0x3a80` = (not `+0x3a74` and `+0x3bb8` > 0), state 5 the same with > 1, state 6 clears both; every other value resets
  them (`+0x3a74` 0, `+0x3a78` 1, `+0x3a7c` 0, `+0x3a88` 1.0; `+0x3a80` 0) [C code, 2026-11-26].
  (2) FUN_001e8c08 [0x1e8720], in the defender's damage ratio: its `+0x3a84` = x and its ability word's bits 0x8000 / 0x10000
  divide the damage by 1 + 0.4 x / 1 + 0.8 x (`06` 3.3). (3) While the level is 1..3, ability bit 0x80 adds 0.4 x the life scale
  to the life each frame (life display bit 0x40) and bit 0x100 takes 0.2 x (bit 0x10). (4) The hit class (FUN_001daac0, section 4):
  a level other than 0 is class 6 (the stance classes `+0x2588` 6 .. 8 give 8 first). (5) The aura effect FUN_00210a50 (`formats/motion-commands.md` 5), keyed by the level.
* **Reading [H].** The states 4..6 power up the fighter's own attacks (damage x 1.1, hit level +5 / +7), shield some abilities and
  show an aura: the charge motions 0x8f / 0xa1 / 0xa2 set the levels 1 .. 3 (with the aura's first part), their BEGIN_STUN
  turns them into the powered-up states (the aura's second part); the old reading "dizzy state" (KN_STUN) rests on the name
  alone. The bouts' captures never run it (the stun level is 0 and the gauge idle in every frame of `motion_world2` /
  `world4` / `pads1`); a training Soul Charge does (`aura_training1.json`, levels 1 .. 4, `formats/motion-commands.md` 5).
* **Ported.** `MotionCmd.begin_stun`, `MotionVM.stun_gauge`, `MotionVM.ability_reset` and FUN_001e8b30 (`MotionVM.attack_setup`,
  phase 6.13c); the aura FUN_00210a50 [0x210568] in `FighterFx.aura_step` (phase 6.13d, `formats/motion-commands.md` 5 "Stun
  aura"). Checked against the game: the idle state (`+0x26bc / +0x26c8 / +0x26cc / +0x3a84` equal in all steps of the
  three captures), the charge's timing (`test_soul_charge.gd`) and its aura, levels 1 .. 4, frame by frame
  (`SC3_AURA_CAPTURE`) [C capture]; the stun values by `test_motion_vm.gd` (`_stun_unit`) on the decompile [corrected: "not
  ported: FUN_001e8b30, FUN_00210a50's aura"; "the aura on the decompile"].

## 4. Hit-strength class (`fighter+0x3a64`, copied to `+0x3a68` at hit time) **[C structure, L names]**

`0x1daac0` evaluates the defender every frame (override `+0x3db0 != 1` is returned as is):

| class | condition | damage table `0x4c4a70[class]` |
|---|---|---|
| 0 | invulnerable / no stagger | 0 (damage ratio 0) |
| 8 | defender's guard-stance value `+0x2588` in 6..8 | 1.4 (table `4ab8`) |
| 6 | defender is in an *attacking* motion (current motion has attack data) **= counter hit**, or `+0x259a != 0`, or the character-ability bits (`param+0x26ec` word bit 2 / opponent bit 1) | 1.2 |
| 4 | defender flag `+0x2375` (airborne) | 1.0 (table `4ae0`) |
| 3 | defender stance value `+0x2588 > 1` | 1.0 (table `4ab8`) |
| 2 | default | 1.0 |
| 1 / 10 | the attacker's `+0x3a78 == 1` (set by the ability reset FUN_001e8ac8); a draw below the attacker's `param+0x24` makes it class 6 instead (the Legend skill **Auto-Counter**, event 6), else 1 (guard stance 0 or above 0x56) or 10 | 1.0 |
| 5 | set by the contact pass for a "strong" hit (`+0x3a64 = 5`) | 1.15 |

Every frame the 1ST task (FUN_001d72b0) stores the class in `+0x3a64`, and when it is 2 or more a draw below the fighter's own `param+0x28`
lowers it to 1 (event 7): the Legend skill **Counter Prevention** [C code, name from the skill's text, `04` 2.2.2].
Ported (2026-10-30, `MotionVM.hit_class` in the 1ST task after the integration, as FUN_001d72b0 calls it): equal to the game in
3385 of 3388 steps per fighter on `motion_attract3.json` and in all but 0 / 4 of 5918 on `motion_world2.json` (none clean). The override
`+0x3db0` is 1 in a bout (the fighters' init FUN_0019a4d8 sets it [C]; it lies outside the captures' ranges, and 0 would give
class 0 and no damage); the training task writes it every frame for the computer's fighter: 1, and in CPU RANDOM GUARD between
combos a draw that gives 6, 1 or nothing (`07` 1.14) [C code]; the class-1 / 10 branch needs the
opponent's `+0x3a78` = 1, which the ability reset FUN_001e8ac8 sets (the round's start, every hit).
Both draws come from the shared generator on every frame, whatever the chance (0 in the arcade's own bouts), and in the training's RANDOM GUARD the
draw for `+0x3db0` too: a free run must take the class from the game (`_take_class`, 9.3) [C code + capture, `ai_training3.json` sets 3 / 4, 2026-12-23].
The character parameter block `fighter+0x26ec` (a pointer to `fighter+0x26f0`) is the per-fighter tuning / Legend-ability block
[C code, 2026-11-21]. The reset FUN_001ffb08 sets `+0x0c`, `+0x10`, `+0x1c`, `+0x20` to 1.0 and the rest to 0; the fighter init
FUN_001e04a8 (from the weapon loader FUN_001dffb0) resets it, or in the modes 8, 9, 0xb, 0xf, 0x12, 0x14, 0x19 applies the fighter's
**weapon effects** (FUN_001ffb60) [C code + data, 2026-11-22; corrected: earlier "not traced further"]: DAT_00527a90 is the a2 slot 5
chunk 4 `WP10` (chunk name 武器効果データ, "weapon effect data", `formats/root-a2.md` 4.2): 85 u16 offsets at `+0xe` indexed by the
fighter id, each to 8 records, one per weapon index w (FUN_001ffb60 steps over w records with FUN_001ff048), a record being a u32 mask and
an s16 x 0.001 per set bit, padded to 4 bytes, written by the decoder below (field n at `+0x0c + 4 n`).  The roster fighters' weapons
0 and 1 (the costume weapons, `04` 2.2) have empty records, the weapons 2 .. 7 two to four fields each, field 9 (`+0x30`, 0.05 / 0.1)
among them on one weapon of 15 fighters; Amy (48) and the non-roster ids 65 .. 84 fill weapon 1 too.  Of those modes the arcade
stores only 9, the attract bout (`03` 1), so the effects reach only an attract fighter that carries one of the weapons 2 .. 7 [C code;
which weapon an attract fighter carries, L: the computer's picks draw it from the weapon table, `04` 2.2].  The remake applies them
(`engine/weapon_effects.gd`, `WeaponEffects`, 2026-11-23) [corrected 2026-11-27: earlier "not applied"].  Field n is written by FUN_001ffc18(value, n, block) through the record decoder FUN_001ff530
(records `u32 mask, s16 x 0.001` per set bit); the Legend mode writes nine fields from the stats (`04` 2.2.2 "The stats in a bout").
FUN_001ffc18 hands the value over as one record of the bit n with `trunc(value x 1000)` as the s16, so every field it writes is a
multiple of 0.001 (`0x3a83126e` = 0.0009999999); the decoder writes field 1 as the inverse of that, field 0xf (`+0x48`) as the s16 x
(the tick multiplier DAT_00399570 x `0x3c888888` = 1/60) and field 0x10 as minus the s16 (no 0.001); the fields 0x11 / 0x12 are the
flag bits 0x100000 / 0x80000, set while |value| >= 1e-6, else cleared [C code, 2026-11-22; `remake/engine/legend.gd` `write_field`].

| offset | field n | role | Legend skill |
|---|---|---|---|
| +0x00 | 0x11 / 0x12 | flag word: bit 0 disables the guard, bit 2 (own) / bit 1 (attacker) give class 6, bits 0x8000 / 0x10000 the stun factor (6), bits 0x7fe00 keep `+0x3a78` in FUN_001e8ac8, 0x100000 (n 0x11) copied to status flag 0x52 every frame (scripts test it 189 times), 0x80000 (n 0x12) | - |
| +0x04 / +0x08 | - | event bits (this frame / pending) that FUN_001fff48 [B03 `FUN_001ffa60`] sets when an ability acts; the battle scene clears them each frame; the setters and readers: `06` 12.1.  The statistics read them: with event 0xc (Auto-Break) FUN_002fbc90 [B03 in `FUN_002fb6d0`] clears the bit 8 of the stored `+0x46e8` word first, so a guard break bit that was still on counts as newly set again [corrected 2026-11-26: earlier "[L] no Guard Break Bonus for it"] | - |
| +0x0c | 0 | the attacker's damage ratio (`06` 3.3) | Attack (STR) |
| +0x10 | 1 | the defender's damage ratio, stored as 1 / value | - |
| +0x14 | 2 | share of the damage dealt that the attacker regains as life (event 2; a negative share hurts it), not on a KO hit | Life Drain |
| +0x18 | 3 | share of a guarded hit's damage the guard takes (type 1: ratio = attacker `+0x18` - defender `+0x2c`, at most 1; event 3) | Guard Damage |
| +0x1c | 4 | weapon scale (FUN_001e8d70) | - |
| +0x20 | 5 | the attacker's factor on the knock-back impulse FUN_001e4830 (section 6; event 5 above 1) | - |
| +0x24 | 6 | chance that a hit in the attacker's `+0x3a78 == 1` state is a counter hit (class 6, above) | Auto-Counter |
| +0x28 | 7 | chance per frame to lower the own hit class to 1 (above) | Counter Prevention |
| +0x2c | 8 | the defender's cut of Guard Damage (event 8) | - |
| +0x30 | 9 | the opponent's chance, drawn whenever a fighter starts a motion with an attack index (sc3_motion_start, in every phase, the draw made even at 0): sets the opponent's status flag 0x51.  Only the standing guard tests it: bank-0 motion 7 of every pack (27 scripts; it loops its guard clip while query 0x2d sees G held), on every frame, with the flag set and the attacker's flag 0x4b clear, calls the script the Guard Impact motions 0x91 / 0x92 call in their frames 2 .. 11 (Mitsurugi's 0x318e; those two are G moves: the bank-3 script that tests G pressed (query 6, pattern 8) and the opponent within +-90 degrees in front (query 0x13), Mitsurugi's 0x301a, starts 0x91 on G with a forward tap (query 0x2c, command 42 `CmdLvNF`) and 0x92 on G with command 83 (forward, neutral, forward) while forward is held, and the same tests start 0x95 / 0x97 / 0x9a on forward-down / back / back-down (commands 44 / 43 / 45), the same in all 27 packs [C scripts, 2026-11-22]): impact stance 2 (value 12, which `sc3_guard_decide` turns into type 0xb for a standing-guardable attack, flags & 8, section 8) and, once the attacker shows status flag 0x2d (one of the reaction flags that make up flag 0xe), the impact motion 147 (0x93) with the flag cleared, as 0x91 / 0x92 enter it (148 instead when the attacker's value 16 is 29; on its start 147 zeroes the velocity, command 6, and blends the pose over 3 frames, command 14) [C scripts, 2026-11-22].  So a guarding fighter impacts the attack by itself [C code + scripts, 2026-11-22]; the skill switch FUN_002ffee0 writes no field for skill 6, so no Legend value reaches it [L: the field of Auto-Impact] | Auto-Impact (named, no value) |
| +0x34 | 0xa | on the defender's Just Impact (type 0xb) the attacker's ratio `+0x3a70`, its pool the defender's `+0x3a28` (event 10) | Impact Damage (named, no value) |
| +0x38 | 0xb | on the defender's Just Impact its own ratio is minus this: it regains that share of the attack (event 0xb) [L for the heal] | Impact Recovery |
| +0x3c | 0xc | the attacker's chance that a guarded hit breaks the guard (`06` 3.2 "Codes": contact code 3, flag 0x53, `+0x3a56` = 1 gives the guard reaction state 0x16; event 0xc) | Auto-Break |
| +0x40 | 0xd | when that index has bit 0x1000, a throw (it selects the starter's defence-data table, KH11 `+0x14` into `+0x3b60`, and no attack record; the throw's connect FUN_001b5350 deals that table's first u16 as the victim's damage), the fight phase draws once more, before `+0x30`, against the opponent's `+0x40`: its status flag 0x54.  The victim's bank-3 script that some 300 bank-2 motions call (Mitsurugi's 0x313e, one per pack) tests it: with the flag set, in frames up to 12, and the thrower's value 15 at 1 or 2 it calls the escape 0x3140 (command 43 and, by the thrower's value 14, the escape motions 0x241a .. 0x241d), the path the button test 0x3141 takes by hand; the escape motions clear the flag (0x3146 / 0x3147) [C code + scripts, 2026-11-22] | Auto-Throw Escape |
| +0x44 | 0xe | the hit fighter's own chance, drawn after a counted hit in the fight phase (`sc3_fighter_task_2nd_hitreact`): status flag 0x55 = 1.  The stage push's casts FUN_001c0b30 (`06` 8.0.2) let a fighter knocked away with flag 0x31 (`+0x23a1`) through the ring-out walls (class 12) only while the flag is 0: with it set the probes keep the class-12 polygons and such a wall stops the fighter like one not knocked away (flags 0x32 / 0x33, and battle rule 2 on its side with flags 0x14 / 0x1c clear outside the phases 5 / 0x1e / 0x20, still let it pass); the first stop posts event 0xe and sets the flag to 2.  The scripts clear it once the fighter lies down (Mitsurugi's 0x3234, which the common start script 0x3048 calls: flag 3 set and flag 0x32 clear) [C code + scripts, 2026-11-22; corrected: earlier "the hit burst", "how this stops a ring-out was not traced"] | Ring Out Prevention |
| +0x48 | 0xf | life regained per frame in the fight phase (`06` 7: value x tick multiplier `DAT_00399570` / 60 at load) | - |
| +0x4c | 0x10 | minus the value: the pool a damage motion takes from its own fighter (sc3_motion_start, flag 0x2391) | - |

## 5. Hit types (`fighter+0x3ac8`, copied to `+0x3acc`) **[C numbers and behaviour, L names]**

`0x1da030` classifies the contact first through the *guard decision* `0x1d9838` (special guard/impact stances), then through the plain guard test, then through
the defender state. Flags used below are the status flags of doc 07 section 3.2 (`+0x2370 + index`): 0x239a = guard held, 0x2390 = in a damage reaction,
0x2373 = lying down, 0x2372 = crouching, 0x2375 = airborne, 0x2374 = stunned/air reaction, 0x237e = comboed.

| type | name [L] | produced when | stun field | knock group | reaction slot `k` (section 7) | state value 9 | notes |
|---|---|---|---|---|---|---|---|
| 0 | none | no valid contact | - | - | - | - | `+0x494 != -1` turns it into type 0xf |
| 1 | **GUARD** (blocked) | guard held (`+0x239a` and not disabled), no special guard stance, attack blockable at the defender height (`flags&8` standing / `flags&0x10` crouching) | +0x40 (+0x3e for the "special" variant) | 5 | 4 stand / 5 crouch (guard motions, identical for all 4 hit sides) | 1 (0x16 special) | chip damage = `clamp(attacker.param+0x18 - defender.param+0x2c, <=1)` x pool (the Guard Damage ability); applied at once (`0x1e59c8(f,100,1)`); counts a guard in the stats (`0x1a32f0`); spark code 3 (code 2 with probability `param+0x3c`) |
| 2 | forced "recover" | only from the battle-rule override | 0 | - | - | 1 | sets flags 0x24 / 0x23, clears 0x21 / 0x1b |
| 3, 0x10, 0x11 | forced | battle-rule override | - | - | - | - | no switch case |
| 4 | **HIT** (normal) | defender neutral, attack flag bit0 (standing) / bit1 (crouching) matches the defender stance | +0x3e (class<2) or +0x44 | 0 (class<2) or 2 | 0 stand / 1 crouch | 2 stand / 3 crouch | spark code 1; counts a hit (`0x1a3240`) |
| 5 | **HIT, heavy** | like 4 but the reaction id has flag 0x8000 (knock-down / launch) | +0x3c or +0x42 | 1 or 3 | as 4 | 7 | sets `+0x3acc = 5`; may be turned into type 6 when `+0x45a == 1` |
| 6 | **COMBO HIT** | defender already in a damage reaction (`+0x2390`/`+0x2374`) and attack flag 0x40 or `+0x2382` | - (keeps) | 4 | combo table | 0xe | `+0x3a5c` (combo counter) += 1 up to 10 when `+0x237e`; counts a hit |
| 7 | **DOWN HIT** | defender lying (`+0x2373`) and attack flag bit2 | +0x3c | 6 | 2 / 3 (motions 0x2001 / 0x2002) | 10 (0xa) | damage x0.5 / 0.7 on a downed fighter |
| 8 | **CLASH** | both attacks active within 6 frames and the contacts overlap (`uStack_80 == 2`) | - | 0 (0.1 scale) | - | 0xf | damage 0; both fighters stagger; spark code 4 |
| 9 | **HIT (trade)** | type 4 while the opponent is also attacking (`uStack_80 == 1`), or while the defender's reaction state (value 9) is already 0xf (clash) | +0x3e | 2 or 3 | 0/1 or 4/5 | 2 / 3 / 7 | `+0x3a64 = 5` |
| 0xa | **GUARD IMPACT clash** | both fighters' impact windows match (`+0x3a98 == 0x10`, equal `+0x34` flags, frame diff < 6) | - | 5 (0.1) | - | 0x10 | damage 0, `0x1d9820` spark |
| 0xb | **JUST IMPACT** | guard decision returned 0xb (defender in a guard-impact stance 1..0x56 and the attack is blockable) | - | - | - | 0x14 | the defender's ratio is minus its `param+0x38` (Impact Recovery) and the attacker's ratio its `param+0x34` (Impact Damage), both 0 outside the Legend mode (section 4); attacker motion reset (ch0 = 0, ch1 = 0x2000); counts "Just Impact Success" (`0x1a3500`) |
| 0xc | **GUARD IMPACT** | stance 0x57..0x74 | 0 | - | - | 0x13 | damage ratio 0.5; attacker deflected |
| 0x12 | **GUARD IMPACT (special)** | stance 0x75..0x78 | 0 | - | - | 0x17 | `+0x3d6c = 1`, damage ratio 0.5; contact code 9 |
| 0xd | **GROUND BOUNCE** | no other hit this frame, flag `+0x23a2` set and `+0x2399` clear, one of the flags `+0x2384`/`+0x2382`/`+0x2374` set, `+0x437c > 0` (command 42) and the current motion frame >= it | 0 | - | - | 0xe | flags 0x29 / 0x12 set, 0x14 cleared |
| 0xe | **STATE HIT** | flag `+0x2397` set and the status value 17 (`+0x2596`) >= 2: replaces any other type | 0 | - | - | 0x11 | clears flag 0x27 |
| 0xf | **SCRIPTED (throw) reaction** | opponent script issued THROW_HIT (command 43): `+0x494` = ch1 motion, `+0x8c` = ch0 motion | - | - | motion ids come directly from the script | - | damage released by the throw's own scripts |

Simultaneous hits: type 0xb is cancelled (sparks only) when the opponent also has a type; a fighter whose opponent has type 8 (clash) gets its own type cleared.

Common tail of `0x1dacc0` for hit types (not guard/impact): `+0x3a70` (damage ratio, section 5.1) multiplied by the abilities, the KO test
`life - pool*ratio*scale < ko_threshold` (adds +4 to the pool on KO so that the last hit always kills), stats, `fighter+0x3a54 = record+0x4c` (spark kind),
reaction motions started on channel 0 (`uVar30`: 0 stand pose, 1 crouch pose) and channel 1 (the reaction), knock-back applied (section 6), stun clock set (section 3).

### 5.1 Damage ratio (unchanged, see `06` section 3.3)

`damage = record.damage x ratio x damage_scale`, with ratio = class table x per-hit multiplier x side table x crouch/airborne/down factors x combo decay
`{1,1,.7,.49,.34,.24,.24..}` x stun factor `0x1e8c08` x ability products. In the 1/59.94 s tick model the pool is released by scripts (cmd 36/37).

### 5.2 Status values read by the hit code (`fighter.u16[0x2574 + 2*i]`, set by scripts through command 4022 / native SET_VALUE) **[L]**

| i | offset | role |
|---|---|---|
| 7 | +0x2588 | stance/attack-state class (1..8; 6..8 = hit-stun classes -> hit class 8; > 1 -> class 3) |
| 9 | +0x2586 | **reaction state selector** written by the hit pass (`uStack_88`: 2/3 hit, 7 heavy, 0xa down, 0xe combo, 0xf clash, 0x10 guard impact, 0x13/0x14/0x17 impact results) - the reaction scripts branch on it (QUERY 34) |
| 12 | +0x258c | guard / impact stance class (input of the guard decision, section 8) |
| 17 | +0x2596 | tested `< 2` together with flag 0x2397 for type 0xe |
| 19 | +0x259a | stun level (1..3 from the battle setup, 4..6 after `BEGIN_STUN` while its gauge runs, 3.1; a level other than 0 is also hit class 6, unless the stance class gives 8) |
| 32 / 34 | +0x25b4 / +0x25b8 | hit-pass situation words (`+0x25b8 == 6` aborts the contact pass, 3/4/0 select the flags set after a hit) |
| 41 | +0x25c6 | combo hit number: index into the damage decay table `0x4c4b08` |

## 6. Knock-back **[C]**

`0x1e4830(scale, fighter, group_ptr, mode)`: `speed = group.s16[0]/1000 * scale`, `yaw = group.s16[1]/360 + attacker_facing` (turns), `pitch = group.s16[2]/360`
(a negative pitch is reduced by the juggle table `DAT_0041a664 + n*0x10 + 0x40`); the vector is written to the *inertia* `fighter+0x4470/+0x4474/+0x4478` (and copied to `+0x3ab0`).
Special cases: the attacker flagged `+0x25a0 == 0x21` re-aims at the attacker; flag `+0x23ba` (set by some damage motions) scales speed x0.125 and angles x0.03125;
mode -2 (both fighters pushed) splits the speed by their weights (`0x1d5c60`) and pushes the attacker back with 0.35 of the difference; a hit on a fighter against a wall
reduces the horizontal speed to <= 0.07 per tick. After the hit the inertia X/Z is multiplied by `fVar31` and Y by `fVar35` (1.0 / 1.05): `fVar31` is
1.35 for a K.O. by a heavy hit (that case leaves the switch by `goto switchD_001db7c4_default`), else 1.0 - every case that leaves by `break`, the guard
(type 1) included, passes `switchD_001db7c4_caseD_3: fVar31 = fVar36` (1.0); the guard case's `fVar31 = 0.0` is a compare constant the decompiler put in the
same variable [C code; C capture: `motion_world2.json` set 5 frame 245, the guard's `+0x4470 / +0x4478` = `+0x3ab0 / +0x3ab8` after a guarded hit].
Group usage: 0 normal (class<2), 1 heavy, 2 strong, 3 strong heavy, 4 combo, 5 guard / impact, 6 down.

## 7. Reaction table (KH11 **common** package chunk 3, a5/0000) **[C]**

`fighter+0x3c14` = count (903), `+0x3c18` = entries of **0x34 bytes**: `u32 header` + **24 x u16 motion ids** = 6 slots `k` x 4 hit sides
(`+0x3b4c`: 0 front, 1 right, 2 left, 3 back; derived from the hit-side rows at `0x4270f0`, `06-combat-logic.md` 8.0.9). Lookup `0x1dcbb0(f, entry, k)`:
`u16 at entry + (k*4 + side)*2 + 4`. The ids live in the fighter's own KH11 (bank 2 = 0x2000..: the damage motions); bit 0x8000 marks a "heavy" reaction (forces type 5).

| slot k | content (entry 1 = ordinary hit) | used by |
|---|---|---|
| 0 / 1 | stand / crouch hit reactions, 4 sides (0x207c..0x207f / 0x20b0..0x20b3) | types 4, 5, 9 |
| 2 / 3 | ground-hit reactions (0x21cb / 0x21ce, the same for all sides) | type 7 |
| 4 / 5 | guard reactions stand / crouch (0x21a0 / 0x21aa) | type 1 |

The header u32 is a running pair of u16 prefix sums ((0,0), (10,15), (21,34), (34,53)...); the game never reads it [H: build-tool bookkeeping].
Entry choice: `record+0x48` (class <= 1) or `+0x4a` (class >= 2), overridden by `fighter+0x3b78` (set from the attacker's `+0x3b74` by **command 50**).

## 8. Guard decision `0x1d9838(defender, attack_flags, hit_mask)` **[C]**

Input: defender stance value `+0x258c` (the guard/impact-state class of its current motion, 0 = none) and the attack flags (`record+0x32`). Returns 0 (not a special guard)
or 0xb (stance <= 0x56), 0xc (0x57..0x74), 0x12 (>= 0x75). Rules per stance family (a subset; the full switch is at 0x1d9838):

| stances | passes when |
|---|---|
| 1, 0x31, 0x3b | `(flags & 0xb) == 9` (high-ish attack) |
| 2, 0xf, 0x14, 0x15, 0x19..0x1c, 0x32, 0x3a, 0x3d..0x40 | `flags & 8` |
| 3, 0x33, 0x68 | `flags & 1` and `flags & 0x18` |
| 4, 0x34, 0x3c, 0x5a, 100, 0x77 | `(flags & 0xb) == 0xb` |
| 5, 0x1e..0x21, 0x35, 0x42..0x45, 0x5b, 0x62 | `flags & 2` and `flags & 0x18` |
| 6, 0x36, 0x5c, 0x65, 0x78 | `(flags & 0x5b) == 0x1b` or `(flags & 0x18) == 0x10` |
| 7, 8, 9, 0x17, 0x18, 0x37, 0x38, 0x39, 0xa, 0x16, 0xb..0x13, 0x23.. | the attacker's recorded hit-side values `+0x3b8a..+0x3bb0` are not both negative (the impact "reads" the previous contact) |
| 0x49..0x56, 0x69..0x74 | never (unguardable states) |
| any | flag 0x100 (unblockable) always fails; attack ids 0x81/0xc1 skip the stance test when the attacker is `bVar3` |

Legend abilities that touch these rules: Auto-Counter (`param+0x24`), Guard Damage (`+0x18`), Impact Damage (`+0x34`), Auto-Break (`+0x3c`),
Counter Prevention (`+0x28`), Auto-Throw Escape (`+0x40`), Ring Out Prevention (`+0x44`), plus Impact Recovery (`+0x38`) and Life Drain (`+0x14`)
(section 4; texts 13 .. 20 and 117 / 118 of bank 0, at 0x41f7a0..0x41f830 in the image; the skill-name switch FUN_002fe7b8 names "Auto-Impact"
too, skill 6, which never gets a value; its field is `+0x30`, the guard's automatic impact [L, 2026-11-22: by the effect, section 4; this build cannot settle it, since no code links skill 6 to a field: the value switch FUN_002fea30 answers 0 for it, the field switch FUN_002ffee0 has no case for it, and the game's text has the names only, no descriptions; the field's only writer is the weapon effects of FUN_001e04a8 (section 4), which name no skill]) [C code, 2026-11-21;
corrected: the list was read as operator abilities on `+0x24..0x44` in order].

## 9. What a remake needs (implementation sketch)

1. Keep the **record** (0x58) and the **903-entry reaction table** as data; run the two passes (classification, application) in the order above.
2. Implement hit types 0, 1, 4..9, 0xa..0xf; 2, 3, 0x10, 0x11 only under the battle rules.
3. Stun = frame counter (section 3) driven by the reaction scripts (commands 18/36/37, QUERY 0x1a); frame advantage = `stun - attacker_remaining`.
4. Knock-back groups as in section 6; the pool/ratio chain from `06` section 3.
5. Validate against PCSX2x6 traces: `fighter+0x3acc`, `+0x3a48`, `+0x3a70`, `+0x3a0c` per frame (see `08` section 6).

### 9.1 The hit log and its check against the game (phase 3 stage A, 2026-10-31)

The **hit log** has one entry per frame and fighter whose 2ND task applied a hit type (`+0x3acc != 0`) or whose life `+0x3a0c`
changed since the frame before. An entry holds 20 fields at the end of the tick: the type, the contact result `+0x3ac8`, the attack
record `+0x3b50`, the hit side `+0x3b4c`, the class `+0x3a68`, the ratio `+0x3a70`, the pools, the life, the stun clock and its
previous value, the hit counter `+0x3a58`, the combo counter `+0x3a5c`, value 9 `+0x2586`, both channels' motion ids and the
knock-back. `tools/hit_log.py` reads it from a `motion_capture.py` capture (`summary` / `list`). An entry is keyed by set, round,
counter and side, because the counter `+0x4388` restarts at 1 every round. A life change counts only when the frame before was
captured, so the first frame of a round has no life event (its reset to 240 is none). `remake/engine/hit_log.gd` (`HitLog`)
records the same table from `Bout` at the end of every tick, with the same round rule.
`remake/tests/test_motion_vm.gd` compares the two logs in two ways:

* **One step from the game's state** (`SC3_WORLD=1` with the hit reaction on; `SC3_HITS_VERBOSE=N` prints the first N differences): the port's
  events against the game's next frame. Events in steps where the game ran no world step are counted apart; these are the record-copy
  artefacts of sets 6..8.
* **The free runs** (`SC3_FREE`): the events up to the first difference. After a dropped frame neither side's life change
  counts. The floors are in `HIT_FLOORS` (the one-step
  check; a run that `SC3_MOTION_STEPS` cuts short is not held to it) and `FREE_FLOORS`.

| Capture | Game events | Equal | Not comparable (no world step) | Port only |
|---|---|---|---|---|
| `motion_world2.json` | 68 | 68 | 0 | 1 (5:320 P2: the port's contact comes one frame before the game's, at 321) |
| `motion_world4.json` | 200 | 152 of 154 | 46 | 0 |

(2026-11-01; before stage D1: 66 of 68 and 145 of 154. The events missing then are the director's life drop of 9.1 below, the
attack window at the start of an attack (`06` 8.0) and the reset of the hit counters (`07` 6.6).)

The events cover these types: guard, hit, heavy hit, combo hit, down hit, ground bounce (sets 5..8 of `motion_world4`), clash and
trade (set 27), and one just impact plus two impact clashes (set 13). No throw is captured there (the scripted bouts of 9.2 have one). In the four free runs (sets 15 / 5 / 10 /
23) the logs first differ at frames 315 / 405 / 323 / 332 (2026-11-01; before the stage D1 fixes 315 / 405 / 246 / 284). Each of these
comes after the first position difference (253 / 361 / 238 / 235), so in the free runs the hit log is downstream of the position drift. The fields that differ first are the knock-back, the hit
side or the hit counter.

**The attract demo's life rules [C code and capture]**: in the attract bouts the damage scale `+0x3a04` is 0, and the hit
reaction zeroes the ratio of every hit taken at full life (the second rule below), so the life stays at 240. At round frame 1357 the game sets P2's `+0x3a04` to 1 and its life to 1.0
(e.g. `motion_world2` set 5), so P2's next hit is a K.O. (set 5: the heavy hit at frame 1433). The port has both rules since 2026-11-01:
the first as `engine/attract_director.gd` (`AttractDirector`, run by `Bout` after the phase timer's step: the frame whose timer is 1200
already shows the new life, in all 8 demo bouts of the three captures), the second in `engine/hit_react.gd`. With the director the
one-step check reproduces all 2 + 5 + 1 life drops, and the free runs' life no longer differs at 1357 (set 5: first at 1433, the K.O.).

The code is the attract demo's director FUN_001a7538 (B03 FUN_001a7578). It runs each frame while the attract sub-mode
`DAT_00419d1c` is 1 or 2 (FUN_0019f0a0 starts the demo bout with 2). It keys on the battle phase `DAT_00419d28` and the phase's
frame timer `DAT_00419d2c`:

| phase | timer | action |
|---|---|---|
| 1 (intro) | 0 | both fighters' maximum life := 1e6 (FUN_001ea9c0 on `fighter+0x39e0`: damage scale 0, `+0x3a00` = 1); the showcase's request `DAT_005237b4` := 5 (the arena sweep, `05` 3.2) |
| 1 | every frame | two opaque black bands 640 x 64 at y 0 and 384 (FUN_00123608, colour 0xff000000) |
| 2 (fight) | 0 | both AI brains' level := 3 (FUN_0022cd88 `brain+0x15fc`, FUN_0022ce00 `brain+0x1604`); request -1 (free shots) |
| 2 | 300 | level 4 |
| 2 | 480 | request 6 (P2's slow turn) and a profile task on P2 for 300 frames (FUN_001ebcb0, display only; below) |
| 2 | 720 | level 5; request -1 |
| 2 | 900 | request 7 (P1's slow turn), level 5 |
| 2 | 1200 | P2's maximum life := 240 (scale 1) and P2's life := min(240, scale) = 1.0 |
| 5 | 0 | request 8 and a profile task on P1 for 600 frames (ending the earlier task) |
| 5 | 443 | the timer jumps to 2400 |

The requests are the camera director's showcase sub-modes, not captions [C code B03 0x1a7578; C capture `camera_director2.json`,
corrected 2026-11-24: the table read "caption N" before]. The port runs the requests and the bands (`AttractDirector.REQUESTS` /
`bands`, the viewer's showcase and HUD), the brains' levels (`AttractDirector.LEVELS`) and the profile tasks (`AttractDirector.PANELS`,
`engine/profile_panel.gd`, below).

**The PROFILE panel** [C code A10 FUN_001ebcb0 / FUN_001ebdc0 = B03 0x1eb7c8 / 0x1eb8d8; C state, 2026-11-28]: FUN_001ebcb0(fighter,
frames) creates the task `PROFILE`, or `PROFILEK` with the update FUN_001ec3b8 [B03 0x1ebed0] when the Legend rank `DAT_0041a7f0` is
set and the fighter's `+0x22c6` is 1, with the fighter's id `+0x2320` at `+0x50`, the state `+0x54` 0, the hold `+0x5c` = frames and
three slides a / b / c (`+0x60` / `+0x64` / `+0x68`) at 0, as a child of the director's task (its pointer `DAT_005237c4`, which phase
1's frame 0 clears and the task's destructor 0x1ebc78 clears; phase 5's frame 0 kills the earlier task, `+0xe` = 4).  Its update
runs after the director's, from the frame that makes it [C state: the update count `+0x58` is the phase timer - 479 in the six
save states that hold one, e.g. 172 with the hold 172 at the timer 651 in state 798]: state 0 becomes 1 and slides in the same
frame; state 1 adds 0.03 to a, from a >= 0.5 0.045 to b, from b >= 0.5 0.06 to c (float32), each held at 1, and goes to 2 once all
three are 1 (after 44 updates); state 2 counts the hold down to 3; state 3 slides out the other way (c - 0.06, from c <= 0.5 b -
0.045, from b <= 0.5 a - 0.03, each held at 0; state 1003: (0.82, 0.235, 0) at update 369) and sets the task's dead byte `+0x25`
when all three are 0 (update 397 with 300 frames).  Each frame it draws, after FUN_00190990's reset and `$P1#b` (priority 1, blend
1), in the colour of (1, 1, 1.15, slide) (FUN_0011ac50: each channel int(x 256) clamped, so white at the slide's alpha):

* the profile name (`sc3_profile_name_upper` kerned by FUN_001f0d28, `05` 4.1) in the large font at 0.5 (`#C$l$z0.5/0.5/`, A10
  0x4c4df0) right-aligned (FUN_00191018) on x 320 - 320 (1 - a), y 232, and the reading (text 0x60001ab + 4 i, empty in English)
  in the medium font at 0.75 right-aligned there at y 274; a line 320 x 2 at (-320 (1 - a), 264) (FUN_002d9410) under its
  outline 1 pixel out in the grey 0x40 (FUN_001905f0(0xff): the ordering table prepends, so the outline is drawn first);
* the labels (texts 0x60001a8 / a9 / aa) at x 32 - 160 (1 - b) and the values (0x60001ac / ad / ae + 4 i) at x 128 - 32 (1 - c)
  (192 and the small font `$s` first with the language `DAT_00419e3c` set: English), the rows y 296 / 328 / 360, left-aligned
  (FUN_00190a00).  The English values end at x 615 at most (Zasalamel's birthplace, 423 pixels in the small font: the port's
  system font on the bank's texts) [C code + data, 2026-11-28; corrected: "the English rows run to the frame's edge [L]"].

i is FUN_001b1a80(id): the count of the ids of the 27-id table A10 0x4c2ca0 (B03 0x4c2680; 36, 35, 34, 9, 30, 48, 1, 3, 11, 23,
18, 5, 21, 7, 17, 12, 22, 13, 4, 2, 26, 6, 20, 37, 8, 15, 14) from 0 to the fighter's, less 1, and 10 only when that is negative
[C code, 2026-11-28; corrected: "10 when it is not there": an id outside the table takes the index of the table's id below it].

**PROFILEK** [C code A10 FUN_001ec3b8 = B03 0x1ebed0, 2026-11-28]: the attract's Legend boss bout (FUN_0019f0e0: the ranks 3, 2, 1 in
turn in `DAT_0041a7f0`, P1 the Legend table's record of that rank; FUN_001b16c0 sets `+0x22c6` 1 on P1 and 2 on P2 in every mode-9
bout, docs/03 2.3), so P1's panel at phase 5.  Its first update also makes its children: a Diagram (FUN_002bbbb0 [B03 0x2bb5f8]) of
the record's STR, DEX, VIT, LUC (FUN_002ff790(1, 0 .. 3)) at the scale 0.75 on the results pack's pool, the medal (FUN_002da2a8
[B03 0x2d9cf0]: the results pack's sprite 4 for rank 1 (gold, red ribbon), 5 for 2 (silver, blue), 6 for 3 (bronze, green), else
7; half 16 x 32, depth 0.081) and the trophy (the HUD pack's chess piece of the record's wins, FUN_002dac58 = the ranking's
`trophy_of`).  The record is the table's at `0x4830c8 + 0x28 (rank - 1)` (FUN_002ff4b0 / FUN_002ff830 / FUN_00300088: +2 the level
u16, +4 the wins s16, +6 .. +9 the stats, +0x1a the name; rank 4 reads the run's own record, which the attract never sets).  Each
update, after the reset and `$P1#b`, in the colour (1, 1, 1.15, a): the record's name kerned (FUN_001f0d28) in
`$c14#C$l$z0.5/0.5/` (0x4c4e48: the gold palette 14) right-aligned on (320 - 320 (1 - a), 232); the fighter's
`sc3_profile_name_upper` (not kerned) in `$c0#C$m$z0.75/0.75/` right-aligned at y 274; the line as PROFILE's in the rank's colour
(1: (1, 0.25, 0.25), 2: (0.25, 0.25, 1), else (0.25, 1, 0.25)) at alpha a; then `$z1.0/1.0/` and at X = -160 (1 - b) a slanted black
box (FUN_002c7540 [B03 0x2c6f88], k 0.75, depth 0.26) over (X - 8, 316) 200 x 20, the medal at (X + 64, 328), "%s %d" ("Lv.", the
level) at (X + 96, 312); with at least one win a second box over (X - 8, 364) 168 x 20, the trophy at (X + 64, 372) and "%d" (the
wins) at (X + 88, 360), else the trophy hidden; the Diagram at (512 + 320 (1 - c), 320) (FUN_002c3028), whose own task draws its
labels and the values of 100 and more (`ResultsScreen.diagram_texts`).  State 3's end also clears the director's pointer.

The port [2026-11-28]: `engine/profile_panel.gd` (`ProfilePanel`: the states and slides on the EE's float32, both draws, the
boxes, sprites and Diagram), made and stepped by `AttractDirector` (`PANELS`, `make_panel`), the sides and the boss bout's rank and
record by `Bout.attract_sides` (from `GameFlow.boss_bout`'s rank through `game/arcade.gd`), drawn by the viewer (the texts with
the battle texts, the boxes, medal, trophy and Diagram under them on `BattleLoadView.canvas` [L: the boxes' depth 0.26 behind the sprites' and
texts' 0.081]); `tests/test_profile_panel.gd` checks the slides against the save states' counters and the layout.  In the save
states the panel is up on six of eighteen (`formats/motion-commands.md` 5 "The attract's PROFILE panel"): `tools/state_capture.py`
reads the live task off a state (`profile_panel`, both updates) and leaves its boxes out of the picture comparison (`panel_mask`;
the Japanese values' widths follow their glyphs, about 20 pixels, the longest value 17 of them; PROFILEK's boxes, medal, trophy
and Diagram by the layout above).

The demo ends (FUN_0019b9b8(0x1e, 1)) at timer 2400 or when P1's byte `+0x23a3` is set. Fight frame 1200 is round frame 1357
in `motion_world2` set 5 (157 frames of intro). The maximum-life setter FUN_001ea9c0 (`max`, `block` = `fighter+0x39e0`)
clamps `max` to at least 0.01 and stores it at `+0x3a08`. With `max` >= 1e6 it sets `+0x3a00` = 1 and `+0x3a04` = 0; otherwise
`+0x3a04` = 240 / max and `+0x3a00` = max / 240 (06 3.1).

The second rule is in the hit reaction FUN_001dacc0 itself, right after the knock-back group is stored (`+0x3ad0 / +0x3ad4`) and
before the pools take the ratio: while the attract sub-mode `DAT_00419d1c` is not 0 and `life / 240 >= 1`, the ratio `+0x3a70`
is set to 0 (06 3.3). So the scale alone gives no damage: in the first scripted take with only the scale set (2026-10-31) no hit
changed the life. A scripted bout that checks damage sets, before the fight and on both fighters, `+0x3a00` = 1, `+0x3a04` = 1,
`+0x3a08` = 240 and the life `+0x3a0c` one float step below 240 (0x436fffff = 239.99998) **[C capture]**; `tools/pad_script.py`
`fix_life` does this (section 9.2). The port has the second rule (`engine/hit_react.gd`).

The four contacts the one-step check missed after the demo rule, all in `motion_world4`, and the early contact (2026-11-01):

* 9:329 P2, the second hit of a combo: the port read the old attack's record. A new attack's phase update FUN_001b5ed0 runs inside
  `sc3_motion_start` (`06` 8.0), so a window open at its first frame has flag 0x21 up in the same tick and drops the pending
  attack; the port left both to the next tick. Fixed (`MotionVM._start_attack`, `_attack_start_unit`).
* 9:361 P2: the hit counter `+0x3a58` was 3, the game's 1. The 1ST task restarts the hit counters (`07` 6.6; the port only
  raised them). Fixed (`MotionVM.hit_counters`, `_hit_counters_unit`); the one-step mismatches of `+0x3a58` fell from 34 / 28 to 2 / 0.
* 23:643 P1 (a clean step; type 5) and 23:1120 P1 (type 4): the pair scan (every shape pair of both fighters against the game's
  contact masks of the same step) finds the pairs that decide them just short of touching in the port: 23:643 a body sphere
  (r 0.19) 1.95 cm from the opponent's weapon quad, 23:1120 a sphere / quad pair 0.7 cm out and two sphere pairs. This is the
  capture check's band: its hit-mask differences are at most 2 cm, in both directions (about 0.1 % of the pairs).  Two causes were found
  in the check later (2026-12-24, that capture is gone): it cut the weapon's swept quad along its other diagonal on half of the steps
  (DAT_00424a84, below), which moves a quad by centimetres and explains both misses **[L]**, and the captured arrays hold the leg
  pass's bones **[C capture]**.
* 5:320 `motion_world2` (the port's contact one frame early): the free run of set 5, which has no injected state, has the
  game's guard at 245 and the hit at 321, so the early contact is the same band **[C: free run]**.

The 2 events left (23:643, 23:1120) are the floor of `HIT_FLOORS`.

**On the captures of December** (2026-12-24) [C capture] the one-step check finds 818 of the game's 829 hit events
equal field by field on 23 captures (the packed ones and `shake_slams1`; `HIT_FLOORS`), after three things of a shape that a per-bout copy
does not hold were put right in it:

* the capsules' current end-point pair, DAT_00424a84, toggles every frame and with it the diagonal that cuts the swept quad into two
  triangles.  The check had it at 1 on every step; it keeps the captured word now (`_hit_shapes`, `_hit_ends_unit`), and
  `ai_training3` set 2 lost a touch at frame 1413 that the game does not have;
* the end points of the frame before come from that frame's matrix array;
* the radius +0x50 of the shins' and feet's spheres (layers 6 / 7), which FUN_001b8d80 writes only while its low rule applies, keeps
  its last value from step to step (`hit_radius`): a copy's foot, 5 cm too large, touched at `ai_cervantes` 218.

What is left is the check's, not the port's.  Three events (`motion_pads4` 4:430, the same bout in `stats_pads1` 2:430,
`motion_joints8` 1:488) and four touches of the port's own (`motion_pads4` 2:1181 = `stats_pads1` 0:1181, `ai_exact3` 4:248,
`ai_training3` 4:1182) follow the captured arrays, which hold the leg pass's bones; with `SC3_WORLD_POSES`, on the arrays the poses write,
all of them are the game's.  Eight events are written from outside the step: the life `tools/motion_capture.py --ability` puts into both
fighters (`ai_ability3` 4:157, 9:157) and the round start's placement (`motion_joints8` 8:2, 13:2: phase 1, time 0 to 1).  RANDOM GUARD's
drawn hit class (`07` 1.14) is taken from the capture between the fighters' tasks and the world step (`_take_class`), and a pair of
frames whose count DAT_00399590 lies further apart (`FRAMES_APART`: the continue's screen between them) is no step.

### 9.2 Scripted bouts (phase 3 stage C, 2026-10-31)

`tools/pad_script.py` replaces the AI's pads of an attract bout with a table per fighter, frame by frame of the fight phase. It
runs in a live PCSX2x6 (B03) through PINE. `tools/motion_capture.py --pads <file>:<name>[,<name>...]` loads each scenario, forces
its stage and its fighters' ids and costumes, fixes the life (9.1) and captures the bout. The scenarios are in `tools/pad_scenarios.json`.
**The fighters are forced before the load** [C capture; corrected 2026-11-24]: `force_fighters_early` polls the scene words
(B03 0x41a708 / 0x41a70c) and writes the ids and costumes in the frame the title asks for scene 8 (next scene 8 while scene 6
runs), before the battle load reads them; the bout then runs their models and packs (`nt_ring_vm2.json`: Mitsurugi 1 with a5
608, Night Terror 0x27 with the resource word 0x27 and Nightmare's pack a5 635). Before (2026-11-23) the ids were written with
the stage, after the load, so the bout ran the attract's own pair under the forced ids (`nt_ring_vm1.json`: Zasalamel and
Setsuka); the tool still warns when the loaded resource words (`pads[].loaded`) are not the scenario's ids.

**The hook [C code and capture]**. The CPU input step's wrapper (B03 0x237a00, `07` 3.3) calls the dispatcher B03 0x237a48 with
`jal` at B03 0x237a30. The tool points that `jal` at a stub in EE RAM the game leaves zero (B03 0xb0000, before 2026-12-23 0x1f00000,
which the Standard and training flows overwrite, `03` 1.5: header, slot records and
two u16 tables of 0x1000 entries; the stub at +0x5000, alone in its 4 KiB page). For each call the stub counts the slot's calls.
It writes the table's entry through `sc3_set_fighter_pad` (B03 0x251270, the same edges and history as the AI's pad) when all of
these hold: the battle phase (B03 0x419728) is 2, its timer (B03 0x41972c) is below the slot's script length, the controller type
`+0x2318` is an AI type (2, 0x2e..0x40) and the entry is not 0xffff. Otherwise it jumps on to the dispatcher, and the AI runs as
before. A scripted fighter's AI does not run at all: no brain update, no random draws and none of `sc3_ai_think`'s value edits
(`06` 9 item 6). Frame 0 of a script is the first frame of the fight phase: the table index is the phase timer. In
`motion_pads1` every captured frame of every script has the pad word `+0x22d8` equal to the table's entry at the captured timer
(6032 frames on each side). A frame with `+0x238e` = 0 gets no input step and no pad (`07` 3.3).
With `--exact` a second stub stands on the pad's read, the `jal` at B03 0x1d77e8 to `sc3_fighter_read_pad` (0x1d8060) in
`sc3_fighter_task_1st`, which runs every tick for both fighters: it makes the call, then copies the words `+0x22d8 .. +0x22e4` (held,
pressed, repeated, released) with the tick into a ring of 32. The first stub alone misses ticks: the AI step is not called while its
fighter lies on the floor (motions 0x2001 / 0x9d), and a player's press cannot be told from the held words of the ticks around it
[C code; C live, 2026-12-23].

**The emulator's constraint [C]**. PCSX2x6 dies with SIGBUS (exit 138) on a PINE write into a page its recompiler has compiled.
The wrapper's page is compiled when the first bout runs. So the `jal` is patched once per emulator run, after the boot loaded the
game and before the first bout; it stays patched until the emulator quits. Between scenarios only the data pages change: `clear`
sets the lengths to 0, after which every call goes to the dispatcher.

**Damage**. `fix_life` writes the scale (1, 1, 240) and the life 239.99998 on both fighters once the intro has set the infinite
life (9.1). It writes them again on any frame where a maximum life is back at 1e6. The director still drops P2's life to 1.0 at
fight frame 1200, so the scripts end before it (1120 frames at most). In the bouts that ran on past 1200 the drop is the director's
rule, which the port has since 2026-11-01 (9.1).

**Throws [C capture, `motion_pads1` set 6]**. Mitsurugi's A+G / B+G catches the opponent 14 frames after the press. The catch is
logged as a type-4 hit on the victim (contact 4, motion 0x2295). The throw's damage comes later through the pools, in 5-point
steps, as life events without a hit type (type `none`, victim motion 0x22a8 / 0x22ac). A successful escape is a type-0xf `throw`
event on the thrower (contact 15, ratio 1.32). An escape button pressed before the catch starts an attack instead, so the scenario
presses it 3 / 6 / 10 frames after the catch. Of the six throws three caught: the first was taken, B against B+G 6 frames after
the catch escaped it, A against B+G did not. The other three missed (out of reach after the previous throw), and P2's escape
presses then hit P1 [C capture; the reach is L].

**The scenarios and their capture** (`work/captures/motion_pads1.json`; forced as Mitsurugi against Mitsurugi, costumes 0 / 1, but
played by the attract's pairs: sets 4 .. 8 Mitsurugi / Voldo, Tira / Hwang, Taki / Xianghua, Zasalamel / Seong Mi-na, Ivy /
Cassandra, all under the id 1; 8390 frames,
1175 of them unstable because of host load):

| Scenario | Set | Stage | Frames | What it does | Game events |
|---|---|---|---|---|---|
| `guard` | 3 | 2 | 980 | P2 guards standing against 8 attacks, then crouching against 6 | 9 guard, 3 hit, 1 combo hit |
| `counter_trade` | 4 | 2 | 810 | both sides attack on the same or nearby frames | 9 hit, 1 guard, 2 impact clash |
| `impacts` | 5 | 2 | 1080 | P2 repels (6G) / parries (4G) A and B at several offsets, then two late guards | 7 just impact, 4 hit, 1 heavy hit, 3 guard |
| `throws` | 6 | 2 | 1020 | A+G taken; escapes after the catch | 3 catches and 3 hits on P1 (type 4), 1 throw (escape), 5 none (throw damage); after the script 1 heavy hit, 1 guard |
| `juggle_down` | 7 | 2 | 900 | five launchers / knock-downs, each followed by A, 2B and 2K | 5 down hit, 1 combo hit, 1 guard |
| `wall` | 8 | 11 | 1120 | P1 drives the guarding P2 toward the walls | 7 hit, 1 heavy hit, 2 guard, 1 none (the director's 1.0) |
| `ring_out` | 13 | 2 | 1120 | the same on Clock Tower's edge | 2 hit, 2 combo hit, 2 guard |

The life fix missed set 13: it was armed on a phase 1 before the bout's own. So its hits show the full-life rule of 9.1 at work:
class 1 hits at life 240 with ratio 0.

**The one-step check** (`test_motion_vm.gd`, `SC3_WORLD=1 SC3_REACT=1`): the port reproduces all 67 game events (66 before the
director's life drop at 8:1357 was ported, 9.1). The floor is in `HIT_FLOORS`.

### 9.3 Walls and edges: `place` and `motion_pads3.json` (phase 3 stage D, 2026-11-01)

The round-1 placement varies between bouts, so a fixed pad script reached no edge or wall (the `wall` / `ring_out` bouts of
`motion_pads1`; a second take, `motion_pads2.json`, met the walls but 2600 of its 2720 frames were unstable and it was dropped).
A scenario's `place` key (`tools/pad_script.py` `place_fighters`, called by `motion_capture.py` in the bout's intro phase after
the director's life write, and again whenever a later intro phase rewrote it) now moves both fighters to the given x / z
positions: the position `+0x4420`, the lerp target `+0x4440`, the body point `+0x4450`, the followed point `+0x3d70` (y + 1.2) and
the push `+0x4390` cleared. The wall and edge positions come from `motion_pads2.json` (flag 0x26 frames): Indian Port's wall at
z = 8.3 .. 8.7, Clock Tower's ring-out wall near x = 7.4 .. 8.1 (z about -1). `work/captures/motion_pads3.json` (2090 frames, 21 unstable, longest run
886; `--world`) holds two bouts forced as Mitsurugi against Mitsurugi, played by Zasalamel / Setsuka and Tira / Cervantes under the id 1:

| Scenario | Set | Stage | Frames | What it does | Game events |
|---|---|---|---|---|---|
| `wall_hit` | 0 | 11 | 1120 | P1 walks in and launches P2 toward the wall of Indian Port, eight launchers | 8 hit, 1 combo hit, 1 ground bounce |
| `ring_out_edge` | 1 | 2 | 970 | P1 launches P2 at the edge of Clock Tower, then pushes the guarding P2 | 1 hit, 1 combo hit, 2 down hit, 9 guard |

* **Wall contact and the slam** [C capture]: flag 0x26 (a wall stops the fighter) in 99 frames of set 0 (P2 at z = 8.54) and 408
  of set 1 (P2 at x = 8.07, the ring-out wall, down and sliding along it); flag 0x27 (flying into a wall, `06` 8.0.2) in 16 and
  21 frames.
* **Ring-out** [C capture]: set 0, P2 is flung over the end of Indian Port's wall (flag 0x32 from frame 781 at
  (4.09, 2.39, 9.06)), falls, and the round result is 3 (ring out) at frame 802, the frame of the bout's ground bounce
  (type 0xd). Set 1 had no ring-out: the guarding P2 is stopped by the class-12 wall (`06` 8.0.2).
* **The one-step check** reproduces all 23 events (`HIT_FLOORS`). The positions differ by more than 1 mm in 63 / 39 (P1) and
  132 / 61 (P2) of 1599 clean steps (x / z), the same order as `motion_pads1` (395 / 402 and 264 / 307); in the wall sliding of
  set 1 (frames 313 .. 337) the port's x is up to 1 cm beyond the game's. The free runs of `shake_slams1.json` below, slides along a wall
  included, have since been brought to no difference at all, by causes that act here too (the legs under the look, the size word of the
  probe points, the flags' snapshot) [L: `motion_pads3.json` itself was not run again, the file is no longer at hand].
* **Guard impact (0xc) and special guard impact (0x12)** need a defender stance 0x57 .. 0x78, which
  Mitsurugi's guard-impact motions do not set (his 6G / 4G give the just impact 0xb, seven times in `motion_pads1` set 5); the common
  motions 0x30b5 / 0x30b7 of every pack set 0x57.  Captured 2026-12-25 with `tools/pad_scenarios.json` `guard_impact` (Raphael against
  Nightmare on stage 23, `guard_impact.sc3cap`): one step at a time all 14 events of the hit log equal the game's, in the free run
  all 18, both fighters on the game's places to its end [C capture].
* **Console only**: forced recover (2), 3 / 0x10 / 0x11 come from the battle-rule override (section 1), whose rules the arcade never sets; the state hit (0xe) is the slam's, captured since
  (below). Clash (8),
  trade (9) and ground bounce (0xd) are in `motion_world4.json` (set 27 and sets 5 .. 8), a ground bounce also in
  `motion_pads3` set 0.

**The slams, the guard along a wall and whole bouts** (2026-12-23) [C capture]: `work/captures/shake_slams1.json` (`tools/motion_capture.py --world --shake`, 3,121 steps;
stage index 23, solid walls at x = +-6) holds four scenarios of `tools/pad_scenarios.json`:

| Scenario | Set | What it does |
|---|---|---|
| `slam_front` | 0 | Taki drives the guarding Mitsurugi back into the wall: value 0x11 = 2, hit type 0xe, motions 0x2000, 0x2006, 0x2007 |
| `slam_back` | 1 | Mitsurugi, his back to Taki, flies chest first: value 0x11 = 3, motions 0x2000, 0x200e, 0x200f |
| `slam_back_near` | 2 | the same from nearer: no slam, he slides along the wall (0x216a) |
| `guard_along` | 3 | Mitsurugi guards Rock's 6A+B, 8A, 4A and 8A+B: the guard reactions 0x21b1 / 0x21c0 / 0x21c2 / 0x21c1 with command 17 |

A fifth, `auto_break`, is `guard_along` with Rock's Auto-Break forced to always act (`+0x272c` = 2.0, 0 in the arcade's own bouts): each guarded hit gives the contact code 3 and its spark mesh.

* **The free runs** (`SC3_FREE`): from the first frame of the fight on the captured pads alone **all four bouts follow the game to their ends**: 2,544 compared
  frames without a difference in the positions (worst 1 mm), the motion ids, the lives, the body push's spheres and all 23 hits, field by field. The
  capture lost 28 frames of these runs; the pads read in them come from the input history (`+0x2a8c`, 320 entries), and a block read a frame late is told by its equality with the next.
  Floors: `FREE_FLOORS`, `ENDLESS`.
* **What had kept them apart** (each found on these runs, each with a regression test): the backturned flags read a 32-bit pause word (`07` 6.6); the pose object's size word
  `+0x3c0` was never written in a live bout, so the probe points on the body stood at a zero offset; the legs under the look (`formats/animation.md` 2.3); the hand IK's gate and
  targets (`formats/animation.md` 4); the flags' snapshot (`07` 6.5); the damage ratio's stance row (`06` 8.0.9); the feet task's flags and contact frames (`06` 12.1).
* **The one-step check** on the same capture: 23 of 23 hits, 36 of 36 shake starts. Its positions differed by more than 1 mm in 355 / 334 of 3,121 steps (P1 / P2), and the reason
  is the check's own input, not the port [C, closed 2026-12-23]: a captured frame holds the arrays as the leg pass and the pose blend left them, while the game's world step reads
  them before either. `SC3_WORLD_POSES=<sets>` first runs the sets free, keeps each frame's arrays as the poses wrote them, and steps the world on those: 2 steps are left, both on P1's
  frame 741, which was read a frame late (`POSED_OFF`; since 2026-12-23 `motion_capture.py` reads a frame once its tick is over, `07` 1.7). Three smaller faults of the check went with it: the body spheres that command 39 switches off, the cylinder's
  ramp `+0x220`, and pads read late, now taken from the next frame's history.

**Sixteen more bouts, all equal to their ends** (2026-12-23) [C capture]: the scenarios of the older captures, which are no longer at hand, taken again and packed (`.sc3cap`, `tools/capture_pack.py`); a
free run on the captured pads alone gives the game's positions, motion ids, lives, body spheres and every hit, field by field:

| Capture | Sets | Scenarios | Compared frames | Hits |
|---|---|---|---|---|
| `motion_pads4` | 0 .. 6 | `guard`, `counter_trade`, `impacts`, `throws`, `juggle_down`, `ring_out`, `wall` | 7,629 | 104 |
| `motion_joints8` | 0 .. 4, 9 | `maxi_ivy`, `ivy_maxi`, `nt_throws_ivy`, `ivy_throws_nt`, `kilik_wins`, `mina_wins` | 7,858 | 80 |
| `motion_rounds1` | 0, 1, 6 | `nt_forced` (before and, `SC3_FREE_ROUND=1`, after Night Terror's return), `rock_astaroth_timeup`, `timeup_dash_repeat` | 5,528 | 0 |

* **What they found in the port** (each fixed, each with a regression test in `test_motion_vm.gd`): the motion clocks and bearings in doubles instead of the EE's chopped floats; a
  throw's escape (contact 0xf) that left the speed before it; the layer's own root yaw `+0x9c` (`formats/animation.md` 2.2); the hand chains 4 / 5 of a launched body and the
  damping of its first frame (`06` 8.0.6); its spin and the stick's tilt about the drawn view's axes (`06` 8.0.1).
* **What the runs take from the game besides the pads**: the drawn view of each frame (`view`), since no camera runs in the check; the choice among the falls 0x2464 .. 0x2469, which the
  script draws from the shared taus88 generator (one draw in set 0 of `motion_joints8`, `_take_fall`); and the director's life drop at fight frame 1200, which falls between two ticks.
  The frame that ends the round is not compared: the port has already run the head of the next tick.
* The matrix slots of a weapon bone that the fighter does not have (24 .. 31 of Kilik and Mina) differ; no hit shape of theirs reads one [C data].

**Eleven rounds of the computer players, all equal to their ends too** (2026-12-23) [C capture]: `--ai` captures (`07` 1.6), their pads as captured:

| Capture | Sets | Rounds | Compared frames | Hits |
|---|---|---|---|---|
| `ai_attract4` | 0, 5, 9 | three bouts of the attract | 3,932 | 68 |
| `ai_training3` | 0 .. 5 | the training's CPU modes EASY, NORMAL, HARD, STAND, RANDOM GUARD, EASY against a human's pads | 3,310 | 68 |
| `ai_standard2` | 1 | both rounds of a Standard battle (`SC3_FREE_ROUND=4`: the second) | 4,808 | 23 |

* **What they found in the port** (each fixed, each with a regression test): the integrator's, the root motion's and the lerp's sums round toward zero (`06` 8.0.3: 7 m from
  the origin a sum loses up to half a micrometre a frame, 1 mm in 1,500 frames; `_rounding_unit`); a player's button word (`07` 7.1; `test_pad.gd`); phase 10 between two rounds, the
  round's number and the world that runs on (`06` 2.1); a script's height over the floor (query 0x1e), which a bout measured from 0 instead of the stage's floor
  (`ai_training3` set 1, frame 788: 12 mm; `_bone_floor_checks` in `test_bout.gd`); the pose blend's fade in the EE's `sub.s` (2/3 and 1/3, `_pose_blend_unit`).
* **What these runs take from the game besides**: the hit class of each frame (`_take_class`: the ability draws and RANDOM GUARD's, section 4), since the other tasks draw the same
  generators; 503 frames of set 4 needed it.
* A frame's body spheres that were read a frame late are left out, told by the previous centres they hold (`_late_body`; `ai_standard2` frame 1781).

**Eleven scripted bouts with the battle statistics, equal to their ends** (2026-12-23) [C capture]: `--ai --world --pads`, so that the frames hold the statistics too (`06` 12):

| Capture | Sets | Scenarios | Compared frames | Hits |
|---|---|---|---|---|
| `stats_pads1` | 0 .. 4 | `impacts`, `wall_hit`, `juggle_down`, `counter_trade`, `throws` | 4,821 | 56 |
| `stats_slams1` | 0 .. 3 | `slam_front`, `slam_back`, `auto_break` (from fight frame 4, after its poke: `SC3_FREE_FROM=4`), `guard_along` | 2,562 | 26 |
| `stats_just1` | 0 | `just_impact`: 6G pressed on the one frame that gives a Just Impact (10 frames after Mitsurugi's A, 14 after his B, 11 after his K at 1.2 m), which a search on the port named beforehand; the game gives all three | 433 | 5 |
| `stats_restart1` | 0 | `combo_restart`: 4B stuns, P2 begins to shake it off 40 frames later, and 6K hits on the frame P2's script asks for the guard again (a search on the port again) | 288 | 4 |

* **What they found in the port**: command 57 (`INERTIA_FROM_DISPLACEMENT`) divided by the move's length in space where the code takes it over the floor (FUN_001030f8, x and z), so a
  body that falls over the edge lost its speed: 0.6 mm a frame for 6 mm at frame 702 of `stats_pads1` set 1, up to 8 cm off afterwards (`_displacement_unit`).
* **The one-step check** on the arrays the poses wrote (`SC3_WORLD_POSES`) gives all 50, 26, 5 and 4 hits; on `stats_pads1` one position of 5,883 steps differs by more than 1 mm, the round's first frame,
  and none on the others (`stats_slams1` with `SC3_FREE_FROM=4`, so that set 2 is posed too). The words the scripts and hits write equal the game's bit for bit since the port computes them
  in the EE's arithmetic (`formats/animation.md` 2.2 "The root in the game's arithmetic").
  Three faults of the check went with it: the steps of a set's second round took the first round's poses, the look had no camera to turn to (now the drawn view's eye), and
  a guard the AI pressed after the poll had read the frame was lost when the move it started emptied the input history (`_read_pad`).

## 10. Still open

* Friendly names of types 5, 9, 0xd, 0xe and the exact trigger of `+0x2396`/`+0x2586` family flags (only partly traced; behaviour is documented).
* `record+0x50/+0x52` bit masks and `record+0x4e` beyond the AI classes.
* ~~The ability block `fighter+0x26ec` field names (Legend-mode abilities) and the exact `param+0x3c` roll for spark code 2/3~~
  closed 2026-11-21 (section 4: the field table; `+0x3c` is the attacker's Auto-Break chance, code 3 on a hit draw, 2 on a miss).
  ~~Open: the triggers of `+0x30` / `+0x40` and how flag 0x55 stops a ring-out~~ closed 2026-11-22 (section 4: `+0x30` arms the
  standing guard's automatic impact, `+0x40` the throw victim's automatic escape, flag 0x55 keeps the ring-out walls solid for a
  knocked-away fighter until it lies down).
* The hit log's open differences from section 9.1: only the two band cases (23:643, 23:1120) and the early contact at
  `motion_world2` 5:320, which the pair scan and the free run put inside the capture check's 2 cm band; on the captures on disk
  every difference is explained (9.1 "On the captures of December").
* The scripted bouts' gaps (9.3): guard impact (0xc / 0x12) is captured since (`guard_impact`, 9.3); forced
  recover and the other battle-rule-only types are the console's.  ~~The wall sliding of `motion_pads3` set 1 differs from the game by up to 1 cm~~: closed 2026-12-23, the wall
  scenarios of `motion_pads4` (set 6) and `shake_slams1` follow the game to their ends.
* The stun states (3.1): FUN_001e8b30's values are checked on the decompile only; the aura's levels 5 / 6 equal the
  captured `aura_held1.json` (`formats/motion-commands.md` 5 "Stun aura").
* Phase 3's exit check and everything open after it, by the phase that takes it: `08-remake-plan.md` 5.1 (stage E).
