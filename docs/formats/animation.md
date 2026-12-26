# Motion clips (`motion pack`) - second-order delta + Huffman coded skeletal animation

Used by: KH11 files (`root-a5.md` section 4: chunk 1 of every KH11 file = the **motion pack of one fighter**, 424..679 clips for the big ones),
a5 files 0002/0003 (pack only), CHAR chunk 4 sub-chunk 0 (22 single-frame pose clips, section 7) and the a3 scene packs (`a3-scene-package.md` section 4,
same framing: **the decoder below is the missing payload decoder for a3 as well - confirmed: all 1,448 clips of the 90 a3 scene packs (798,677 frames, 94,121 groups) decode with `S` matching and every group stream ending exactly at its 16-bit pad**).
Decoder: `tools/a5_parse.py` (`parse_motion_pack`, `Clip`, `decode_group`, `slot_quaternions`, `pose_world`).
Legend: **[C]** confirmed - bit-exact against the engine code (the stream is consumed to within the 16-bit padding in every group of every clip) or by script,
**[L]** likely, **[H]** hypothesis.

**Source of the format**: reverse-engineered from the decompiled EE executable (`SC3GAME`, Ghidra project of the team; addresses are EE virtual
addresses): sampler `FUN_001c37b8`, frame decoder `FUN_001c3368`, Huffman `FUN_001c2fa0` (table build) / `FUN_001c31e8` (symbol),
pose evaluator `FUN_001c39c8`, axis-angle helpers `FUN_00100438` / `FUN_00103240`, per-channel type table at `0x4c30b8`. Then validated on the data (below).

## 1. Pack framing [C]

```
u32 count            clips (KH11 big files: 424 .. 679, many empty)
u32 stamp            data-version word (0xfffaa83d in 0608, 0xff95a2e1 in CHAR pose packs, ...)
u32 off[count]       clip offsets, 8-aligned; off[i] == off[i+1] -> empty clip i (7,222 of 19,000+ slots are empty); clip i = [off[i], off[i+1]) (last: to the chunk end)
```

## 2. Clip header (28 bytes) [C]

```
+0x00 u16 frames      playback frame count N (1..1751 in the KH11 packs: median 47, mean 65, 12,136 clips, 50.1 MB)
+0x02 u16 hlen        2 x S: S = number of s16 values per stored frame (130, 142, 118, 154, 50, 178, ... = 65, 71, 59, 77, 25, 89 channels worth)
+0x04 u32 flags       see 2.1
+0x08 u64 mask        channel-slot presence mask (bit s set -> slot s is stored); only the first 45 slots are defined
+0x10 u16             high nibble: the body's base turn in 1/16 turns (2.3; 0x8 on 192 clips - the throws' victim clips -, 0xc on 30,
                      0x4 on 29, 0 on the other 11,650); low 12 bits 0..9 (1 on 5,809, 2 on 1,908, 0 on 3,862; never read, 2.1)
+0x12 s8[9]           parents of the extra bones 21..29 (2.2)
+0x1b u8              never read (2.1)
+0x1c u16 T           group-size table, see 3
```
The first `S` is the sum of the per-slot short counts over the present slots (section 5): `S == nshorts` in **11,901/11,901** clips of the 54 KH11 files [C].

### 2.1 Flags (u32 at +4)

| bit | meaning |
|---|---|
| 0x4 | stored at half rate: one stored frame per 2 playback frames (4,602 clips) [C, sampler] |
| 0x8 | stored at quarter rate (602 clips) [C] |
| 0x10 | one extra stored frame (176) [C] |
| 0x4000 | translation channels use the fine unit (6.25e-5 m per step) instead of 1e-3 m (386 clips) [C: `FUN_001c39c8` scales by `0x3883126e` / `0x3a83126e`; root heights of standing clips then sit at 0.9-1.15 m] |
| 0x8000 | selects the second channel-type table (`0x4c30e8`); not seen in a5 (flags 0x40010000 / 0x2001xxxx occur and decode with table 1) [L] |
| 0x1000 | grip tilt: the weapons the weapon layer puts in a hand (parent byte -2 / -3, layer parent `te_r` / `te_l`) turn +-24 degrees about z unless the layer clip has 0x100000 (2.4) [C code; L for the record it turns] (6,659 clips, e.g. flags 0x11004 = half rate + 0x1000 + 0x10000) |
| 0x100000 | in a weapon layer clip: no grip tilt (2.4) [C code] |
| 0x2000, 0x1, 0x2 | never read [C code, below] |

**The fields no code reads** [C code, B03, 2026-12-25; corrected: earlier "usage unknown" [H]]: every reader takes a clip through
`FUN_001c3318(player, index)` (`pack + off[index]`, the current clip for a negative index), and its callers read `frames` (the clip
players' ends and the stage's clip objects), `hlen`, `T` (FUN_001c3340, the decoder), the mask and the flags 0x4, 0x8, 0x10
(FUN_001c3790, the sampler), 0x4000 (FUN_001c39a0), 0x1000, 0x8000 and 0x100000 (FUN_001c5ed8), the nine parent bytes `+0x12 ..
+0x1a` (FUN_001c5ed8) and `+0x10 & 0xf000` (FUN_001c39a0, `sc3_native_commit_transition`, FUN_001b5198, FUN_001d92a0).  The flag
0x2000, the low 12 bits of `+0x10` and the byte `+0x1b` are the tools' leavings.

Flag words seen (top): `0x10000` 3385, `0x11000` 2900, `0x11004` 2823, `0x10004` 833, `0x40010000` 208, `0x20010000` 140, ...
(`0x10000` is always set: format version). **Playback rate [C, resolved from the engine]**: the rate is not stored in the clip; the motion channel advances **one playback frame per game tick**
(`0x37aa90`: `frame += channel.speed * fighter.speed_scale(+0x3a38) * slow-down factor` per tick, with `channel.speed = record speed / 100 = 1.0` for the usual record value 100 and `speed_scale = 1.0` except in
hit-stop / slow-motion states), and the game tick is 1/59.94 s in NTSC mode (`06` section 1, `07` section 2; PAL mode scales the time step by 1.1988 instead of changing the clip data).
So a clip with `N` playback frames lasts `N / 59.94` s at normal speed. The speed can be changed at run time by the motion-script commands 2 (clip player) and 24/25 (channel speed ramps) and by the ability/slow-motion factors of `0x37aa90`
(a frame-skip pattern controlled by `DAT_00399562`/`DAT_00399560` applies in PAL compensation mode).

Number of stored frames [C]: `f = N (+1 if flags&0x10)`; flags&4: `f = (f+1)/2`; flags&8: `f = (f+3)/4`; `stored = floor(f)`. Playback
time `t` (in playback frames) maps to `ft = t*0.5` (or `*0.25`), clamped to `[0, f-1]`; the engine blends stored frames `floor(ft)` and `floor(ft)+1` with the fraction
(slerp for quaternions via `FUN_001006f0`, lerp for vectors via `FUN_00103050`). `Clip.nstored` implements this and equals the number of frames
present in the data (all 11,901 clips are `complete`).

### 2.2 Parents of the extra (weapon) bones [C]

Bytes +0x12+k (k = 0..8) name the parent of bone 21+k = the weapon bones `buki_1`..`buki_9` (`model.md` 5.5) as an index into the pose
evaluator's matrix list (FUN_001c5f00: matrix 0 = fighter placement, 1 = root slot, 2+b = bone b): `09` = `te_r` (bone 7), `0d` = `te_l`, `0e` = `koshi`,
`03` = `mune2`, `17`.. = the previous weapon bone (chains): the slot whose frame the clip's stored local is in. Negative: -1 = none, -2 / -3 = take parent and transform from the weapon layer
(pose layer 5, section 2.4; the fill bytes `fe` / `fd` of the earlier reading).

**The weapon slot's parent is the fighter's table, not this byte** [C code, B03 2026-12-06; C capture; corrected, see below]: the pose step
FUN_001df448 [B03 0x1df440] writes the table pose object `+0xbe4` (fighter `+0x1d64`, s8 x 9) every frame from a switch on the resource
id `+0x2322` (`+0x2324` for the fighter id 0x27): all 1 (the root slot), then per style, e.g. 9 / 0xe (te_r, koshi) by default, 9 / 0xd
for 5, 6, 0x17, 0xd / 9 for 0xe, 0x16, 9 / 0x17 for Maxi 4, 9 / 0x17 .. 0x1e (a chain from te_r) for Ivy 0xb, 9 alone for Kilik 0xc,
9 / 9 / 0xd / 0xd for Li Long 0x1e, 0xd / 0xd / 0x18 for Setsuka 0x22, 2 (mune1) for Tira 0x23, 0xd / 3 / 0x18 / 0x19 / 3 / 0x1b / 0x1c /
1 / 1 for Night Terror 0x27; for 7, 0x11 and 0x15 the byte `+0x23b0` (status flag 0x40, set by the scripts' flag command) puts
buki_1 on te_r (1) or te_l (0). The evaluator copies it
into its slot parent table (`+0x3c8` + 4 x slot, slots 23 .. 31) and, after the look and the hand IK, builds the weapon slots in
slot order as each blended local x that parent's matrix. The clip's byte only says which frame a layer's local is in: per layer,
where it differs from the table, the evaluator re-expresses the layer's sampled local in the table parent's frame through that
layer's own sampled slots (FUN_001c5d80 [B03 0x1c5d58]: up the parent chain to the common slot; the slots 4 .. 13 against 0 .. 3
directly; on a te_r / te_l pair (9, 0xd) the shoulders' translations come from the bone table) and then blends it. Byte -1 adds the
slot to the layer's mask, and at a weight above 0.999999 the weapon keeps last frame's world matrix (saved at pose object `+0x580`,
9 x 0x40) [C code]. Captured: the table equals the switch on 73,791 fighter frames of `nt_ring_vm2.json` and `motion_world3..6.json`
(the 9 others: 8 without a fighter, one read after `+0x23b0` changed). In the table parent's frame Li Long's buki_1 / buki_2 (te_r;
221 / 220 of his clips name the root slot, 13 / 12 te_r) are, on the 134 frames of root-slot clips, the layers' pose re-expressed
there within 0.0000 m, 2.2 cm off in the median as the clip's root-slot local on the root's final matrix; Tira's ring (mune1; her
clips the root slot) the same on 2,889 frames (4.5 cm p90 off on the root); Kilik's buki_1 on the 173 frames whose upper layers
weigh it: each layer's pose re-expressed in te_r's frame, then blended, 0.0000 m, while the blend of the clips' own locals is 3.7
cm off in the median (`tests/test_fighter_pose.gd`, `SC3_POSE_WEAPONS`).
**The re-expression** [C code, B03 FUN_001c5ed8 / FUN_001c5d58; C capture where marked]: per layer and weapon k, with P the layer
clip's byte (for -2 / -3 the weapon layer's, 2.4) and T the table's, both 0 or more and different, the local's translation is
multiplied by the fighter size +0x3c0, carried from P's frame to T's through the layer's own samples (P in 4 .. 13 and T below 4:
up P's chain to T; the reverse: up T's chain to P; else both chains up to the root) and divided by the size again.  On the hands
pair (9, 0xd) or (0xd, 9) the chains' shoulders (slots 7 / 0xb) stand at the table B03 0x4c2b00's (0.14, 0, 0) x the size, not at
their bone table translation (FUN_001c5d58's last argument: `t += size C - V`) [C capture: Sophitia's buki_1 between her hands
8.7 cm off with her own shoulders, 0.0000 m with these]; while pose `+0xbe0` (fighter `+0x1d60`, the IK flag below) is
1 the shoulder's translation is instead the clip's IK target DAT_00426460 / 0x426470 x the size
(channel types 0x14 / 0x15) [C code].  **The IK walk** [C code, B03 FUN_001c5d58 / FUN_001c5ed8; C capture, 2026-12-07]: the pose
step copies `+0x834`, the OR over the five players of their `+0x14` (FUN_001decd0: the motion record's flag 0x80, `07` 5.2, or the
resource ids 0x40 .. 0x54), into `+0x1d60`; the flag is on under the common pack's victory poses 0x13ca .. 0x13d1 and
Seong Mi-na's stances 0x1cd / 0x1ae, among others.  The walk starts on the identity; at slot 7 / 0xb it replaces the accumulated
translation with the target x the size and carries it on up, so the result stands at sakotsu's frame x the target with the
chain's own rotation (whatever it composed below the shoulder moves it no more).  The targets are the layer's own sample of its
clip (the evaluator samples each layer's clip, IK channels included, before that layer's weapon loop and blends the targets after
it: lerped where slot 9 / 0xd is in the layer's mask), not the blend.  Captured on `motion_joints2.json` (`tools/pad_scenarios.json`
`kilik_wins` / `mina_wins`: Kilik and Seong Mi-na, her stances and the victory poses): Seong Mi-na's buki_1 (table te_r, her
clips' byte te_l: the hands pair through the shoulders) in te_r's frame equals the game on the 240 frames of full-weight IK walks
and the 622 of partial upper layers, 0.0000 m median and p90; the standard shoulders give 1.6 mm median, 2.6 mm p90 there.
The `motion_world3..6.json` frames with the flag on are 0.0000 m too, and so are those of `motion_pads1.json` by the resource id
`+0x2322` (its scripted bout forces only the fighter id `+0x2320`, 1 on every side, docs/09 9.3): Seong Mi-na's buki_1 (table te_r,
clip te_l) on 47 frames under the flag, 0.0 mm p90; Taki's on 149, 0.7 mm p90; Cassandra's on 44, 2.6 mm p90, her buki_1's
residual on the flag's frames of that capture without a walk too (3.1 mm p90 on the 20 whose byte is the table's) [C capture,
2026-12-07; corrected: "Mitsurugi's, 240 frames, p90 0.9 mm", the check's keys by the forced fighter id].  A byte left negative (-1, or the layer entry's -3) is not re-expressed: the local stays the sample's identity and the
weapon stands on its table slot [C capture: style 0x15's buki_2 under common clip 999 equals koshi's matrix].  The local's
translation is the stored one x the size of the fighter playing the clip, whoever's pack holds it [C capture: Tira's buki_1 on the
root under common clip 851 = the stored local x her 0.9408].
**Walks through the weapon joints** [C code, B03 FUN_001c5d58 / FUN_001c5ed8, 2026-12-07; C capture for Maxi's two joints, `motion_joints1.json`]: a walk that reaches a weapon slot (23
or more) composes that slot's record of the layer's samples, the joint's local as the layer sampled it (its translation not x the
size: the evaluator scales only the slot it is re-expressing), and goes on up the layer clip's byte of that joint (for -2 / -3 the
weapon layer's byte), not up the table; a negative byte ends the walk. The table slot T's own walk starts with T's record and then
its slot parent table entry (`+0x3c8` + 4 T, which holds the weapon table for T from 23 on): a joint T stands on its table parent,
and only the steps past it follow the clip's bytes. The loop runs k = 0 .. 8 and writes each re-expressed local back into the
weapon's record (divided by the size again) whatever the slot's weight, so a later walk through that joint takes the rewritten
local, still up the clip's byte. Maxi (table 9 / 0x17; 301 of his 397 clips put both nunchaku joints' locals on the root slot,
96 take his weapon layer) re-expresses buki_2 through buki_1 on nearly every frame; so does Ivy's whip under clips whose joint
bytes are not her chain, and any fighter playing the common pack's chained clips (buki_2 .. on buki_1 ..). The port took the
joint's body-relative track baked on the exporting pack's model (its skeleton, size and weapon layer) or, where that model lacks
the joint, the joint's rest. Checked on `motion_joints1.json` (`tools/pad_scenarios.json` `maxi_ivy` / `ivy_maxi`, Maxi vs Ivy on
the computer's own pads, Ivy's moves on bank 4): on the frames with the chain springs' weight 0 (fighter `+0x2604`) every weapon
slot of both fighters in its table parent's frame equals the game, Maxi's buki_2 re-expressed through buki_1's rewritten record
included (852 frames, 0.0000 m median and p90; the joint's baked track gave 4.6 mm median, 11.9 mm p90): the table slot's first
step and the rewritten record [C capture]. Ivy's keys there are all on clip bytes equal to her table (no walk through a joint;
HEAD equal too). Nor do throws reach them (`motion_joints4.json`, `tools/pad_scenarios.json` `nt_throws_ivy` / `ivy_throws_nt`:
Night Terror and Ivy throwing each other; B+G first plays the same clips as A+G): the victim clips (Night Terror's 0x207 on Ivy,
Ivy's 0xf9 on him) take every joint from the weapon layer (-2 / -3), so all of both fighters' weapon slots are on clip bytes
equal to their tables and equal the game (2,887 / 3,441 frames, 0.0000 m), and Night Terror's buki_1 under his own throw clip
0x206 (te_r against his table's te_l) is re-expressed between the hands, 131 frames 0.0000 m [C capture, 2026-12-07].
**Ivy's whip and Night Terror's wings are never walked through** [C data + code, 2026-12-07: `tools/joint_walks.py`, checked by
`tools/test_joint_walks.py` with `SC3_A5_DIR` / `SC3_A2_DIR` / `SC3_A3_DIR`; corrected: "Mitsurugi's throws play bank 4's clips 0x4002 / 0x4003
(`motion_pads1.json`), so Night Terror reaching them is not ruled out": that scripted bout forces only the fighter id `+0x2320`,
and the side playing them had Ivy's resource id 0xb]. The rule does find walks under their tables over whole packs (Ivy's table
on Li Long's 0651: 226 of its 794 clip slots; Night Terror's on Ivy's 0625: 197 of 501, on IVY COMMON MOTION a5/0003: 33 of 71),
but on no clip they can play:
* in a bout: every clip of their KH11s' records (Ivy's 625, Night Terror's Nightmare's 635), every START_SUB_CLIP (12) of their
  scripts and, thrown, every THROW_HOLD (26) of the 27 main KH11s with its clip or the victim's own record's, mirrored onto the
  thrower's banks (2,663 / 2,673 clip references): no step through a joint. Every clip start of the 81,628 scripts is constant
  (918 START_SUB_CLIP, 339 THROW_HOLD; no SCHEDULE carries one, no script starts an event motion 4020 / 4027), so the sets are
  complete; a thrown fighter's scripted reaction (THROW_HIT 43) is a record of its own. Of the fighters' records only Ivy's name
  bank 4 (113 references, 74 to its chain clips), none of which walks a joint;
* in the select (scene 0xb) and on the battle load's VS screen (scene 8): both run the common KH11 (a5/0000 chunk 0, the bytes of
  a5/0001's too; the select's loader loads no fighter's own), bank 2 a2/0037's MOTION pack in the select, the common pack on the
  VS screen. Its sub clips 1006 (RESOURCE_ID_IS 17) and 1023 (30 / 81) would walk Ivy's whip, 992 (11), 1023 and 1024 (75) Night
  Terror's wings, but query 107 gives Ivy 992 alone (no step) and Night Terror (39) none; he is on no cell, and on the VS screen
  before the last Standard battle his records walk nothing;
* in the Standard ending (phase 0x19, bank 3 the scene's MOTION pack, docs/03 2.4.1): the chain from 0x1000 (query 4004 by the
  event id 75 / 76) picks the scene's clip by query 4006(39), the fighter id: a3/0076's 0x3004, whose bytes are Night Terror's
  table (13, 3, 24, 25, 3, 27, 28, 1, 1), for him alone; Ivy (as herself or as Olcadan's pick, the id 0xb / 0x25) ends on 0x3003,
  all -3. Under the id 39 her chain would take 0x3004 and walk three of the whip's joints in one walk; no arcade fighter but
  Night Terror has it (the grid and Olcadan's pool lack 0x27).

**Nor does any fighter walk a joint its weapons draw** [C data, 2026-12-07: `tools/joint_walks.py` `Data.scopes`, checked by
`tools/test_joint_walks.py` `test_no_wearer_walks_a_drawn_joint` with all three directories]: every wearer (the 27 main KH11s'
ids, Abyss and Night Terror on their donors' KH11s), under its style's table (both hands' for the styles 7 / 0x11 / 0x15; the
tool's table is checked equal to `WeaponTable.STYLES`) and on the joints its weapons draw (the valid kind-1 bones of every WEAP
file of its row: all nine for Ivy, 23 .. 29 for Night Terror, 23 .. 26 for Taki and Li Long, 23 .. 25 for 0x22, one or two for
the rest), the longest walk of every clip of its bout (as above), of the Standard ending as itself and of the VS screen's chain
from the common KH11's motion 0 passes no joint. Olcadan's resource ids, and so his table, weapon layer and WEAP group, are the
pick's (docs/04 2.2.1, captured), so his walks are the pick's but for the ending's query 4006, which sees his id: as 0x25 under
every pick of `Roster.RANDOM_POOL` none either. In the select his id 0x25 answers query 107 and the chain reaches the records
0xa3 .. 0xa6 too, which would walk up to three joints of a pick's weapon (Taki's, Li Long's), but the select draws no weapon of
his (FUN_001e6728 by FUN_001e7320, `SelectPreview.NO_WEAPON_IDS`). The select's chain from motion 0 would walk one joint of Inferno's and four of Night Terror's, on the
common KH11's records 0xa3 .. 0xa6 (a2/0037's clips 0x20ca / 0x20cc / 0x20cf) under their resource ids, and neither is on the
arcade's grid (`Roster.GRID`). The ending's 4006(39) branch would walk two of Taki's (record 0x115e), three of Ivy's (0x115a) and
two of Li Long's (0x116a) drawn joints on 0x3004, were they Night Terror.

A clip id's data is its pack's offset (B03 FUN_001c3318, no size check), so an empty slot (its offset the next clip's) is the
first stored clip after it: its frame count (FUN_001c3340 reads the header's u16), its header (base turn, parent bytes, slots, IK
flag) and its samples [C code]. The result above holds either way (with an empty slot as no clip the controls are 91 / 100 / 33).
Every stored clip has 1 .. 1,751 frames, so a frame count of 0 marks an empty slot, and no pack ends on one. The exporter
(`sc3_gltf.motions_gltf`, `pack_frames`) still drops empty slots; since 2026-12-07 the port reads them as the game does
(`MotionVM.next_clip` for the frame counts, `FighterPose.clip_key` for the pose, the root tracks and the clip extras: the next
stored `clip_NNN`; regression `tests/test_fighter_pose.gd` `_empty_slots`) [corrected: the port posed nothing and gave 0 frames].
No reference a bout can reach names one: the records below 0x1000, every START_SUB_CLIP and THROW_HOLD of the 27 main KH11s and
the common KH11 [C data]. The references that do lie in the event-range records from 0x1000 (the a3 scenes; 1,482 of the
Standard ending chain's 63,230 references when every branch is taken; `tests/test_ending.gd` reports the same against the
captured ending under either reading) and in the common KH11's bank-2 records, none in the select (bank 2 a2/0037's pack) and 13,340 of 23,772 with the common
pack as bank 2 (the VS screen), whose poses take other clips [L]. No captured clip names one: the clip players of 25 motion and
AI captures and `nt_ring_vm2.json` (1,382,800 reads; every common-bank clip and the 397,092 on the fighters' own or the
opponent's pack checked) [C capture, 2026-12-07]. No capture frame takes a walk past a table slot (a step through a joint: three
joints and more, Maxi's buki_2 through buki_1 being two): `FighterPose.walk_steps`, the most joints one walk passes, is 0 on all
95,766 weapon frames of the nine weapon captures (`tests/test_fighter_pose.gd`) [C capture, 2026-12-07], as the clips above
predict; those walks stay [C code], ported and not reachable in the arcade [C data]. With the weight on, the
springs move the chained joints after the pose (`SwingSystem._chain_commit`, the chain's first joint left as posed): on those
frames the game's buki_2 stands 0.2000 m from buki_1 (Maxi's buki_1 chain length), the posed one about 0.14 m. Every frame of
Maxi's weapon-layer bytes falls there, so his buki_2 on te_r through the layer is checked through the springs: at the full
weight the springs keep it on the link (0.2000 m, 0.0000 off it at the p90), and at a partial weight the commit blends the
port's own clip pose (the weapon on its held parent at the held offset) with the springs' matrix, whose origin then lies on the
link too: 0.0000 m off it on every frame of both fighters at a weight between 0.05 and 1 (below, the division by the weight
magnifies the capture's float noise; Maxi 210 frames of `motion_joints6.json` and 159 of `motion_joints1.json`, w 0.07 .. 0.95;
Ivy 46 of each and 153 of `motion_pads1.json`, w 0.05 .. 0.77; `tests/test_fighter_pose.gd` `_spring_report`, floor 1 mm at the p90; the lower weights are
checked by the springs' own step, `formats/model.md` 5.6) [C capture, 2026-12-07; corrected: "off the link by 0.03 m in the median and by metres at the p90 ... open,
it needs the springs' particles in the capture": the check took the weapon layers' table slot for the clip pose, 4.6 mm off
the held pose on Maxi's buki_2, and pooled Ivy's frames with Maxi's]. The springs themselves step as the game's, checked one
step at a time on the captured spring objects (`tools/motion_capture.py --joints`, `formats/model.md` 5.6 "Chained
weapons"). A walk ending on a
byte left negative leaves the game's record in the placement's frame; the port ends it in the skeleton's frame turned by the
body's turn, as for a weapon on such a byte. No shipped clip takes that end: over the 12,820 clips of the motions glbs, under
each of the 59 weapon layers (its answers to -2 / -3) and its fighter's table, no re-expression walk reaches a negative byte or
cycles (658,596 joint steps; `tests/test_weapon_table.gd` with `SC3_MOTIONS_DIR`) [C data, 2026-12-07; earlier L].
**Placement byte 0** [C code, B03 FUN_001c5ed8 at 0x1c6284, 2026-12-07; C capture, `motion_byte0_1.json`]: before the re-expressions the evaluator
turns the local of a weapon whose clip byte is 0 (matrix 0, the fighter placement) by the inverse of the root's turn (FUN_001002f8
into `uStack_170` = conj(slot 1's rotation)), rotation and translation (byte 1, the root slot, takes the local x the root's turn
instead). The root slot then loses its turn and keeps its translation x the layer's axes (`+0xa0`) x the hip scale `+0x3c4`
(unless the evaluator's flags 0x10 / 0x20), so slot 0 lies at minus that in the root slot's frame and the walks up to it compose
it: in the root slot's frame the weapon stands at (conj(q_root) L.q, conj(q_root) L.t x size - t_root x axes x hip). The root
slot does not keep its x / z: the final slot 1 holds only the height over the placement (x / z 0 on every captured frame), so in
the placement's frame the weapon stands at conj(q_root) L less the root sample's x / z x axes x hip [C capture, 2026-12-07;
corrected: "at conj(q_root) L wherever the root slot is"].  That zeroing is the evaluator's flags 1 (B03 FUN_001c5ed8: after the
layers, flags 1 zero slot 1's x and z, 2 its y, 3 all three), which the pose step (B03 FUN_001df440) passes while the fighter's flag
8 (`+0x2378`) is clear; an a3 scene's fighters (flag 8 set, `03` 2.4.1 "The ending's scene") evaluate with flags 0 (in the phases
0x16 / 0x17, the console's scenes, by the event block's word of the side & 0xf: 1 gives 0x20, the hip scale on the slot's height alone,
2 gives 0x10, no hip scale on it, 0 the whole slot scaled, 3 .. 15 no evaluation; ported 2026-12-25, `FighterMotion.eval_flags`: the
console's 0xa0 has the word 1, and the port, which scaled x / z too, stood its fighters up to 0.26 m off [C code + capture]) and keep
the slot's whole translation, the clips' x / z
then placing them while their positions stay 0 (flag 8 also stops root motion) [C code; C capture `ending_standard1.json`: the
slot-1 matrices hold the clips' x / z on every frame, e.g. Abyss 5.33 m up at (0.02, -3.46), Zasalamel at (-0.10, 4.81); the port
equals them within 1 cm on 735 of 736 records, `FighterPose.eval_flags`; corrected: the port kept only the height in the scenes
too, both fighters at the origin]. On `motion_byte0_1.json` (`tools/pad_scenarios.json`
`rock_astaroth_timeup`: Rock vs Astaroth on stage 0, both neutral; time up gives both the result 4 and their stand records go
to 0x1010 / 0x1017, 183 frames each of clips 126 / 170) Rock's buki_1 at clip 126 frame 167 (root sample (0.0165, 0.599,
0.4995), hip 1.08) stands at (-0.20088, 0.068345, 0.849355) in the placement's frame: the local (-0.18306, 0.068342,
1.388815) less (0.01782, 0, 0.53946), the root sample's x / z x 1.08; Astaroth's (hip 1.13) likewise, both to 1e-5 on every
unblended frame (176 each); the root's turn was 0 on all of them, so conj(q_root) rests on the code. Seven clips carry the byte: 0622 clip 126 and 0637 clip 170
(buki_1), 0639 / 0641 clip 449 (buki_3), 0652 clips 856 / 1021 / 1096 (buki_2); their own packs' motion records play five of
them: Rock's 0x1010 / 0x1012 (clip 126, root mode 0: axes (1, 1, 1)), Astaroth's 0x1017 / 0x1019 (170), Cervantes's 0x168
(449), Setsuka's 0xd2 / 0xd6 (1021 / 1096); Inferno's 449 and Setsuka's 856 are named by no record of their packs (the
records 0x24cf / 0x24ed / 0x24f7 play the common pack's clips of those numbers) [C data]. The export bakes them as inv(root)
x the local x the pack model's size (the root node's tracks); the port recovers the local from the root's tracks,
`FighterPose._placement_local`, at the pack model's size, not the wearer's [L that only the packs' own fighters play them], and
takes off the whole root slot translation, `_root_offset` (t_root x axes x hip), in its root node's frame, which carries the
height alone, so the weapon stands at conj(q_root) L less the root's x / z x axes x hip in the placement's frame under every root
mode (regression `tests/test_fighter_pose.gd` `_placement_byte`, axes (1, 1, 1) / (0, 1, 0) / (1, 0, 1)); equal to the game on
the capture (`SC3_POSE_WEAPONS=1`, the `port` rows 0.0000 m); until 2026-12-07 it read the baked track turned by the body's
turn, then took off only the height (Rock / Astaroth 0.13 / 0.14 m off the game in the median, 0.53 / 0.55 m at the p90). A weapon layer's own byte 0 (layer 0x1b, joints 4 .. 8) would be sampled after the root's turn is handed on,
but no arcade fighter wears that layer [C data].
**In the port** (2026-12-06; the joints' walks 2026-12-07): `engine/weapon_table.gd` (`WeaponTable`, the switch;
`FighterMotion.weapon_table` writes `+0x1d64` before every pose), `FighterPose.parent_table` (the table's slot is the weapon's
parent), `_layer_weapons` (slot by slot: each layer's local re-expressed through its own pose, `_weapon_source` / `_source_frame`
/ `_table_frame` / `_layer_pose`, the shoulders between the hands; a table root slot: the weapon in the body's frame at its clip's
or layer's local; the re-expressed locals written back for the walks after them), `_joint_pose` (a walk through a joint:
`_layer_joints`' samples up the clip's bytes) and `place_weapons` (byte -1, before the joints hanging on a kept one).  The export carries each
clip's bytes (`extras.sc3_clip_parents`: the engine bone, -4 for the root slot, -1, -2 / -3) and the locals of all nine extra
bones in their byte's frame before the size (`<joint>_local` tracks), the joints the pack's model lacks included (fighters wearing
more joints play the common clips).  Against the game, each weapon slot in its table parent's frame: median 0.0000 m and 0.0000 on
all 137 fighter / slot / case keys of `nt_ring_vm2.json` and `motion_world3..6.json` (14 styles, table and clip parents equal or
not, partial upper layers), p90 1.6 mm at most; with the leg pass's lift (below) 0.0000 m at the p90 too on every key of those
and of `motion_joints1` / `2` / `4` / `6` and `motion_pads1.json`, the check's floor 0.1 mm [C capture, 2026-12-07] (the frames
before a weapon's build, 2.4, and the slots of joints the
worn weapon lacks left out: those keep whatever the array held, Siegfried's slot 25 metres off his root; the check's rig is its
pack's model, so its arm bones take the captured costume's offsets).
**The weapons in the leg pass** [C code, B03 FUN_001c7680, 2026-12-07; C capture]: the arrays hold the weapon slots after the
world step's leg pass (`06` 8.0.6), which takes them into their table parents' frames first (rows normalised by FUN_001023a8,
slot 31 down to 23, the slot x the parent's inverse FUN_00100ff0), lifts all 32 slots by a positive height correction (fighter
`+0x1ff0` on, `+0x1ff4` the height), leans and solves the legs, puts the weapons back on their parents (23 up to 31) and ends
with the pose blend (2.3), whose tail scales their rows again. So a weapon stands higher in its parent's frame, along the
parent's y axis, by the correction, and follows its parent through the lean. On `motion_pads1.json` Cassandra's weapon in
its parent's frame was off by exactly the captured `+0x1ff4` (4.69 / 2.64 / 1.98 / 3.61 mm on frames 1190 / 1192 / 1193 / 1201,
2.6 mm p90 on her IK walks, 3.1 mm on frames without one); with the lift on the local every key of that capture is 0.0000 m at
the median and p90. Ported in `LegIK.solve` (`_weapons_local` / `_weapons_world`); the viewer puts slots 23 .. 31 back on the
weapon bones after the world step with the body's (`FighterRig.put_world_slots`); regression `tests/test_motion_vm.gd`
`_legs_weapons_unit`, the capture check `tests/test_fighter_pose.gd` `_leg_lift` [corrected: the port lifted the weapon slots
as world matrices, and its weapon bones took neither the lift nor the lean].
The earlier reading here ("the parent table of the fighter (+0x3c8, +0xbe4) is updated from these bytes on every clip; a change
re-parents the bone keeping its world transform during the blend") is withdrawn. Statistics over the 54 KH11 packs (11,901 clips):
`buki_1` -> te_r 4,286, te_l 2,619, root slot 927, mune2 202, -2/-3 3,861; `buki_2` -> te_r 832, te_l 595, root 536, koshi 114, buki_1 116, -1 1,192, -2/-3 8,487.
The local transform comes from slots 25+2k / 26+2k (section 4); a real parent without those slots occurs twice in the archive.
(`a5_parse.clip_header()['parents']`, `extra_parent_bone`, `extra_local`.)

### 2.3 Pose layers and motion changes [C code; L where marked]

The pose evaluator FUN_001c5f00 samples up to five **layers** of the fighter's pose object (fighter + 0x1180 + 0x7c0 = fighter + 0x1940,
stride 0xb0; set up by FUN_001c47e8): `+0x10` u64 slot mask, `+0x18` per-slot weights (slot s at `+0x18 + 4 (s - 1)`, FUN_001c8ea0
keeps the mask bit = weight >= 1e-6), the clip at `+0x94` / `+0x98` (sampled by FUN_001c37b8). Layer 0 writes its slots with weight 1;
layers 1..4 blend into the slots they mask (rotation slerp FUN_001006f0, translation lerp FUN_00103050; slot 1, the root, blends its
two angles the short way round). The KH11 motion record names two clips, one per layer of the channel (`07` section 5.2): the
starter FUN_001b4710 -> FUN_001b5908 puts the clip, its frame window and speed on the layer, sets the layer weight `w` (the record's
percentage / 100) and the per-slot weights `profile[k] w` (FUN_001b5c28, profile table 0x423378), and clears the layer's weight
ramp. The motion change itself does not mix the clips: the next frame samples the new clips (a loop wraps the same way, from the
last stored frame to the first). Fades come from two sources, both motion-script commands:

* the **weight ramps** of FUN_001decd8, run every frame per player: while the count `+0x18` (s16) is positive,
  `weight (+0x10) += step (+0x1c)`, clamped to 0..2, and the slot weights are recomputed from the weight profile; the setter is
  command 2 `RAMP_PLAYER_WEIGHT` (`motion-commands.md`; the extra layers of `START_SUB_CLIP` start at their weight) [C];
* the **pose blend** of command 14 `POSE_BLEND` (issued by the scripts at their motion starts, 47.6 k calls): FUN_001e3dc8 sets the
  slot weights fighter `+0x2018` to 1 under the mask `+0x2098` and the fade step `+0x433c` = 1 / length; FUN_001e3e58 lowers them
  every frame; both point `+0x20a0` at the previous matrix array (`+0xb98`). FUN_001c73a8 [B03 0x1c7380] moves every slot's world
  matrix toward that array's by its weight [C code, B03, 2026-11-26]. It is called twice a frame: the pose evaluator FUN_001c5f00
  ends with it without a source (only its tail runs: the weapon slots 23 .. 31 scaled by `+0x3c4` x their scale vectors
  `+0x4e0`), and the leg pass FUN_001c76a8 [B03 0x1c7680] ends with it with the source `+0x20a0`, so the blend runs in the world
  step's ground pass, after the body push, the stage push, the follow and the leash, on the array the legs, the lift and the lean
  left, and B03 skips it with the leg pass for a rung-out fighter [C code, B03, 2026-12-07; corrected: "at the end of the pose
  (after the hand IK)"]. The captures agree [C capture, 2026-12-07]: the body push's spheres stand on the unblended pose
  (0.0000 m median and p90 on the 42,741 body spheres of the blend frames of `motion_world5 / 6.json`); with the port's blend at
  the leg pass's end the leg slots 15 .. 22 after the legs on the 874 blend frames of `motion_world3.json` are 0.001 turn off in
  the median (p90 0.04, as on the unblended frames), where the blend at the pose's end left them 0.022 (p90 0.12); the free runs'
  frames with a body sphere over 10 mm (`SC3_FREE_BODY_ALL`, the first 80 frames) fell from 47 / 45 to 39 / 1 (`motion_world5.json`
  set 13 / `motion_world6.json` set 23), and set 23's hit log now equals all three of the game's events. The flag 0x33
  (`+0x23a3`) is set by the stage push's ground query (`06` 8.0.2) in the same world step, before the ground pass, so the frame
  that rings a fighter out already skips the blend: on `motion_world4.json` set 4 frame 1130 (weight 1) the array is not last
  frame's (slots 2 .. 22 0.30 m off it in the median, the root moved by the full `+0x44b0`), which a weight-1 blend would leave
  [C capture, 2026-12-07; corrected: "the frame that sets the flag is not settled"]. The capture reads that frame's layers and
  command 56's anchor (`+0x20a4` = `+0x43e0`, 0 the frame before) after something later in the frame started the next motion
  (player 2: 0x1327 at time 6 on frame 1129 -> 0x1b5 at 0; the ring-out's reaction [L]): the game's matrices of frame 1130 are
  the old clip one step on (0x1327 at time 8) without the anchor, and the port's pose evaluator on those inputs equals them
  (slots 1, 2 and 5: 0.0000 m and rotation) [C capture, 2026-12-07; corrected: "the port's pose of that frame is still 1.2 m
  off ... [open: one frame]"]; the port's bout starts that motion in the same frame
  as the game: the free run of `stats_pads1.json` set 1 (P2 over the edge from frame 2023 on, 124 frames) has the game's motion ids on
  every frame to its end [C capture, 2026-12-25; corrected: "is not checked"], and the pose check (`test_fighter_pose.gd`) still poses the captured layers there (one miss); a fighter rung out since the
  frame before, under a 0.4 blend, equals the
  unblended pose too (`motion_attract3.json`, 0.0000 m; the blend would put it 0.147 m off). The port: `PoseBlend.run`
  (`engine/pose_blend.gd`) at the end of `GroundPass.ground`, after LegIK, skipped with it for a rung-out fighter; its source
  `+0x20a0` is the array the pose step's turn (`MotionVM.next_array`, FUN_001df400) left as the last one (regressions
  `tests/test_motion_vm.gd` `_pose_blend_unit`, `tests/test_fighter_pose.gd` `_weapon_blend`). Until 2026-12-07 it blended at
  the pose's end, before the world step, toward its own last pose (`FighterPose.smooth`). Every slot's world matrix of the
  frame is already built, so each slot blends on
  its own: the slots 1 .. 31 through FUN_00101938 (rows x and y lerped, z = x x y, y = z x x, normalised; origin lerped). The VU
  normalise of a zero vector gives zero, so a slot whose lerped axes cancel is degenerate for that frame and recovers on the next.
  Slot 0, the placement, takes the same path only when both lerped rows keep |row|^2 >= 9.999998e-16 (FUN_001030d8); otherwise
  both matrices become quaternions (FUN_001004a0), are slerped (FUN_001006f0), the origin is lerped and the matrix is rebuilt
  (FUN_00101dd0). Around the blend the slots 0x17 .. 0x1f are converted (FUN_001023a8) and rescaled by the pose object's `+0x3c4`.
  This is the cross-fade a motion change shows. The mask covers all 32 slots and their weights stay equal [C capture: every one of
  the 15,743 blend frames of `motion_world1..6.json` and `nt_ring_vm2.json`]; the port still blends each slot by its own
  weight (`PoseBlend.run`); the weapon slots are placed before it (2.3).

**The root slot (1)** [C code; C on the captures]: its channel (type 0x13, FUN_001c39c8) gives a translation and a yaw. The yaw goes
to the layer's `+0x9c` (DAT_00426aa0 as this layer's own sampling left it, **before** the blend with the layers under it [corrected 2026-12-23: the port kept the blended yaw, and a
fighter thrown down turned on the ground while the throw's clip faded, `motion_pads4.json` set 3]; stored for every layer with a slot mask, also one whose clip has no root slot, which keeps the global as it was; `MotionVM.pose_yaw` since 2026-11-01, command 13 FACE(-1) reads it, `motion-commands.md`): root motion (FUN_001df050) moves it, and the translation's ground travel, into the fighter's
facing and position; that translation is turned by `yaw(base + layer +0x98)` before (FUN_001c39c8). The root's own rotation is `yaw(layer +0x94 + base)`, base = the clip header's `+0x10 & 0xf000` / 65536 (half
a turn on the throws' victim clips); the evaluator multiplies it into the root's two children, slots 2 (`mune1`) and 14 (`koshi`),
before the layer is blended, and resets the root to no rotation. **The pose root yaw** [C code; C on a PINE trace of 8000 fighter
frames, `work/captures/root_yaw_trace1.json`]: the sampler keeps two globals, DAT_00426aa0 = wrap(base + the sampled yaw) and DAT_00426aa4 = wrap(that + layer `+0x94`)
(wrap: `v - int(v +- 0.5)`, -1/2 -> +1/2); layer 0 sets them, a higher layer with slot 1 in its mask blends them by its slot-1 weight
`+0x18` (the old value unwrapped toward the new one), a layer without the root slot keeps them; at its end the evaluator stores them at
pose object `+0x570 / +0x574` = fighter **`+0x16f0 / +0x16f4`**, the root yaw that FUN_001e3778 adds to the facing (`+0x439c`, the
same frame: the pose step FUN_001df448 calls the evaluator first) and FUN_001d92c0 subtracts from the bearing (`06` 8.0.9;
`MotionVM.pose_yaw`). The trace shows `+0x439c - +0x43d4 = +0x16f4` on every frame, nonzero on 10 % of them (turning motions). The root's translation is scaled by the layer's axes `+0xa0..+0xa8`
and, unless the evaluator's flags 0x10 / 0x20 say otherwise, by the fighter's **hip scale** pose object `+0x3c4` = x of `momo_r` /
0.16 (`a5_parse.weapon_scale`: 0.96 .. 1.1 in the captures); a clip with header flag 0x8000 also scales the translations of slots
2..13 by `+0x3c0` (x of `mune2` / 0.13) and of slots 14..22 by `+0x3c4` [C code; not ported: no clip of the packs sets the
flag, `08-remake-plan.md` 5.2].
The **weapon slots** 23.. take their clip translation (in the frame of the parent byte's slot) times `+0x3c0` whatever the clip's
flags [C capture, 2026-10-30]: on `motion_world1.json` / `motion_world2.json` the ratio of the captured slot-23 local translation to
the clip's is `+0x3c0` for every fighter checked (Tira 0654 0.9408 with `+0x3c4` 0.96, 610 0.9506 with 0.97, 618 0.9409, 647 0.9312,
656 1.1; 1.0 where `+0x3c0` is 1, 643 with `+0x3c4` 1.03 included); the rotation part carries the weapon scale `+0x3c4` (model.md
5.5). The export multiplies the weapon joints' local translations by `a5_parse.body_scale` (`sc3_gltf.derived_tracks`); before, the
weapons stood up to 7 cm off and the free-running bout made contact a frame early (`08` 5.1).
The weapon slot is placed on its parent slot's **final** matrix, after the look and the hand IK have moved that bone [C capture,
2026-10-30]: Kilik 0627 (one staff held in both hands, hand IK on) in clip 0x5c on `motion_world2.json` set 15 has `buki_1` = the
final `te_r` x the clip local within 0.1 mm on frames 230 .. 250 while the hand IK moves the hand. A slot whose parent byte names
another weapon slot (23 .. 31: Night Terror's wing links, Ivy's whip) sits on that slot's final matrix in turn [C capture,
2026-12-06]: on `nt_ring_vm2.json` Night Terror's wing slots 25 / 26 and 28 / 29 are their parents' final matrices x one fixed
local within 0.1 mm on 460 of the 498 frames with the look turned (median 26 degrees; 0.507 / 0.858 in the parent's frame, whose
rows carry 1.15); the other 38 (up to 0.19 m off) are all frames of the pose blend (`+0x2098` set), which moves the slots
toward the last frame's matrices.
**The weapons are placed before the pose blend** [C capture, 2026-12-06]: every weapon slot is put on its parent's final
matrix, and then the blend moves it on its own toward its own last matrix, as any slot; it is not put on its parent's blended
matrix. A blended slot's unblended matrix follows from the blended one, last frame's and the weight (FUN_00101938 inverted:
the x row and the origin uniquely, the y row up to two roots). On `nt_ring_vm2.json` the four wing links' origins equal (the
parent's unblended matrix x the local) blended toward their last matrices within 0.01 mm on all 37 blend frames whose last
frame is captured and whose weight is below 1. On the parent's blended matrix they would be 9 .. 15 mm off in the median and up
to 0.22 m. Their rows can be compared only where a link's local rotation is the one of the unblended frames (about half of the
frames, 0.00000 there), since the links' local rotations change as the wings move. On `motion_world1..6.json` (summed over
the six captures, some bouts recurring across them) the test takes every weapon slot rigid to another slot: the same local
origin on the unblended frames just before and after a run of blend frames. Of the 1,881 runs whose frames are all captured,
313 hold a weapon slot rigid to a body slot and 688 one rigid to another weapon slot that follow this order on every frame and
not the other. No run holds a pair that follows only the other order (3,139 run and pair combinations against 0); the rest
fit both, or neither where the offset changes within the run.
The export carries each clip's weapon parent bones, body bones 0 .. 20 and weapon joints 21 .. 29 (`extras.sc3_clip_parents`,
`sc3_gltf.weapon_parents`); `FighterPose.finish` puts the weapons back on their bones after the look and the hand IK, a
parent joint before its children (`place_weapons`); the pose blend follows in the world step (`PoseBlend`, above).
**The layers blend a weapon's local in its parent's frame, each layer's own** [C capture, 2026-12-06]: on the 12 frames of
`nt_ring_vm2.json` whose upper layers weigh Night Terror's slots (none blending toward the last frame), every weapon slot equals
its parent's matrix x the layers' locals blended by the slot's weights within 0.0000 m, the wing links included, and Setsuka's
buki_3 on buki_2 the same on 33 frames of `motion_world4.json` (p90 0.2 mm). The port blends a body-bone parent's local from the
clips' `<bone>_local` tracks and a chained joint's from the two joints' body-relative tracks of each layer's clip
(`FighterPose.apply`); it took the joint's offset from the blended body-relative poses before, 2.7 .. 3.9 mm off the wing links
in the median (an [L] until then; regression `_chain_blend`). Both re-express each layer's local in the table parent's frame
first (2.2).

**The root in the game's arithmetic** [C code + capture, 2026-12-23; B03 0x1c39a0]. The channel holds shorts: a clip's stored frame k is
three translation shorts and a yaw short, every 1, 2 or 4 frames (header flags 4 / 8). At time t the evaluator takes the key at or
before t / step and the next one (FUN_001c3790; the last key alone), then
* the translation: the two keys' lerp on the shorts, p - p w + q w (FUN_00103050, VU0), times the unit 0x3a83126e or 0x3883126e
  (FUN_00102ed0), turned about y by the quaternion of base + layer `+0x98` (FUN_00100438 on the axis (0, 1, 0), FUN_00102fb0);
* the yaw: base + q w + p (1 - w) on the FPU, p moved by a turn when the keys lie more than half a turn apart, then wrapped.
Root motion (FUN_001df050) takes each player's difference of two such samples through the layer's axes, its weight and the rows of
Rz Ry Rx of the facing (FUN_00101638, FUN_00102f60). A turn by 0 is not the identity there: the VU programs' cosine of 0 is
0x3f800001. The EE's rules hold throughout: add.s, sub.s, mul.s and every VU0 operation round toward zero, div.s and sqrt.s to the
nearest, and there are no denormals: a result below 2^-126 is a zero with its sign (a halved speed 0x80a1580b gives 0x80000000).
Port: `engine/root_keys.gd` (`RootKeys`: the shorts come back exactly from the imported clips, all 1,890,894 translation and
630,298 yaw shorts of the packs), `VuTrig.turn_y / euler_rows / rows_mul`, `MotionVM.layer_root / root_motion`; `tests/test_ee_exact.gd`.
Against the game (`SC3_WORLD_POSES`, `EXACT_WORDS`): the positions, average moves, speeds, yaws and layer weights equal the captured words
bit for bit on every step of `stats_pads1` (4668 of P1, 4570 of P2) and `shake_slams1` (2196, 2044) without a body push, but the
frames read late and four landings where a foot stands within a float's error of the floor. On the frames of a body push the
positions part by a median of 0.1 .. 0.5 um and 18 um at most, since the push reads the posed arrays, which the port computes
in the engine's floats (`06` 8.0).

**The pose's arithmetic** [C code + C capture, 2026-12-24]. The body stands on the root's height by the same sums: shorts x unit x the layer's axis scale
(FUN_00102f90) x the hip scale (FUN_00102ed0), the layers blended by FUN_00103050; the body's turn is FUN_00100438's quaternion; the placement is Rz Ry Rx
of (0, facing, 0) (FUN_00101638), whose two cosines of 0 make its rows 1.00000024 long. The port takes these from `RootKeys`, `VuTrig` and
`FighterRig.placement_basis`, and samples a clip on a whole frame at that frame's key (`FighterPose.rot_at`, `pos_at`): the glb's key times are float32
seconds, up to 1.4e-5 frames off, and Godot's interpolation mixed that share of the next key in. The bones' own rotations and offsets stay in the
engine's floats. Over the first 1,045 frames of `ai_exact6` set 4 the worst body slot is 0.0036 mm off, 0.0114 mm before.

What the bones' rotations would take [C code; C capture, 2026-12-24, a trial on slots 2 and 14, not in the port]: a key's quaternion from its shorts x
2^-16 (FUN_00103240, FUN_00100438 on program 7's sines), times the root's yaw quaternion for the slots 2 and 14 (FUN_00100298, VU0), a layer of
weight 1 normalised (FUN_00100380: vrsqrt, cut), its rows FUN_00101dd0 (the sums of products times 2, from 1), the parent's rows and the placement's
(FUN_00101098). Then the leg part FUN_001c76a8 takes every matrix through the placement's inverse (FUN_00100ff0) and through its rows once more, which
leaves the y row of a standing body 6 x 2^-23 longer than 1 (the root slot's y is 0x3f800006). Taken in these steps the rotations equal the game's words on all 106 matrices
of `ai_training3` where no other layer weighs in and the look rests; without the last step they part by up to 6 units of the last place. The look, the blends between keys and layers and
the hand and leg IK were not tried.

**Extra layers** blend only the slots their clip stores (the layer mask & the clip's slot mask, FUN_001c37b8's return; 7,169 of 12,580
clips lack some body slots, mostly the toes 16 / 20). A player clip id with **bit 15** names a clip of the opponent's pack (the
layer's `+0` is the opponent's pack: the throws' victim plays the thrower's clip). While pose object `+0xf24` (fighter `+0x20a4`)
points at a matrix - command 56's **anchor** `+0x43e0` (slot 2's rotation times slot 0's transposed, the axes turned: `motion-commands.md` 3) - the root slot takes that matrix's rotation (its translation stays the
layers').

**The look** (FUN_001c4eb8, after the layers and before the hand IK; target and switches from FUN_001e50b8 in the fighter's 1ST task)
[C code; C on the captures]: the upper body and the head turn toward a target, by default the opponent's head (slot 5 of the
opponent's current matrix array; value 7 chooses: 0 off, 1 when the fighter stands free (FUN_001e4f20), 3 while the opponent is
active, 5 / 6 a slot of the own / the opponent's array, 2 the camera), eased by 0.6 a frame into fighter `+0x44f0` and copied to the
pose object `+0xbf0` (P1 reads P2's matrices of the last frame, P2 reads P1's of this frame: the pose is evaluated in each fighter's
own task); on = status flag 0x17 (`+0xc00` / `+0xc02`). Off zeroes the turn state at once; the tilt waits 5 frames (`+0xc14` up to
`+0xc10`). The target direction d (from the head, only when its horizontal part exceeds 0.1 m) makes the frame (d, z x d, d x (z x d))
(z = the head's z axis), read in the head's frame by the Euler split FUN_00101e48: yaw `e2 = atan2(M01, M00)`, tilt = the elevation
of the head's x axis - `e1` (beyond 70 degrees of e1 the split FUN_00102248 after turning the head's x axis onto d). The yaw keeps a
hysteresis at +-1/3 turn (`+0xc18`); yaw and tilt are scaled by `+0xc0c` (blend channel 13, fighter `+0x2630`) and eased:
`state += clamp((goal - state) rate, +-max)` (`+0xc1c` yaw, `+0xc20` tilt clamped to -0.0458 .. 0.111 turn; rate `+0xc04` = 0.2 x 65 /
weight, max `+0xc08` = 1/24 x 65 / weight, the weight in kg from the fighter-info struct, `04-content-tables.md` 2.3, FUN_001d6918).
The yaw Y spreads over `mune1` 0.167 Y and `mune2` 0.167 Y (each kept within 20 degrees of its parent, measured for `mune1` against
`koshi` turned half a turn about z; the excess moves on), `kubi` 0.4 Y (32 degrees) and `atama` 0.266 Y (48 degrees), as turns about the
bones' own x axes (the head about z, FUN_00101178 / FUN_001013e8 = Rx / Rz); `koshi` takes `mune1`'s turn back. The legs hang on `koshi`
and turn with it, but not their ankles: the evaluator FUN_001c5f00 keeps the ankles' places (slots 17 / 21, DAT_00426a80 / 0x426a90) as the layers
left them and, when the look returns 1, solves the chains 2 / 3 back onto them (FUN_001c5900, weight 1, flip: the feet keep their rotation under the shins),
all before the world step. So the matrix array the plant, the body push and the stage push read holds turned hips and knees and unturned
ankles [C code; C capture, 2026-12-23: `shake_slams1.json`, the knees of the stage push's points, and every leg slot 15 .. 22 after the leg pass
equal (p90 0) on 4,710 frames; corrected: the earlier text left the whole legs unturned in the array and had the leg pass FUN_001c76a8 turn them, which gives the same
final pose, `motion_world4.json`, but knees up to centimetres off in the pushes]. Port: `FighterPose.look` (`LOOK_LEGS`). A negative tilt T bends
`mune1` / `mune2` by -T / 4 about z; `kubi` takes -0.6 T, `atama` -0.4 T about y (both halved when T < 0). The eyes' target (value 8,
`+0x44c0`, eased by 0.3) drives the look of the eye bones (`engine/face_pose.gd`, `model.md` 5.7).

The runtime (`remake/engine/fighter_pose.gd`, `FighterPose`) samples the layers the motion-script VM leaves
(`07-fighter-state-and-move-system.md` 6.5 - 6.7) this way (base turns, slot masks and the opponent's pack from the motions glb's
`extras.sc3_clip_yaw` / `extras.sc3_clip_slots`, the hip scale from `momo_r`), runs the look after it and the pose blend in the world step; with
`--vm=off` the viewer plays single clips and jumps at a clip change. Checked against the game (`remake/tests/test_fighter_pose.gd`,
the first 8 slots of the matrix array over 6,777 fighter frames of `motion_attract3.json`): placement and root exact (root height
exact at p90), the rotation of `mune1` .. `atama` exact at the median and within 0.007 .. 0.033 (p90, basis column distance) on
single-layer frames, exact up to p90 with extra layers (but `kata_r` 0.010); the look cuts the p90 by three. The rest: the capture's
gaps (the look's eased state), the bone offsets of the pack's skeleton (positions of slots 3+), the hand IK (slot 7).
Rerun on 2026-12-07 (the ports since): 5,737 single-layer frames, `mune1` .. `atama` within 0.0012 .. 0.0077 at p90, `kata_r`
0.0146, every median 0.0000. Where the capture holds the look's state (fighter `+0x1d90` .. = pose object `+0xc10` ..: `nt_ring_vm2.json`, `motion_world*`)
the check starts each frame's look from the frame before's state: on `nt_ring_vm2.json` (only 234 of its 899 frame pairs
consecutive, the others 2 .. 5 frames apart) the 402 single-layer frames then have `mune1` .. `kata_r` exact in rotation at the
median and p90, where the check's own eased state, carried over the gaps, left `kubi` / `atama` 0.0082 / 0.0115 off at the
median [C capture, 2026-12-07].

**Loading the clips** [C, 2026-10-18]: the motions glb keys are the stored frames at 59.94 per second (every frame, or every 2nd /
4th on the reduced-rate clips), and the engine blends two stored frames linearly (2.1). Godot resamples every track on load at its
`bake_fps` (default 30: `GLTFDocument.generate_scene`, the importer's `animation/fps`) and drops the tracks whose keys never change
(`remove_immutable_tracks`): a full-rate clip then plays every odd frame as the lerp of its neighbours (2..5 mm of root motion a
frame, the same on the bones), and a bone held at its rest by the clip lost its track. `FighterPose.load_glb` (tests) and the
importer defaults of `remake/project.godot` / `remake/assets/*.glb.import` (`make import`) now load at 59.94 keeping every track;
before that the check above read 0.0002 at the median and 0.013 .. 0.025 (p90) with extra layers, and the world-step check of
`06` 8.0 counted twice the position misses. **The importer's animation optimizer** [C, 2026-11-27; corrected: the imports were
taken to keep every key]: the scene importer also runs Godot's optimizer on each AnimationPlayer (`optimizer/enabled`, on by
default, velocity and angular errors 0.01), which drops the keys whose removal stays under those errors: the select's clip 77
(a2/0037's 4k + 6 of Zasalamel, 0x72) kept one root key of its 38 (the root's z steps of 62.5 um every 4 frames, a creep of
15 um a frame in the game), so the viewer's fighter stood where the game's crept on, and every imported clip lost its small
steps the same way (the tests' `load_glb` never ran the optimizer). The importer defaults and `make import` now set
`_subresources` = `{"nodes": {"PATH:AnimationPlayer": {"optimizer/enabled": false}}}`; with it the captured walk back of the
select (`docs/04` 2.2.2) matches the game to 2 um, its creep included.

### 2.4 The weapon layer (pose layer 5) [C code; L where marked]

The "second motion layer" behind the parent bytes -2 / -3 is pose layer 5 (pose object + 0xb30 = fighter + 0x1cb0, right after the
five layers of 2.3). FUN_001e0448 points it at entry `fighter id` (fighter + 0x2324) of chunk 9 of the common KH11 set a5/0000
(`sc3_container_chunk(DAT_0042a380, 9)`, then the entry) when the weapon loader FUN_001dffb0 [B03 0x1dffa8] builds the weapon (the
WEAP file's or the CHAR file's chunk 9; the select's preview is the only other caller, B03 0x2678b8) [C code], so with the
+0x2324 of that moment: the remapped bosses' own ids and Olcadan's pick, set before his weapon file is asked for [C capture:
Olcadan's 2,269 / 2,262 frames of `motion_world4.json` / `motion_world6.json` point at the picks' entries 6 / 0x24, the first 8 /
11 of a bout, before his weapon file is in, at entry 0x25, the setter's id]: a motion pack of one 2-frame clip per fighter (60 of the 85 entries;
none for id 19) whose parent bytes and slots 25.. place the weapons, e.g. Mitsurugi (1): `buki_1` in `te_r`, `buki_2` on `koshi`;
Taki (3): four bones; Ivy (11): the chained whip. When layer 5 is set, the evaluator FUN_001c5f00 takes for every extra bone k whose
parent byte in the layer's clip being sampled is -2 or -3 the parent byte of the layer clip and samples the layer clip's slots
25 + 2k / 26 + 2k (mask `0x6000000 << 2k`) at the layer's time (+0x94 / +0x98; nothing found that sets them: frame 0 [L]). If the
sampled clip has flag 0x1000 and the layer clip lacks 0x100000, such a bone placed in `te_r` / `te_l` gets its local rotation
turned by the quaternion `(0, 0, +-0.2079, 0.9781)` (+-24 degrees about z, FUN_00100298: `q := tilt q`, so about the hand's z)
[C code; L that the record turned is the bone's local rotation]. A layer parent byte of -3 leaves the bone's local the identity:
it stands on its table slot (2.2) [C capture].
Export: `a5.weapon_layer_clip` + `sc3_gltf.weapon_layer` / `weapon_defaults(..., layer)`; `convert.py` passes a5/0000 and the
fighter id of the KH11 file (`a5.KH11_IDS`); the bones the layer does not place (and a byte -1, in
the game a skip: the slot keeps what it had [C code]) get the pack's most common placement, the export's own choice for a pose without the
motion VM.
These bake the body-relative tracks of the pack's own model; the runtime takes the bytes -2 / -3 from the playing fighter's entry,
since fighters share packs (style 0x15 plays a pack whose owner's layer holds buki_2 in te_l, its own leaves it on koshi):
`motions_0000.glb` carries every entry (`extras.sc3_weapon_layers`: id -> joint -> [slot byte, t before the size, q, tilt],
`sc3_gltf.weapon_layers_extras`), `FighterPose.use_layer(FighterMotion.weapon_layer_id())` scales it by the wearer's size.
**The remapped bosses** [C data + code]: Abyss (0x26) and Night Terror (0x27) play the packs of Zasalamel and Nightmare
(`sc3_motion_slot`, `04-content-tables.md` 2.2.1), but `+0x2324` keeps their own id, so the layer is their own entry.  Night
Terror's (0x27) places all seven kind-1 bones of his weapons (a5/0592 ..): `buki_1` in `te_l` (byte 13), the wing roots
`buki_2` / `buki_5` on `mune2` (byte 3) at (0.35, -0.18, -/+0.19), `buki_3` / `buki_6` 0.39 and `buki_4` / `buki_7` 0.66 down their
chains (bytes 24 / 25 and 27 / 28), the layer's values before the fighter size +0x3c0 (2.3; Night Terror's 1.495 = 1.3 x his weapon
scale 1.15, so the posed links, 0.583 / 0.987 m, are the weapon's bind links 0.507 / 0.858 m x 1.15, the scale his wing matrices
carry [C capture, 2026-12-06: the rows of slots 24 .. 29 on `nt_ring_vm2.json` have length 1.15]: mesh and bones agree);
Nightmare's (0x11) places `buki_1` alone.  Pack 0635 has 22 clips that place all seven themselves
(parent bytes 13, 3, 24, 25, 3, 27, 28; Night Terror's own moves [L]), the others take bytes -2 / -3, i.e. the layer.
Abyss's layer places `buki_1` exactly as Zasalamel's (byte 9, the same transform).  `convert.py` therefore exports the donor's pack
once more on the boss's model with the boss's layer, the KH11 file's id kept: `motions_0656_38.glb` / `motions_0635_39.glb`
(`a5_parse.boss_motions_name`), which the remake's fighters take (`ViewerCatalog.boss_pack`, the donor's file with a warning when
it is missing); Abyss's demonstration plays the donor's kata, Zasalamel's 657 (`sc3_motion_slot`'s s4 + 1 in mode 10), so that
file goes out on his model too, `motions_0657_38.glb` (`convert.py` `DEMO_BOSSES`: the bosses with a MODE DATA demonstration record;
Night Terror has none), `03-engine-and-game-flow.md` 2.3 [C code + data, 2026-12-10].  Before (until 2026-12-06) Night Terror played `motions_0635.glb`, exported on Nightmare's model, which has no
wing joints: his wings stood in their bind pose, in one line ahead of him, and looked huge.  Until 2026-12-06 too, the port
re-placed after the look and the hand IK only the weapon bones whose clip parent is a body bone, so a chained kind-1 bone (Night
Terror's `buki_3` / `buki_4`, Ivy's whip links) kept its pose before the look while its parent moved: with the look on, his first
wing links measured 0.603 / 0.631 m instead of 0.583 m [C port measurement]; now the links follow their parents (2.3).
On 0608 (Mitsurugi) 105 of the 424 clips take `buki_1` from the layer, 99 of them tilted
(`docs/samples/remake/viewer_0008_weapon_layer_tilt.png`: clips 8 / 12 before and after).

### 2.5 The hands (fingers) [C code, C on a PINE read (2026-10-19); L for the ease target]
The fingers (engine bones 30..44 right `oya` / `hito` / `naka` / `kusu` / `ko` 3 -> 2 -> 1, 45..59 left = matrix slots 0x20..0x3d)
are not in the body clips: the hand pack **a5/0002** (chunk 1, the container DAT_00523d30 loaded with FUN_001e7e38; 164 clips, mask
0x7fff, 25 shorts a frame, flags 0x10400 / 0x10404 / 0x10408) poses them with the channel table `0x4c33c8` = `(2, 6, 6) x 5`: per
finger an axis-angle (as the body's type 2) and two hinges about +Z (type 6, interpolated within half a turn); the rotations are the
absolute local rotations, the translations the bones' rest ones (the sampler's records `*param_1 + 0x1e0 / 0x2d0`). State: per hand
(0 left, 1 right) two entries at fighter `+0x41ac + 0x34 hand + 0x18 entry` (+2 shape, +4 clip, +8 time, +0xc length, +0x10 speed, +0x14
weight), played on the players `+0x20b0 + 0xb0 (1 - hand) + 0x58 entry` (+4 clip, +8 time, +0x10 mask, +0x18 slot weights).
**Shapes**: FUN_001e7e78 (motion command 40 `SET_HAND_SHAPE` hand, entry, shape, [weight half / 100]; FUN_001e7d18 at load: shape 0
weight 1 on entry 0, entry 1 off) takes the clip `PTR_DAT_00429be8[+0x2328][shape x 2 + hand]` (the executable's per-resource
tables of 36 shapes, `docs/data/hand_shapes.csv` from `tools/hand_shapes.py`; +0x2328 = the resource id +0x2322; Mitsurugi = 1:
shape 0 = clips 33 / 32), starts it at 0 with speed 1, sets the hand's 15 ease weights `+0x2190 + 4 slot` to 1 and `+0x2288` = the
previous matrix array (+0xb98). **Frame** (FUN_001e7ff8 in the 2ND task's tail, not for resource 0x3a): the entries' clocks advance
by their speed and wrap at the clip's length, the players take clip / time and the weight on all 15 slots (FUN_001c9978), the ease
weights become 0.9 x the previous (0 while the run frame `+0x4384` < 10); then **FUN_001c8b20** (on pose object +0xf28 = fighter
+0x20a8 with the current array +0xb94) samples both players of a hand, mirrors the left hand's rotations (quaternion x and z negated;
the left fingers' rest frames are the right ones mirrored the same way), blends them into the 15 slots by the slot weights (slerp),
eases every slot toward its rotation in the array `+0x2288` relative to the current parent by the ease weight, and composes the slots
under their parents. On a running game (resource 36) the right `hito3` / `hito2` locals are exactly clip 156's sample (axis-angle,
+70 degrees about +Z), the left ones the mirrored clip 153, and the hilt and the curled fingers lie on the hand's +y side, as in the
remake. Ported: `remake/engine/hand_pose.gd` (the ease toward `+0x2288` uses the remake's own record of the finger rotations of
the last three frames [L]), the clips and tables in `motions/hands_0002.glb` (`extras.sc3_hands`), the finger names in the fighter
glb (`extras.sc3_fingers`); `docs/samples/remake/viewer_0008_hands_off_on.png`.

## 3. Group table and groups [C]

Frames are stored in **groups of 8** stored frames (the last group has 1..8). The table at +0x1c is `u16 e[T/2]` with `e[0] = T` (the table's own size in
bytes): the number of groups is `T/2`, and group g starts at `0x1c + e[0] + ... + e[g]`; the **last group has no size entry** (it runs to the clip end).

Group content (`decode_group`, engine `FUN_001c3368`):

1. **Key frame**: `S` raw little-endian s16 values (frame 8g).
2. If the group has more than one frame: a **Huffman length table**: 18 x 4-bit code lengths (symbols 0..17), then `nframes-1` frames of `S` symbols each.
   The bit stream is MSB-first over the bytes in memory order (the engine reads big-endian 16-bit words; the stream starts right after the key frame).
3. **Canonical code** (FUN_001c2fa0): let L = max length; walk lengths from L down to 1, and within a length the symbols in increasing order; the k-th code
   takes the next free value in an L-bit left-aligned space (so the longest codes get the numerically smallest values). Decode: peek L bits, take the entry with
   the largest base <= value, consume its length (`huffman_table` builds a lookup table).
4. **Symbol -> delta**: `s < 4` -> delta = `s - 2` (-2, -1, 0, +1); otherwise `n = s - 2` (2..15) extra bits `b` are read:
   `delta = sext_n(b) XOR (-1 << n)`, i.e. `b >= 2^(n-1)` -> `+b`, else `b - 2^n` (magnitudes 2^(n-1) .. 2^n-1 and their negatives).
5. **Second-order DPCM**: per channel `acc[c] += delta` and then, after the frame's S symbols, `value[c] += acc[c]` (all arithmetic wraps at 16 bits). `acc` starts at 0 at the key frame.
   So the stream codes the *change of velocity* of every channel - smooth motion costs about 1 bit per channel.

**Validation [C]**: for the 54 KH11 packs, **11,901 clips / 755,219 playback frames / 66,418 groups**: the bit position at the end of every non-final group is
within 0..15 bits (the 16-bit pad) of the next group start in **66,418/66,418** groups (the histogram of the residue is flat over 0..15, as expected from the
padding), `S == sum of slot shorts` in 11,901/11,901 clips and the group frame counts add up to `stored` in 11,901/11,901. The decoded channels are smooth
(e.g. clip 6: `-8311, -8935, -10001, -11186, -12338, ...` in successive frames) and pose a textured model into a correct standing figure
(`docs/samples/a5/a5_0008_pose_clip006.png`). Speed: 1.5 s for the 424 clips of 0608 in pure Python.

## 4. Channel slots and types [C for the table, L for the bone mapping]

The type table of the engine (EE `0x4c30b8`, indexed by slot; `SLOT_TYPES` in the tool):

| slot | type | shorts | meaning |
|---:|---:|---:|---|
| 0 | 0x12 | 0 | none |
| 1 | 0x13 | 4 | **root**: translation x, y, z (units 1e-3 m, or 6.25e-5 m with flag 0x4000) + yaw (1/65536 turn, wrapped to +-0.5 with the neighbouring frame) |
| 2..22 | 2 | 3 | **rotation** (axis-angle, section 5) of body bones 0..20 (`slot = bone + 2`), except slots 8, 12, 16, 20 which are type **6** (1 short: angle about the local +Z; = the hinge joints `ude_r`, `ude_l`, `hiza_r`, `hiza_l`) |
| 23, 24 | 0x14, 0x15 | 3 each | **hand IK targets**: position of `te_r` / `te_l` in the frame of `sakotsu_r` / `sakotsu_l`, translation units (globals 0x426a60 / 0x426a70) [C, see below] |
| 25, 27, .. 41 (odd) | 3 | 3 | translation (x, y, z) of extra bone 21+k (k = (slot-25)/2: `buki_1`..`buki_9`), in its parent's frame (2.2), translation units |
| 26, 28, .. 42 (even) | 0x16 | 3 | rotation (axis-angle) of the same extra bone |
| 43, 44 | 3, 0x16 | 3 each | a tenth pair in the table; the evaluator has matrices for bones 21..29 only [L] |
| 45.. | 0 | - | end of the table (the evaluator stops at a type-0 slot whose mask bit is set) |

Slots 23/24 do not occupy a channel record (the evaluator steps back one record), slot 25 writes the translation and slot 26 the rotation of the
same record, so the pairs 25/26 .. 41/42 fill the records of bones 21..29 [C, FUN_001c39c8]. The two vectors of slots 23/24 are scaled by the fighter
size (+0x3c0 = x of `mune2`'s translation / 0.13, FUN_001c4a48), transformed by the clavicle matrices (FUN_001c5f00) and become the targets of the
two-bone arm IK (FUN_001c5900, chains 0 / 1 of the **pose object**, its +0xc30) while the pose object's word +0xbe0, i.e. fighter
`+0x1d60`, is 1: the motion's own IK flag, the same that turns the weapons' walks through the hands (2.2), whatever the weapon. The targets are blended over the layers like a slot
(each hand's by the weight of its slot 9 / 13 where the layer's mask and clip have it) and taken through the `sakotsu` matrices as the look left them [C code; C capture, 2026-12-23:
`shake_slams1.json`, elbows and hands equal on 790 of the 791 unblended frames with the flag; corrected: the gate was given as the weapon model's count of kind-1 bones
(FUN_001ca468; 1 on 176 of the 322 character files), then as the fighter's own `+0xc30`, status value 0x2b: both mixed up the pose object's offsets with the fighter's, and
"Mitsurugi never runs it" was wrong]. The chain table DAT_004c3400 (8 x {end, mid, root,
flip} matrix slots = bone + 2) holds the arms `te_r ude_r kata_r` / `te_l ude_l kata_l` and the legs `ashi momo hiza` (flip 1, their weights stay
0 here); lengths `+4` = |bind translation of the end bone| (forearm), `+8` = |of the mid bone| (upper arm), recomputed at every model load. With
weight 1 (else 0) FUN_001c5900 per chain: T = lerp(hand, target, w); the bend plane's normal is the elbow's z axis (negated when flip); frame
F = (D/|D|, |z x D|, D x n) at the shoulder, D = T - shoulder, clamped to the reach `l_end + l_mid`; elbow = F (x, y, 0) with
`x = (|D|^2 + l_mid^2 - l_end^2) / 2|D|`, `y = sqrt(|l_mid^2 - x^2|)`; the shoulder's rows become (u, n x u, n) with u toward the elbow, the
elbow's (v, n x v, n) at the elbow with v toward T, the hand moves to `(l_end, 0, 0) x elbow` keeping its world rotation (flip: its rotation
under the elbow) [C code]. A straight limb still bends: `l_mid^2 - x^2` is then a difference of two nearly equal products, and what the FPU's
rounding toward zero leaves of it goes under the root, so a leg whose foot lies out of reach stands with its knee 0.24 mm (shin 0.462 m, thigh 0.484 m) or
0.17 mm (0.4032 / 0.4224) off the line [C code; C capture, `ai_exact6.json`]. The port runs the reach, d, d^2, x and y in the EE's arithmetic on the
model's lengths (`HandIK.bend_at`, `HandIK.length`, which equal the captured words `+0x1db4 ..`), the turns in the engine's floats. The targets match the forward-kinematics hands within 5 cm (0008 / 0608 clip 0: slot 23 = (0.093, 0.267, 0.426) m
against (0.074, 0.268, 0.427) m in the `sakotsu_r` frame; fighter 0074 with the pack 0631, 34 clips: at most 4.6 cm; 0631 is Lizardman's pack, the pairing of that date was off by one after Hwang, `root-a5.md` 1). Port: the motions glb carries the targets
per clip (`extras.sc3_ik`), the fighter glb the size and the count (`extras.sc3_ik`), and `FighterPose.hand_ik` runs `engine/hand_ik.gd` after the look
(the clip browser, which has no motion flag, on fighters with one kind-1 bone, `FighterRig.hand_ik` [port convention]), before the springs (`--ik=off` turns it off; `remake/tests/test_hand_ik.gd`, the real check with `SC3_IK_FIGHTER` / `SC3_IK_MOTIONS`).

Evidence for `slot = bone + 2`: the one-short hinge slots (8, 12, 16, 20) are exactly four apart like the elbows/knees (bones 6, 10, 14, 18) of the skeleton
(`model.md` 5.1); the total `S` formula matches the header for 100 % of the clips; the resulting pose is a human figure. The extra (3, 0x16) pairs
(slots 25..42) are the weapon bones 21..29 (above). Masks seen: `0x07ffffff` (slots 0..26), `0x1fffffff`
(0..28), `0x01ffffff`, `0x7fffffff` and variants with holes, e.g. `0x1fbbffff` (slots 18 and 22 absent = no toe channels).

Other type numbers in the evaluator (`0xd, 0x11, 0x17` = translation / scale vectors with units 1e-3, 1/4096, 7.8e-6) are not used by the a5 slot table.

## 5. Channel value decoding [C for the formulas, from the engine]

* **Type 2 / 0x16** (3 x s16 = `a, az, el`, all in 1/65536 turn): quaternion `q = ( axis * sin(pi*a), cos(pi*a) )` with `a = a_raw/65536` and
  `axis = ( cos(el)*cos(az), sin(el), -sin(az)*cos(el) )`, `az = az_raw/65536 * 2pi`, `el = el_raw/65536 * 2pi`
  (`FUN_00103240`: spherical axis, `FUN_00100438`: half-angle quaternion; the engine's sin/cos take turns). Range of `a`: +-0.5 turn = +-180 deg of rotation.
* **Type 6**: 1 short, rotation about +Z by `2*pi*raw/65536`.
* **Type 0x13 (root)**: `(x, y, z) * 1e-3` m (or `* 6.25e-5`), rotated by the yaw quaternion about +Y; yaw is the fourth short in turns.
* **Type 3**: `(x, y, z) * 1e-3` (flag 0x4000: `* 6.25e-5`) metres added to the bone's translation.
* The local pose of bone i is `(q_i | t_bind_i)`; world = parent world * local, i.e. the bind translations come from the model bone table
  (`model.md` 5.1) and the animation supplies **only rotations** (+ root and extra-bone translations).
* The convention `q = (x, y, z, w)` as written gives upright figures; the conjugate gives garbage (checked visually, both on `0608` clip 6 with model `0008`).
  Axis conventions of the pose: **the body frame is the world frame, Y up** [C: with the root slot height added, the toe joints touch the floor
  (|y| < 0.15 m) in 93 % of the sampled frames of all 424 clips of 0608, against 7 % for the earlier "up = -Z" reading]; bones extend along local +X.
  (Corrected 2026-10: "up = -Z" came from rendering clip 6 with Z vertical - clip 6 is a knock-down pose lying on the floor, root 0.139 m.)

## 6. Pose export (`pose_world`, `cmd_clip`)

`python3 -I tools/a5_parse.py clip <motion-pack chunk file> <clip> out.csv` writes `stored_frame, slot, type, qx qy qz qw, raw shorts` for all channels
(`docs/samples/a5/a5_0608_clip006.csv`: 30 stored frames x 26 slots). Missing body slots take the bone's rest rotation (`model.md` 5.1/5.3; the
engine's default toe rotation -90 deg about Z equals the rest Euler of `tsumasaki`); helper bones follow their rules (`model.md` 5.3); root slot and the
extra translations are exported but not applied by `pose_world` (`sc3_gltf.derived_tracks` places the weapon bones, 2.2).

## 7. Pose packs in the CHAR files (chunk 4, sub-chunk 0) [C framing, C layout (2026-10-19)]

**Decoded** [C code; C data]: the 22 clips are the **facial expressions**, sampled by FUN_001cbb98 with the channel table
`0x4c3500` (50 entries, one per mask bit): `0x17` translation (shorts x 7.8125e-6 m, `x 1e-3` with the interpolation flag), `2`
axis-angle rotation (as the body's type 2), `0x11` scale (/ 4096), each into the next of the 26 face records (face bones 60..85 =
matrix slots 62..87), and `0x18` (no data) steps back one record, so the next channel adds to the same bone: records 0, 1, 4, 5,
7..9, 12, 13, 15 (miken / mayu / mabuta_un / hoho / chobo) translations, 2, 3, 10, 11 (eye, mabuta_up) rotations, 6, 14, 16..23
(bikon, the mouth) both, 24, 25 (bero1 / bero2) rotation and scale (`a5_parse.FACE_TYPES` / `face_poses`, glb
`extras.sc3_face_poses`). The records are absolute local transforms: pose 0's bikon_r (record 6) is the bone table's rest pose. The
selector (sub-chunk 1, fighter `+0x4304`) maps 128 expression slots to the poses (`& 0x7f`).
**The trigger** [C code]: the fighter's face controller at `+0x4630` (init FUN_001d3210 when the model is ready, frame FUN_001d3338 in
the 2ND task's tail, timers FUN_001d3c90 at its end) fills the five face layers `+0xef0 + 0x80 k` (+4 pose, +8 time, +0x10 mask
of the 26 slots, +0x18 weights): layer 0 the expression - selector[DAT_00426ae8[id]], the id from the fighter's state
(FUN_001e4ca8: 1 neutral, 5 win / ring-out, 6 attacking, 3 / 4 / 0xe / 0x12 / 0x14 lying by fighter, 2 / 4 when the opponent's round
is over, 0x26 / 0x27 for fighter 0x23) or motion command 1003 (`SET_EXPRESSION`, `motion-commands.md`; run for a ready fighter, 10549 uses in the packs) [corrected 2026-12-26: the port
left the command out, so only the state's expressions showed; with it both fighters' selector slot `+0x4634` equals the game's on every frame of
seven free bouts, without it 104 and 318 fighter frames of `motion_pads4` sets 1 and 2 differ: `SC3_FREE_FACE=1`, `test_motion_vm.gd`] [C capture]; layer 2 the shut eyelids
(selector[11..13] by the blink mode) on mabuta_up / mabuta_un by the blink value (rising 0.2 a frame from a random wait of
-(8..40) to 1.5 and back, a double blink by a random bit; taus88) but never less than 1 - the eye openness `+0x466c` (motion
command 64, FUN_001e5068: 0.5 lying, 0.7 the opponent lying); layer 1 selector[0] on the brows and layer 3 the mouth shape
selector[shape + 0x16] by the voice's lip sync (FUN_002844c8 over the side's lip-sync channel, weight = the level;
`05-rendering-audio-ui.md` 5.4, ported: `remake/engine/lip_sync.gd`) [corrected 2026-10-19]; layer 4
selector[+0x4660] by `+0x4664`, which command 1026 sets (FUN_001d4148: the id's selector slot and a weight) and the next expression clears
[C code, C capture, 2026-12-26: `1026,3,13516` and `1026,3,0` forced in attract bouts give slot 38 at 0.2998 and 0, as the port;
`sprite_calls1.json`, `sprite_calls3.json`; corrected: "by `+0x463c`"]. Layer 0 takes the rest weight of each group. Ported: `remake/engine/face_ctl.gd`.

22 single-frame clips per CHAR file (264 bytes each; 309 files -> 7,539 clips): mask = `0xffffffff` + `0x3ffff` (50 slots), `hlen = 228` (114 shorts), `T = 2` (one raw group, no deltas).
An earlier analysis, superseded by the decoding above: the 114 shorts do **not** follow the body type table (`S` mismatch). They look like 38 triplets: ~26 axis-angle rotations (angles of 0.25/0.33 turn
such as `21845, -8192, 6419` = 120 degrees about (1,1,1)), left/right mirrored translation triplets (`-1848,-4239,10693` / `1846,-4243,10693`), more rotations, and two
`4096, 4096, 4096` scale triplets (type 0x11, 1/4096 units) at the end [L]. 7,539/7,539 parse as raw frames; semantics (facial expression / hit-reaction poses; the file also carries `ENVCAM` ...) not
decoded. A table with 38 consecutive `(3, 0x16)` entries exists in the executable at `0x4c30ee` and is the only candidate for this layout that sums to 114 shorts.

Further reading (2026-10) [C data, L roles]: the 22 poses differ from one another in a few triplets only (0 and 9, mirrored left / right, in
their third short; 12), so they are **facial expressions**: the CHAR model has 26 face bones of kind 3 (indices 60..85: `miken`, `mayu`,
`eye`, `mabuta_up`, `mabuta_un`, `hoho`, `bikon`, `chobo` per side, `kuchi_up(_r/_l)`, `ago`, `kuchi_un_r/l`, `kuchi_r/l`, `bero1/2`),
and the triplets look like 9 right-side, 9 mirrored left-side and 8 centre rotations, 4 translation pairs (mirrored) with zero slots between them,
two rotations and two `4096` scale triplets. Chunk 4 sub-chunk 1 (128 bytes) is a selector: bytes `0x00..0x15` pick a pose, a byte with bit 7
repeats the pose of its low bits (`00 01 02 80 80 .. 03 04 05 83 83 ..`), i.e. 128 expression ids onto the 22 poses. The flag word is 0x12000
(not 0x8000), the known calls of the sampler FUN_001c37b8 use the body tables 0x4c2fb0 / 0x4c30b8 / 0x4c30e8 only, and the code that
reads chunk 4 was not found; the slot -> bone map of the triplets and the trigger of an expression stay open (a breakpoint on the chunk
in the emulator would answer both). [superseded 2026-10-19 by the decoding above: FUN_001cbb98 samples them with table 0x4c3500.]

## 8. What the clips contain (KH11)

A KH11 file's pack holds the full move set of one fighter (e.g. 0608: 424 clips = idles, walks, attacks, hits, throws, wins), indexed by the move scripts
in chunk 0 (`root-a5.md` section 4). Names are not stored (the chunk-2 name lists describe camera tracks only).

## 9. Open questions

1. ~~Playback rate~~ **closed** (section 2: one playback frame per 1/59.94 s tick); the flag 0x2000, the low 12 bits of the u16 at +0x10 and the byte +0x1b are read by no code (2.1; 0x8000: 2.1, 2.3; 0x1000: 2.4; the high nibble of +0x10: 2.3; +0x12..+0x1a: 2.2).
2. ~~Default (rest) values of slots absent from a clip, the extra-bone slot mapping (25..44) and the weapon-slot vectors (23, 24)~~ **closed**
   (`model.md` 5.1 rest rotations; section 4: pairs 25/26.. = bones 21..29, slots 23/24 = hand IK targets; 2.2 parents); the second motion
   layer behind the parent bytes -2/-3 is the weapon layer of 2.4 (closed 2026-10-18). Closed 2026-10: +0xbe0 (section 4); 0x4c3220 / 0x4c3260 are the toes' defaults [C code]:
   FUN_001c5f00 fills channel records 18 / 22 (0x30 bytes each: rotation, translation, ...) of `tsumasaki_r` / `tsumasaki_l` with the
   rotation -1/4 turn about z (= their rest `ext`) and the translation `(0.096, -0.132, 0) x +0x3c4` (the hip scale) before the clip, whose
   slots 18 / 22 (type 6) only rotate them; the bone table says (0.1, -0.13, 0) on 0008, so the engine's toe sits 4 mm off it. The fighter
   export uses the evaluator's value (`a5_parse.bone_translation`).
3. ~~Root motion units~~ **closed** (flag 0x4000 table entry, section 5); ~~the sign convention of the yaw and how the engine combines it with the character facing~~ **closed** (section 2.3, "The root slot").
4. ~~The pose pack layout of section 7~~ **closed** (section 7). (The a3 scene packs use the same slot table: verified, see the header.)
