# Archive 3 of `root.olk`: event-scene packages

**Key finding: archive 3 does not contain playable characters.** Its 90 files are *event scenes*: the 24 character
endings, rival ("因縁") pre-fight intros, boss entrances, "Lost Cross" events, two demo scenes and a few developer test
scenes. A scene = a camera/animation package; the fighters themselves are *not* stored here (they live in archives 4/5,
see `chunk-container.md`); a3 only stores the props, extra models, textures and sound effects that the scene needs
plus the scripts and cameras that stage them.

Every file is a chunk container (`chunk-container.md`, parsed by `tools/chunks.py`). Status legend:
**[confirmed]** = verified by script on all files, **[likely]**, **[hypothesis]**.
Decoder/validator: `tools/a3_parse.py`; sound banks: `tools/mmp_vag.py`; textures use `tools/a2_gstx.py` + `tools/gsmem.py` (olk-a2; format in `gs-texture-pack.md`, sound bank in `mmp.md`).

## 1. Slot layout [confirmed]

`N = 20 + (number of parameter tables)` (20..28). Roles of the chunks:

| chunk | content | present in | section |
|---:|---|---|---|
| 0 | script (header + Shift-JIS scene name + byte code) | 90/90 | 3 |
| 1 | motion pack (compressed motion clips shared by the scene's actors) | 90/90 | 4 |
| 2..17 | 16 camera tracks; empty chunk, 256-byte stub or a real track | 487 real tracks, 306 stubs | 5 |
| 18 | nested container of 1..4 *model blobs* (props), each with embedded GS textures | 68 models in 33 files (the other files have an empty 128-byte container or an empty chunk) | 6, 7 |
| 19 | always empty | 0/90 | - |
| 20 | `mmp` SPU2 sound bank | 25/87 (absent in the 3 files with N=20) | 8 |
| 21.. | lighting / shader parameter table, 5760 bytes | 92 tables in 25 files | 9 |

The 90 files are 79 KB .. 1.77 MB (61 MB total); `a3_parse.py summary` parses **all 90 with zero errors**:
90 scripts, 90 motion packs (1448 clips), 487 camera tracks (293,954 frames), 68 models (528 GS uploads, 266
textures, all decoded to PNG), 25 sound banks (508 entries, 212 distinct samples), 92 parameter tables.

## 2. What a slot index means [confirmed for names, likely for grouping]

Slot indexes of the olnk directory are stable ids. The scene name is stored as a Shift-JIS string in the script header
(section 3). Slots come in 16-wide groups (`slot >> 4`):

| slots | group | evidence |
|---|---|---|
| 0x00 | test event | name `てすという゛ぇんと` |
| 0x01..0x25 | **character endings**, `slot == character id` | the script header's first actor is the slot's fighter for all 24 endings (table in section 3.2) |
| 0x30..0x33 | Lost Cross ending, two developer tests, Siegfried vs Nightmare | names |
| 0x40..0x4C | boss/mid-boss/event entrances ("Engetsu" = Tira, "Great Scythe" = Zasalamel, 3.1; Astaroth/Cervantes/Raphael "assault", new last boss ...) | names |
| 0x50..0x5C | Lost Cross events 1-13 | names `ロスクロ１..１３` |
| 0x60..0x6B | variants of 0x40-0x4C (alternate camera/script versions; same motion packs) | shared chunks, section 10 |
| 0x70, 0x71 | the two 0x40 events "for E3" (`Ｅ３用`) | names (E3 = trade-show build) |
| 0x80..0x92 | 19 **rival ("因縁") intros**, listed in roster order | names |
| 0xA0, 0xA1 | martial-arts demos (`演武`): Lizardman, versus | names |

Full catalogue: appendix A.

## 3. Script (chunk 0)

### 3.1 Header [confirmed]

```
u32 magic = 0x74564587      // bytes 87 45 56 74
u32 header_size             // 0x48 (89 files) or 0x40 (test scene a3/0000)
char name[0x20]             // Shift-JIS (cp932), NUL padded: the scene name shown in appendix A
u32 code_base      @0x28    // 0x258 in 88 files, 0x10258 in a3/0073, 0x708 in the 0x40-header test scene  [hypothesis: version/size]
u8  actor[4][4]    @0x2c    // byte 0 the fighter id (0 none, 0x84 / 0x8c a figure of its own), byte 2 its costume (0x10 the human's)
s16 weapon[4]      @0x3c    // per actor, -1 the costume's
u16 stage          @0x44    // 27 in 59 files, 39 in 11, 2 in 4, 4 in 3
u16                @0x46    // 0
byte code from header_size to the end of the payload (chunk is zero padded to 0x80)
```

The cast and the stage are read by B03's FUN_0028d7f0 (the event scene's set-up): per actor `sc3_player_set_fighter` with the
id, the costume and the weapon (actor 0 takes the human's costume and, at -1, weapon; an actor with id 0 is left out), then `+0x44`
into the word FUN_0028df78 loads the stage from (FUN_001e9318 in game mode 0x13, else FUN_001e9250) [C code, 2026-12-25; corrected:
earlier `char_id`, "variants: costume/prop asset ids" [H], "minus_one", "entry_count, meaning unknown"].  Only the endings and a
few entrances have casts of their own: 円月さん ("Mr. Engetsu", 0x40, 0x60, 0x70) is fighter 35, **Tira**, on stage 4, 大鎌さん ("Mr.
Great-Scythe", 0x41, 0x71) fighter 36, **Zasalamel**, on stage 2 [C data; the scene viewer's records below have the same].  The
rest hold a placeholder, fighter 1 four times on stage 27; a scene that plays between a mission's own fighters does not read it.
`tools/a3_parse.py` `parse_script` returns `actors` and `stage`.

**The console's scene viewer** (`FUN_002de010` of SLUS_212.16, table built by `FUN_002ddb38` from chunk 1 of its a2/0530) has the
same for the scenes 0x40 .. 0x6b, 0xa0 and 0xa1 [C code + data, 2026-12-25]: `u32 count` (28), records of 12 bytes `{u32 text id,
u16 scene (0 the fighter's ending), u16 the other fighter's id | costume << 8, u16 the human's fighter (0 the one picked), u16
stage}`, then 15 u16 record numbers per fighter id, the cells of his page.  0x40 Tira on 4, 0x41 Zasalamel on 2, 0x42 Astaroth on
10, 0x43 Cervantes on 19, 0x44 Raphael on 21, 0x45 / 0x46 Olcadan on 16 / 12, 0x47 Nightmare against Siegfried on 12 (0x6b the other
way round), 0x48 / 0x49 / 0x4a Zasalamel on 12, 0x4b Abyss on 18, 0x4c Night Terror on 25.

### 3.2 Character ids [confirmed]

| id | char | id | char | id | char |
|---:|---|---:|---|---:|---|
| 1 | Mitsurugi | 8 | Rock | 17 | Nightmare |
| 2 | Mina | 11 | Ivy | 18 | Astaroth |
| 3 | Taki | 12 | Kilik | 20 | Cervantes |
| 4 | Maxi | 13 | Xianghua | 21 | Raphael |
| 5 | Voldo | 14 | Lizardman | 22 | Talim |
| 6 | Sophitia | 15 | Yoshimitsu | 23 | Cassandra |
| 7 | Siegfried | 26 | Yun-seong | 34 | Setsuka |
| 35 | Tira | 36 | Zasalamel | 37 | Olcadan |

Ids 9, 10, 16, 19, 24, 25 and 27..33 have no ending here (unused / not in the arcade roster / other file groups). Lost
Cross has id 0x60 (96) in script 48.

### 3.3 Byte code: the KH11 motion-script VM [confirmed]

The body is **the byte code of the fighters' motion-script VM** (`sc3_mscript_run`, `../07-fighter-state-and-move-system.md` 6,
disassembler `tools/ee_motionvm.py`): one script from the end of the header, run with fighter 0 (the commands and queries then act on
the event block's actor, query native `sc3_mscript_query` takes `*(event block + 0x1c)` for fighter 0) [C code]. **Checked on all 90
scripts** (`tools/kh11_cmds.py --a3`, `tools/test_kh11_cmds.py` with `SC3_A3_DIR`): the control flow from `header_size` reaches every
byte of the body up to its trailing zeros and meets no unknown opcode [C data]. What the earlier reading saw fits it:

* `89 HH LL` / `8b HH LL` push an s16, `8a HH LL` loads a register / local, `19 01 NN` is `STORE local[NN]`, `25 nn cc` calls native
  `nn` with `cc` arguments, `28 HH LL` is the jump-if-zero whose target counts from the code start (as in a KH11 script from its
  start), `02` returns;
* `8b 0f a1 <args> a5 01 02 28 HH LL` is `PUSH 4001` ... `CALL native1 argc=2` (result pushed), `JZ`: **query 4001**, the event clock window (6438 calls,
  every scene): the blocks are timed steps of the scene, each run in the frame its time falls in (`motion-commands.md` 4, A10
  FUN_002906f0: the clock in 1/300 s at A10 0x41a890, `+0` now and `+4` the previous step, `t` frames = `5 t`; 0x7fff an open bound);
  `0xa1..0xb1` in the earlier reading are the low bytes of query / command ids 4001 .. 4017 (`8b 0f b1 25 03 01 02` = `PUSH 4017`,
  `CALL native3 argc=1`, `RET`).

The commands (108 distinct command / query ids) include the camera, sound, effect and fighter commands of the KH11 scripts and the
event family 4004 .. 4056: **4004 `SET_STAGE`** (code = stage | layout << 8: the endings and the last-boss entrances put their scene
on stages 3, 18, 25 .. 31, 33, 34, 36 .. 38, 40, 41) and **4010 `SET_ACTOR`** (slot, fighter id, variant, weapon: Abyss 38 / Night Terror
39 in the last-boss entrances) occur only in a3 scripts [C data + code]. **The arcade plays two a3 scenes, the Standard ending**
[C code, 2026-11-22; corrected: earlier "no a3 scene runs in the arcade"]: in the last battle the round end preloads **0x4b**
(新ラスボス死亡登場) or, against Night Terror, **0x4c** (ラスボス２死亡) (B03 FUN_001a7e10), and the match end's result 5 sets the event
id DAT_0041a6a0 to it, hands both fighters the scene's motion chunk and plays it in phase 0x19 under the event control until its
script ends or Start, then the staff roll (`../03-engine-and-game-flow.md` 2.4.1).  The other path does not run in the arcade [C code;
L that no third scene plays]: the battle load (FUN_00199238, A10 = B03) plays the a3 slot DAT_0041a6a0 instead of a stage when it is
0x40 or more (phase 0x16, `sc3_eventctrl`), scene 8's init (A10 FUN_001a7138) sets that word to 0xffff outside modes 0xf / 0x13,
and the arcade never stores those modes (`../03-engine-and-game-flow.md` 2.3; the other writers are the console event flows of modes
0x12 / 0x16, the ending above and the event code itself).  No character ending (0x01 .. 0x25) plays.  The KH11 scripts route on
the slot (query 4004, 2700 calls in 27 packs): the routing scripts that motion 0x1000 calls (Mitsurugi's 0608: CALL_SCRIPT 0x103e
once, 0x103f every frame) compare it with every scene group, 64 .. 76 (the ending's 0x4b / 0x4c among them), 80 .. 92, 96 .. 107,
112, 113, 128 .. 146, 160 and 161, so in the arcade only the ending's branches run [C data, 2026-12-08; corrected: earlier "64 / 73
/ 98 ... the ending's 0x4b / 0x4c are not among them"].

**The martial-arts demos** (`演武`, slots 0xa0 / 0xa1) [C data + code, B03, 2026-12-08]: complete scenes on the arcade DVD that the
arcade never plays.  **0xa1 対戦演武 is a versus demo of Kilik and Xianghua.**  Its script (no 4004 / 4010 / 4020: it sets no stage and
no actor, the bout's two fighters play it) at time 0 calls 5003 (2, 1, 512) (a no-op: the interpreter runs 5003 at argc 3 only,
`motion-commands.md` 3 "scene" [C code]), starts BGM 45 at the level 0.7 (4042), shows sides 0 and 1
(4008), sets the event byte `+0xc` to 0 and starts camera track 0 (chunk 2, 1351 frames); at 423, 811 and 1071 the byte becomes 1, 2
and 3, at 1351 the scene ends (4017): four sections of 423, 388, 260 and 280 frames.  Its motion pack holds the clips 3 .. 10 (0 .. 2
empty) of 423, 388, 260, 260, 423, 388, 280 and 280 frames.  The fighters' own packs play them, as the ending's (`../03-engine-and-game-flow.md`
2.4.1 "The ending's scene"): for slot 161 the routing above starts a per-fighter script (Kilik's pack 0627: 0x105b, Xianghua's 0629:
0x105c; the record numbers differ by pack) that, for the fighter ids 12 and 13 (query 4006), starts at the event clock's 0, 423, 811
and 1071 the motions of bank 3's clips 0x3003, 0x3004, 0x3005, 0x3009 (Kilik) or 0x3007, 0x3008, 0x3006, 0x300a (Xianghua), the
same choreography every time.  **0xa0 リザードマン演武 is one Lizardman kata danced by two fighters on one spot** [C data, 2026-12-08;
corrected: earlier "open: which fighter id 56 is and who plays clip 0"].  It holds four clips (0x3000 .. 0x3003: 1230, 500, 610, 120
frames) and one camera track of 1230 frames.  Lizardman's pack 0631 routes slot 160 (CALL 0x11cd, then 0x1053) on the fighter id
(query 4006): id 56 to the scripts 0x11ce .. 0x11d0, every other id to 0x11d1 .. 0x11d3.  Both sets start the clips 0x3001, 0x3002 and
0x3003 at the event clock's 0, 500 and 1110; only the second adds sounds (2000, the voice sequence 2015), floor dust (6016) and the
effect lights of 1010 / 1012 on bone 23, the weapon's (at 712 and 736) [C data + port run].  **The second set's sounds are one part
late** [C data, 2026-12-08]: they wait for frames of their own motion (query 8), but 0x11d2 (clip 0x3002) calls at its frames 17 ..
241 and 449 / 483 the weapon swings (SE 118 / 116), jumps (SE 39 at 204 / 238) and landing dust (both feet at 230 / 263) of clip
0x3001's moves: 0x3001's root rises at 200 .. 212 and 232 .. 244 and lands at about 228 / 262, its weapon peaks at 18, 39, 64, 83,
106, 133, 154, 183, while 0x3002 stands at 1.02 m over those frames; and 0x11d3 (clip 0x3003, which holds still) calls 0x3002's
(swings at 29 / 73, dust right / left / right at 75 / 93 / 111), where 0x11d1 (clip 0x3001) calls none: the three lists are turned
by one record, the still clip's empty list in 0x11d1, and 0x11d2's closing pose blend (command 14, 8 frames, at 483) falls 17
frames before 0x3001's end at 500, where three of Kilik's four 0xa1 records close theirs 18 .. 33 frames before their own clips'
ends (405 / 423, 355 / 388, 238 / 260; 0x11df at 100 of 280); 0x11d3's at 468 has no clip of its own to end.  With the routing's starts
at 0, 500 and 1110, the clips' own lengths, a side on that set sounds each part's moves one part after them, in any order of the
sides; the silent set has nothing to lag.  **The console's data has the same lists** [C data, 2026-12-08]: the KH11 tables of the
console's `root.olk` a6 that hold the routing (0598, 0612 and 1399 of the US disc image, the modified "Deluxe" one; build dates,
header `+0x04`, 2005-09-15 / 16 against the arcade's 2006-04-06, so the console's own files) carry 0x1053 byte for byte and
0x11ce .. 0x11d3 on the same clips with the same events; their only difference is 0x11d1's and 0x11d2's call on query 84 (script
0x3058 for the arcade's 0x3059), and the scene file a3/0160 is the arcade's byte for byte.  So the lag shipped with the console's
game [L: the image is a fan modification whose changelog swaps many fighters' costumes and movesets, Lizardman's 3p / 4p costumes
but not his moveset; the build dates say these files are Namco's], and the console's VM runs it on the port's timeline (below,
"Checked on the console").  Clip 0x3000 is started by neither.  The
scene's script at 0: 4008(0, 0) and 4008(1, 1) (side 1 drawn, side 0 not, weapon included), the event byte 0 and camera track 0; at
536: 4008(0, 1) and 4008(1, 0, 1), so side 0 appears and side 1's body goes while its weapon stays drawn (FUN_001e1c20's third
argument, the weapon word `+0x2338`, -1 = as the body [C code]); at 1230 the end (4017).  So the two sides play the same motions at the
origin, one shown at a time, and exactly one of them sounds: the scene is made for a pair (X, 56).  **Fighter id 56** is the info record
0x38 (B03 0x427678, the same bytes in the console's executable): age / height / weight 18 / 176 / 90 as Lizardman's, the aliases
`+0xa` / `+0xc` (motions, resources) 14, its own CHAR id `+0xe` 56, 26 variants, home stage `+0x12` 24 (Silk Road Ruin) and the class
byte `+7` 4, which the records 0x36 (CHAR 54, 26 variants) and 0x37 (CHAR 55, 4 variants) share: three Lizardman-type fighters on his
moves with bodies of their own.  The arcade's id-to-roster table covers the ids 0 .. 0x30 only, so it has no files for them;
`FUN_001d4540` gives 0x38 Lizardman's `MODE DATA` record [C data + code].  **Id 56 is scene side 0, Lizardman side 1, the stage 12** [C data +
code, 2026-12-25; corrected: open before, with Lizardman on side 0 and his home stage 10 as the port's pick]: the record 26 of the
console's scene viewer (3.1) has the scene 0xa0 with 14 as the other fighter, 56 as the human's and stage 12, and the human is scene
side 0 (`EndingScene.side_fighter`).  No fighter's page holds the records 26 and 27 (0xa1: Kilik the human's, Xianghua the other,
stage 22), so the viewer shows neither, and no other data starts 0xa0: the story mode's scripts (archive 0, chunk 0, one file per
fighter) name the scenes 0x40 .. 0x49, 0x4b, 0x4c, 0x60 .. 0x6b and 0x80 .. 0x92, and the 21 missions of archive 7 (chunk 5) 0x50 ..
0x5c.  On stage 12 the camera has the kata in the middle of the
floor's star, the waterfall's two statues left and right of it, and the altar behind it for the second fighter's part [C port
renders].  So Lizardman's own kata comes first, with its sounds, and id 56 takes over at 536.  When the second set's events fire says nothing of the
sides, as they lag their moves by a part.  In a bout none of them waits for its fighter's body (the lights of 1012 are of kind 0,
and only kinds above 2 with an owner follow its body's draw byte, `motion-commands.md` 5 "Hit effects"; the 1010 point hangs under
the effect root); in scene 0x2d (`DAT_0041a708`, a console-only scene) the floor dust of 6016 is made only while its fighter's body
is drawn (the `+0x22d0` object's `+0x69`; `sc3_cmd_exec`'s case 0x1780, B03 [C code]).  Kilik's 0xa1 records (pack 0627,
0x11dc .. 0x11df) end their lists within their own clips (at 405, 355, 238 and 100 of 423, 388, 260 and 280 frames), and those
checked fall on their own clips' moves: 0x11dc's jump sound (SE 39) at 372 on its clip's rise of 0.61 m (0x3004: none) and its
dust on its clip's steps, 0x11dd's jump sounds at 80 / 231 on its clip's rises of 0.19 / 0.30 m (0x3003 stands or drops there);
so the port's clip ids and query 8 hold for the a3 scenes, where 0x11d3's list of 0xa0 runs to frame 468 of a clip of 120 [C data +
port run, 2026-12-08].  **No
arcade path reaches either** [C code: every writer of the event id; L: no other path]: of
the five a3 loads (B03), `FUN_001945b8` and `FUN_00196318` take the slot from the `MODE DATA` pool (`+0x1012` / `+0x103e`), which only
a console scenario fills (`../03-engine-and-game-flow.md` 2.3), `FUN_00199238` and phase 0x17's `FUN_001ae800` the event id
`DAT_0041a0a0` (A10 0x41a6a0), which outside those mission paths the arcade stores only as -1 and as the ending's slot, and
`FUN_001a7e10` the ending's 0x4b / 0x4c.  **On the console** [C code, the US executable SLUS_212.16 of a modified ("Deluxe") disc
image, 2026-12-08]: the attract's `FUN_0019c2f0(1)` sets the slot 0xa1 (`DAT_004ed888`, the query 4004's word) in game mode 0x13 with
the fighters 12 / 13 and the stage 15 (the tenth argument of its battle set-up `FUN_001afa00`, on the stack: 0x19c3bc / 0x19c3fc;
corrected 2026-12-25: "the stage -1", which is the ninth, the second fighter's weapon), so 0xa1 is the console's attract exhibition;
the other writers of that word are the endings (0x4b, `FUN_0029f9b8`'s slot), the story mode's records (`+0x1012` / `+0x103e` of its
state `DAT_004ee43c`, filled by the opcode 0x12 of its scripts, `FUN_0018ed30`), the scene viewer and the missions of
Chronicles of the Sword (`FUN_0029e428`, the byte +4 of their event records), and no code holds the value 0xa0.  The remake plays both in the viewer (`--exhibition[=0xa0]`,
`remake/engine/ending_scene.gd`, the glb files `select/exhibition_0160.glb` / `0161.glb` of `tools/convert.py`), the scene from battle
phase 0x19's frame 0 as the ending's controller runs it.  0xa1: Kilik and Xianghua on stage 15 [C code + capture: an immediate of the console's attract, below]; the clips start at the phase frames 1, 424, 812 and 1072 and the end flag ends it at 1353, as the script's times say
(`tests/test_ending.gd`).  0xa0 (`EndingScene.EXHIBITION_SIDES`): side 0 runs the routing as
id 56 on the console's files ("The tail comes off" below), or without them on Lizardman's second costume (fighter_0081) with the
first costume's weapon, side 1's; side 1 as Lizardman (fighter_0080), on stage 12
(stage_0216); both play the clips from the phase frames 1, 501 and 1111, side 0 is drawn from 537 with side 1's weapon, only side
1 sounds, and the scene ends at 1232 (`tests/test_ending_viewer.gd`).  [C port, from the data; both timelines equal the console's,
below.]

**The tail comes off** [C data + code + capture, 2026-12-25; corrected: the port drew the second fighter with his tail on, "its own CHAR
and weapon files are not on the arcade's DVD" [H]].  This is what the second fighter is for: Lizardman swings his axe through his own
tail, and from the swap at 537 on the scene shows a body without one.  The console's roster gives the id 56 the CHAR slot 672 and the
WEAP slot 1267 of the sixth archive of its ROOT.OLK (1413 slots; the arcade's a5 ends long before) [C data, the "Deluxe" image].  The
image is a modified one, but the files are Namco's own [L; no unmodified disc to compare with]:
* the archive is one build of 2005-09-16: its 1,078 stamped slots rise from 13:39:11 to 13:41:16 UTC without a step back, 672 (13:39:51)
  and 1267 (13:41:04) in their places; the five slots without a stamp (315, 718, 719, 762, 763) hold the arcade's own
  Night Terror, Hwang and Li Long (bodies 0176, 0056, 0057, 0140, 0141: 99.9 % of their pieces of 64 bytes, half of 0057's), which the
  modification brought to the console [C data], so a file it put in carries no stamp [L];
* its own list of changes names Lizardman's third and fourth costumes and two of his weapons, and neither this scene nor a tail [C text];
* 33 of the body's 34 textures are those of the arcade's `fighter_0080`, 14 of the weapon's 19 are in the arcade's Lizardman files (the
  axe's and the shield's seven in weapon 0464, seven of the tail's in bodies 0080 / 0081) and two of the tail's in bodies 0170 .. 0173 [C data];
* the next seven slots, 1268 .. 1274, hold the same tail (3,871 .. 3,934 of the 4,327 pieces of 64 bytes the arcade's Lizardman files lack), so all
  eight weapons of the id have it, not the one the scene shows [C data];
* script 0 of the arcade's own pack 0632 addresses this file's weight words, 1 .. 4 of a table of five, by command 4050, which no
  weapon on the arcade's DVD has [C data];
* the files' own build stamps are Namco's: the bodies 672 / 673 / 680 / 681 of 2005-07-21, 08-21, 07-27 and 08-21, the weapons 1267 .. 1274
  of 2005-08-12 from 17:14 to 17:20, all before the archive's build [C data, 2026-12-25];
* the executable's weapon loader recolours a weapon for the id 0x38 alone, and the colour table of that weapon holds what the tails of the
  words 3 and 4 read and nothing else (`model.md` 1.2): the game's code expects a part in the body's colours in this file [C code + data; the executable
  is the same image's, so L for the disc as sold];
* two players' texts on the game as sold, neither about the modification, know the scene: a quiz asks whose weapon demonstration ends
  with his tail cut off by his own axe (FunTrivia 251041, "Soul Calibur III Warriors"), and the Soulcalibur Wiki lists a Lizardman with a
  cut tail for his exhibition ("Non-Playable Characters") [C text: that the console shows it; not that the bytes are the same].

What they hold:
* CHAR 672 (9 chunks: no weapon package) is the body of Lizardman's first costume with a black stump where the tail was, 673 his
  second costume's, 680 and 681 the same two for EDIT COLOR 1 / 2 (`model.md` 1.2), 674 .. 679 are empty;
* WEAP 1267 holds the axe on `buki_1`, the shield on `buki_2` (4 cm off weapon 0456's) and **the severed tail on `buki_3`**, skinned
  on ten nested springs `LIZ1p_SHIPPO01 .. 10__SWING` (`model.md` 5.6).  The clips 0x3002 / 0x3003 move `buki_3` themselves: at the hip
  to 545, up in the air (560 .. 600), on the floor from about 700 to the end, in front of the camera, while he looks round; the springs
  let the rest of it drag and settle.

The file holds **four tails in one place, one per colour of the fighter** [C data]: the draws' weights come from the words of its table
+0x44 (five pointers, the first null, the others to words of 1.0), each draw node's modifier naming its word by the address (op 3 on
the pointer, `model.md` 3.2; the draws lie in the order of the entries 2, 1, 3, 4).  Entry 1 is green with an orange belly, 2 grey with
spikes (the second costume's), 3 blue, 4 a purer green.  Script 0 of Lizardman's small pack 0632, his demonstration (game mode 10),
clears the four words by command 4050 and sets the one of his costume and colour number k (query 142): k = 0 -> 1, 1 -> 2, 8 -> 3, 9 -> 4.
**That demonstration is where the console cuts the tail off**: it plays the clips of this scene (records 0 .. 2 on 0x3001 .. 0x3003 from
the phase frames 0, 500 and 1110) on stage 24, in the attract with the weapon 1, WEAP 1268 (what the port shows), and its theatre gives it the id 56 for 14 and a random
weapon, 0 (WEAP 1267) in all the captured runs (`../03-engine-and-game-flow.md`
2.3 "The demonstration on the console").  Captured with the id 56 patched into the attract's table [C capture 2026-12-25,
`console_enbu_tail1.json` / `console_enbu_tail2.json`, `tools/console_capture.py patch --step2 --demos 56`, twelve runs]: all four words
1.0 while it loads, then (1, 0, 0, 0) for k = 0 and (0, 1, 0, 0) for k = 1 to the end, and the shots show one tail in the body's
colours.  The theatre itself [C capture 2026-12-25, `console_theatre1.json` .. `console_theatre3.json`, fourteen runs of his]: (0, 0, 1, 0) for k = 8 and
(0, 0, 0, 1) for k = 9 as well, on the bodies 680 / 681, in the edit colours.  Those two tails are recoloured with the body: the weapon's colour table
(`model.md` 1.2) holds the palettes and constants of the words 3 and 4 alone.  The console mixes the weapon anew for each k; the port's one
file per weapon has the third tail in the colour of k = 8 and the fourth in that of k = 9, the only ones that ever show them
(`console_assets.COLOUR_TAILS`).  Five of the file's 21 entries start with the draw-list op 0x0a (`model.md` 2.2), which no arcade file has:
the constants the recolouring writes.

The scene 0xa0 does not run that script: started by the patched image, it leaves the four words at 1.0, the four tails lie one over
another and the blue one shows with green patches [C capture + shots].  Neither a menu nor the attract of the console starts it [C code, above], so
this is the look of a path nobody finished, not of the game [L]; the port leaves the costume's tail alone there too (`EndingScene._one_tail`,
the remake's own step) [corrected 2026-12-25: "the blue one with green patches is what the console shows", which the port copied].

`tools/console_assets.py` (`make console-assets CONSOLE=<image>`, then `make import`) takes six files from an image of the console's
disc, CHAR 672 / 673 / 680 / 681 and WEAP 1267 / 1268, the last two bodies and tails recoloured, each tail a node of its own (`extras.sc3_weapon.weights`; `WeaponAttach.WORD`,
`FighterRig.show_drawn`); `EndingScene.CONSOLE_SIDE` and Lizardman's demonstration (`EnbuDemo.files`: `--demo=14`, `--demo-reel`,
`--console-attract=all`) use them when they are there; the attract shows the costumes 0 and 1 as the console's does, `--fighter=res://assets/console_fighter_0680.glb`
or `_0681` with `--demo=14` the edit colours.  The demonstration equals the twelve captured runs of the attract and the theatre's fourteen: P1's place within 0.4 mm
(99th percentile), the drawn eye within 2 um, the words, the stage and the length (`test_enbu_demo.gd` with `SC3_ENBU_CAPTURE`).  The scene's run against the console's [C capture,
`console_tail_swing1.json` and `console_tail_swing2.json`: two runs of one motion, 750 of the 761 frames read after the same pass equal to the
byte; `test_ending_viewer.gd` with `SC3_TAIL_CAPTURE`]:
`buki_3` and the tail's ten bones within 0.81 mm on the 695 frames read from 537 on, but for one of the first run (861, 22 mm), read as
the pass turned its arrays.  The phase's time ticks at the frame's head and the pass comes later: a quarter of the reads fell between the two and hold the
frame before's array, which the ring's index tells.  Three rules it took: the root's scale in the scenes' phases (`animation.md` 2.2, the evaluator's flag 0x20), a
spring reset that leaves the weapon's chains alone and the weapon's scale on the nested springs' stale axes (both `model.md` 5.6).

**Checked on the console** [C capture, 2026-12-08, taken again with the same result 2026-12-25: `tools/console_capture.py`, `work/captures/console_a1_1.json` /
`console_a0_1.json` and their shots].  The image is the fan-modified "Deluxe" one: its models are not the console's (0xa1's
shots show Kilik's 2p slot as Seong Mi-na with Kilik's rod and Xianghua's 2p as Soulcalibur II's Lizardman, as its changelog says,
which also gives Xianghua's slot another moveset), so the run checks the motion VM's timeline on the routing records, not what is
drawn [L: the models named by the shots against the mod's changelog].  Stock PCSX2 2.8.2 ran a copy of the Deluxe image whose ELF was patched so that every attract
step is the exhibition (`FUN_0019a5a0` returns 2, `FUN_0019a5b8`'s `DAT_004ed9a0` test gone) with the scene and fighters given as
`FUN_0019c2f0`'s immediates (a PINE write into the EE's compiled code kills PCSX2, as PCSX2x6).  The console's addresses come from
`tools/fn_align.py` between B03 and its image: the fighter objects 0x4b2740 / 0x4cfec0 (B03 0x3dd380 / 0x3fb500), the battle block
0x4ed6c0 (B03 0x419700); in the fighter the motion channels sit where the arcade's do (+0x08), the clip players at +0x620 (the
arcade's +0x820) and the words +0x2300 .. at +0x2100 (id +0x2120, resource id +0x2122, draw words +0x2134 / +0x2138).
* 0xa1 as shipped (fighters 12 / 13): game mode 0x13, battle phase 0x16, the human side byte (+0x16) 1, stage 15 (the stage the
  port draws as 15: the same temple, elephant statues, waterfall arch and floor medallion; its script draws both sides, 4008(0, 1)
  and 4008(1, 1), so which slot is P1 changes nothing there); Kilik's
  0x11dc .. 0x11df on 0x3003 / 0x3004 / 0x3005 / 0x3009 and Xianghua's 0x11f2 .. 0x11f5 on 0x3007 / 0x3008 / 0x3006 / 0x300a start
  at the phase frames 1, 424, 812 and 1072, both drawn, until 1353, each record's frame its clip's on every frame: the port's
  timeline.
* 0xa0 with the fighters 14 / 56: id 56 loads the resource id 14 (Lizardman's files); P1 (14) runs 0x11d1 / 0x11d2 / 0x11d3 and P2
  (56) 0x11ce / 0x11cf / 0x11d0 on 0x3001 / 0x3002 / 0x3003 from the phase frames 1, 501 and 1111 until 1232, record frame = clip
  frame on every frame.  So the console runs 0x11d2's list over clip 0x3002 as the port does [C capture: the record and clip
  frames; L: that it sounds them, no sound was recorded]: at 0x11d2's jump sounds (SE 39 at its frames 204 / 238) the shots show
  the drawn fighter, P2 on the same clip at the same frame, standing, and at 0x11d1's jumps (206 / 240) P1 jumping with no list.  With the human side 1 the scene's slot 1 is P1 (the port's
  `EndingScene.side_fighter`): P1 drawn from frame 1, at 537 its body word 0 with its weapon word kept 1, P2 drawn.  So this run
  had the slots as the scene viewer's record has them (slot 0 id 56, slot 1 Lizardman), by the patch's choice.
  The stage is 15 here too, as it is the attract's immediate, not the fighters'.
* The event block's word of the side (+0x28, +0x2a) is 1 for both sides through 0xa0 [C capture, 2026-12-25]: the scene's start
  writes it, so the pose takes the hip scale on the root's height alone (`animation.md` 2.2): the fighters stand at the clips' own x / z.
* The hidden side's weapon is drawn, as the port draws it (4008's third argument, `FighterRig.show_drawn`) [C code + capture,
  `work/captures/console_a0_weapon1.txt`, `console_a0_hide1/`]: the console's WPNMDL (`FUN_001e00f8`, B03 `FUN_001e1878`'s
  instructions on the console's offsets: the words 0x200 lower, but the flag `+0x2197` for the arcade's `+0x239b` and the task's
  counter `+0x40` for `+0x28`) runs one task per model, the body's (fighter `+0x20d0`) on the body word and the weapon's (`+0x20d4`) on the weapon
  word with the weapon model loaded (`+0x4964` = 5, the arcade's `+0x5354`), and sets its model's draw byte `+0x69`; after 537 P1's
  weapon task holds 1 under a body task of 0 on every frame read.  With P2's body and weapon words written 0 at frame 720 (data
  only) the shots show a shield and a blade alone in the air, where P2's had been [C capture], P1's [L: P2's draw bytes were not read
  back after the write; the blade has the red and white grip and top spike of P1's axe, seen edge on]: both sides hold their weapons
  at one spot on one clip frame, so the two sets drew as one [L] (corrected: "the shots show one weapon set ..., not P1's axe"
  [open], 2026-12-08; the blue and yellow scales at the shots' bottom edge go with P2 [L: gone with it]).

**The event commands 4006 .. 4056** [C code, 2026-11-21; the rows of `motion-commands.md` 3 "scene", with the a3 counts]: they work
on the **event block** (A10 0x41a890, the getter FUN_00290660): `+0` / `+4` the clock (query 4001), `+8` / `+0x14` the event camera's
state, the bytes `+0xc` (4013, query 4002), `+0xe` (4021: the next frame waits for the actors' loads and resets the stage's time
scale), `+0xf` (4017, called by every scene: the end, which the event controllers act on) and `+0x12` (4032,
query 4008), `+0x1c` **the fighter the script runs on** (4019: actor `slot`, below 0 the human player's fighter DAT_00419dd0), the per-side words
`+0x20 + 2 side` (flags: 4010, 4020) and `+0x28 + 2 side` (4020, 4023, 4033), the actor mask `+0x30` (4010), the camera tracks
`+0x34 [16]` (4014), the light tables `+0x74 [24]` (4054, the STAGE LIGHT loader), the event objects' manager `+0xdc` (models
`+0x50 [8]`, their motions `+0x70 [8]`, the `EventObject` tasks `+0x90 [8]`, the bone attachments `+0xb0 [8]`: 4028 .. 4030, 4035 .. 4038,
4041) and the overlay picture `+0xe0` (4044 .. 4048).  The others: the actors (4008 the draw flags, not a motion: docs/03 2.4.1 "The ending's scene", 4011 the position, 4012 the facing, 4020 an
event motion `n OR 0x3000` on the running fighter, 4027 its opponent, 4031 / 4049; slots 0 / 1 are the human / computer sides outside battle
phase 0x17), the screen (4006 / 4007 fades to or from black / white, 4039 the `X-Fade`, 4056 a caption whose text list is zeroed: every entry is text id 0), the BGM (4042 play, 4051
switch [L], 4052 / 4053 volume), the stage (4015 its task's time scale [L], 4025 / 4026 the kind-3 movers' path and speed, 4034 cracks a
breakable-wall group, 4040 a weight word of the stage's node programs, 4055 the wind scale) and 4043's colour treatment of the fighter's models [L].  4005 / 4009 /
4016 have no case.  The busiest are 4008 (462 calls), 4020 (411), 4014 (358), 4013 (337) and 4017 (318).

## 4. Motion pack (chunk 1)

### 4.1 Framing [confirmed on 90/90, 1448 clips]

```
u32 count                  // 1..78 clip slots (39 for the Mitsurugi ending, 78 in 10 files, 2 in 21 files)
u32 stamp                  // 0xff2180xx in 88 files (low byte grows with the slot: 0x69 slot 2, 0x7a slot 13, 0x8e slot 64,
                           //   0xa7 slot 128, 0xb1 slot 160), 0xff312e55 for slot 1, 0xff7e4a.. for one file -> a data-version counter [likely]
u32 off[count]             // clip offsets relative to the chunk, 8-aligned; equal offsets = empty slot; first == round_up(8 + 4*count, 8)
clip i = [off[i], off[i+1])  (the last clip runs to the end of the chunk, including its zero padding)
```

(The pad dword after the table exists only when `count` is odd, so the table is `8 + 4*count` rounded up to 8.)

### 4.2 Clip header [C; the KH11 header of `animation.md` 2]

```
+0x00 u16 frames        playback frames: 1..3001 (200 for clip 0 of the Mitsurugi ending)
+0x02 u16 header_len    == 6*bones - 20 for all 1448 clips (bones = popcount(mask))
+0x04 u32 flags         0x00010000 (1364 clips), 0x00010004 (84: stored at half rate)
+0x08 u64 mask          per-slot presence bits, e.g. 0x07ffffff (27 slots), 0x01ffffff (25), 0x7fffffff (31), 0x1fffffff (29), 0xffffffff
+0x10 u16, s8[9], u8    base turn, parents of the extra bones, unknown byte (animation.md 2, 2.2)
+0x1c u16 T             group-size table, then the frame groups: the KH11 motion codec (animation.md 3)
```

The payload is the KH11 motion codec: all 1,448 clips of the 90 packs decode (`animation.md`) [C; corrected: earlier "Clip
payloads are not decoded"].
Sizes: 8 KB .. 1.3 MB per pack. Clips are shared by many scenes (section 10): the 8 "last boss" scenes share one
1,336,832-byte pack.

## 5. Camera tracks (chunks 2..17)

### 5.1 Layout [confirmed on 487 real + 306 stub chunks]

```
+0x00 u32 2                 // type (a4 track files use 1)
+0x04 u32 1                 // block count
+0x08 8 x { u32 0|1; u32 capacity }   // 8 identical pairs; capacity = 0x20 + 32*max_frames-style buffer size (0x34a0 in 122 tracks)
+0x48 u16 n_cuts; u16 cut[]  // the count, then the cut frames (A10 FUN_00225138; see 5.2)
+0x88 u16 version=1; u16 k=4; u32 frames; f32 0.9; u32 1; u32 0; u32 0x100; u32 frames*28; u32 0   // 0x20 byte block header
+0xA8 frames x { f32 target_x, target_y, target_z, eye_x, eye_y, eye_z, fov, roll }   // 32 bytes each (A10 FUN_002252d0)
chunk length = round_up(0xA8 + 32*frames, 0x80)
```

* `frames == 0` => the 256-byte *stub* `02000000 01000000 00 ...` (306 of 793 chunks). An *empty* chunk (647 times) and a stub
  are both "no camera in this slot".
* 8-float records [C code, 2026-10-19: the director's event camera FUN_002252d0 plays these chunks, motion command 4014,
  `05-rendering-audio-ui.md` 3.2]: the target, then the eye, in millimetres, the fov in radians (degrees when 15 or more),
  the roll in radians (the camera turns by -roll / 2 pi turns). Earlier reading (eye first, roll a hypothesis) superseded. The two 3-vectors have the *same* units: world coordinates are large
  (a3/0001 slot 2: x about -27,100, y 1,050..4,090, z about -12,700; the scene sits far from the origin), `fov` = radians
  (**0.698132 = 40 deg** is the maximum fov of 179 tracks, 0.95 of 93, 0.942 of 88, 1.134 of 31, 0.691 of 25, 1.047 = 60 deg of 20), `extra` is `0`/`-0.0` or a
  small float (roll? [hypothesis]). Eye/target interpretation is *likely* (plot: `docs/samples/a3/a3_0001_camera03_channels.png`
  - the 6 channels are piecewise constant/linear and jump exactly at the cuts).
* `f32 0.9` in the block header is identical in all 487 tracks.

### 5.2 Cut table [confirmed]

The first u16 is the cut count [C code: FUN_00225138 reads +0x48 as the count and +0x4a as the list; the old reading took it
for a first cut: a3/0001 slot 2 holds count 3 and the cuts 239, 289, 469]. Each cut is the last frame of a shot: for all tracks with a non-empty table the eye jumps between
frame `cut[i]` and `cut[i]+1` (a3/0001 slot 2: cuts `[3, 239, 289, 469]`, eye jumps measured at frames 240, 291, 471). Statistics: 299 tracks have a table
(188 have none); 264 of them are strictly ascending inside `[0, frames)`, 19 are not ascending and 16 reference frames beyond the end.
At 1075 of 1456 listed cuts the eye/target move more than 20x the median per-frame step between `cut` and `cut+1` (the remaining
cuts are between static/similar shots), so treat `cut` as a hint and also detect jumps from the data).

### 5.3 Why 16 slots? [hypothesis]

Slot 2 is present in every file with N>=21 and is usually the longest track; slots 3..17 are alternates (per fighter side /
per variant). Identical tracks repeat across files (e.g. the 13,696-byte "default" track appears 93 times) so these are
*camera presets*, indexed by the script. Mapping is an open question (section 12).

Export: `python3 -I tools/a3_parse.py cam <file> <slot> [out.csv]` -> `frame,eye_*,target_*,fov_rad,extra`.

## 6. Model container (chunk 18) [confirmed]

Nested chunk container (`chunk-container.md` 1.2) with **1..4 entries** (`N = 1` with the single entry empty = no model; 87/87
non-empty chunk 18 values are strict containers). 68 non-empty model blobs in 33 files; the same blob is reused across
files (section 10). They are **props and special models** (e.g. the claw/bone weapon textures of the Mitsurugi ending,
the last-boss body textures), not fighters.

### 6.1 Model blob header (a3 flavour)

20 little-endian dwords (confirmed identical in 66/68 blobs for the constant fields):

| dword | offset | value | meaning |
|---:|---|---|---|
| w0 | 0x00 | `0x0b1c0e09` (also `0b1c0b09`, `0b1c0809`, `0b1c0a09`) | magic; byte 1 (0x08/0x0a/0x0b/0x0e) varies = model class/version [hypothesis]; same magic as a4/a5 chunk 0 |
| w1 | 0x04 | `0x04010000` (66 blobs), `0x04020000` (2) | version/flags - **differs in a4/a5** (`0x50000`, `0x30000`, `0x1020000`) |
| w2 | 0x08 | `0x00010001` | |
| w3 | 0x0c | A | size of the node/section table that starts at 0x80 (0x1cc .. 0x2d4) |
| w8 | 0x20 | vtx_end | end of the vertex/draw-data area (`w18 .. w8`) |
| w9 | 0x24 | dma_start | start of the **GS texture pack** (`03 04 04 00`), `w9 - w8` = 0x40..0xb0 (an inter-section param block) |
| w10 | 0x28 | 0x80 | start of the node table |
| w11 | 0x2c | 0xfc/0x104/0x10c/... | |
| w12 | 0x30 | 0xa0 | |
| w13 | 0x34 | footer | offset of the footer; everything between `w9` and `w13` is the texture pack |
| w15 | 0x3c | 0x4c | |
| w16,w17 | 0x40,0x44 | 0x90, 0x94 | |
| w18 | 0x48 | A + 0x80 | start of the data after the node table |
| w19 | 0x4c | 0x80 | |

Verified for all 68 blobs: `0x80 + A <= w8 <= w9 <= w13 <= len` and `w18 == A + 0x80`.

Sections: `[0x80, 0x80+A)` node/section table (starts `00 01 07 00 ... 90 03 ...`, repeated `(id, offset)` pairs; undecoded),
`[w18, w8)` vertex/draw-list data (undecoded - contains VIF-style `UNPACK` descriptors and float vertex data, UV scale
constants 1/16 and 1/32), `[w8, w9)` small parameter block, `[w9, w13)` texture pack, `[w13, len)` footer.

### 6.2 Footer [confirmed]

At `w13`: 8 bytes build time (same packing as in `mmp` / the pack stamp: `day, month, u16 year, sec, min, hour, 0`;
e.g. `0f 06 d5 07 13 2d 14 00` = 2005-06-15 20:45:19), then a NUL-terminated ASCII author/tool tag (one tag in 67
blobs, another in 1) followed by 56 or 168 bytes of uninitialised tool memory (stack-like pointers `bc fe 12 00`, `ff ff ff ff`).
Build times are 2005-05-25 .. 2005-09-05, **earlier than** the archive timestamp of Feb 2006 - the assets were authored for the
console/original release and reused.

## 7. Textures (embedded GS pack)

The texture pack at `[w9, w13)` is the same family as the "`03 04 04 00` DMA-chain texture packs" analysed by olk-a2 in
archive 2 (`tools/a2_gstx.py`, `root-a2.md`): header `03 04 04 00`, `u32 nums = nA | nB<<8 | nC<<16`, four section offsets, DMA chains
of GS uploads (GIF `A+D` BITBLTBUF/TRXPOS/TRXREG/TRXDIR + IMAGE data) and a descriptor table. Differences found in a3:

* **descriptors have 5 registers in context 1** (not 3 in context 2): `GIFtag(NLOOP=5,EOP) [regs=0x0e, slot u8, idx u8, 0, u16 w, u16 h]`
  followed by A+D pairs `TEX1_1 (0x14)`, `TEX0_1 (0x06)`, `CLAMP_1 (0x08)`, `ALPHA_1 (0x42)`, `TEST_1 (0x47)`; width/height of the
  texture are in the tag's last dword. Implemented in `a3_parse.pack_descriptors()`.
* All data uploads are PSMCT32 host->local transfers (528 of 528; 16x16, 8x2, 32x32, ..., 128x128 words); the real pixel
  format comes from TEX0: **PSMT8 (0x13) for 151 textures and PSMT4 (0x14) for 115**, with CLUTs (16x16 or 8x2 CT32
  uploads) addressed by `CBP`. Textures: 64x64 x71, 32x32 x44, 256x256 x40, 64x32 x29, 128x128 x28, 256x128 x26, 128x64 x22, others.
* CLUT readout rule (olk-a2 fix, see `gs-texture-pack.md`): palette entry i = pixel (i%16, i//16) of the CT32 CLUT image, bits 3/4 of i swapped. Pixel/palette decoding is delegated to `a2_gstx.decode_texture` + `gsmem.GSMem` (swizzled PSMT8/PSMT4 read, CSM1 CLUT, alpha 0x80 -> 255).

Result: **266/266 textures decode** (`a3_parse.py summary` -> `textures_decoded: 266`); examples in
`docs/samples/a3/a3_0001_model_textures.png` (props of the Mitsurugi ending) and `a3_0073_model_textures.png` (last-boss scene, 50% scale).
Export: `python3 -I tools/a3_parse.py export <file> <outdir>` writes `model_NN_texKK.png`.

The geometry is that of the arena models (`stage-geometry.md` 2, 3): `a4_parse.parse_header` / `node_streams` / `scan_packets`
take all 68 blobs of the 90 packages, the vertex packets covering 96 % of the draw-data area on average (min 83 %, as on a4):
1,058 packets, 51,834 vertices [C, 2026-12-13; corrected: earlier "not decoded"]. No tool exports them.

## 8. Sound bank `mmp` (chunk 20) [confirmed]

`mmp` is a **PS2 SPU2 sound bank**, not a texture pack as one might assume from its header: the data are 16-byte VAG/PSX-ADPCM
blocks (`[predictor<<4 | shift][flags][14 bytes = 28 samples]`; first block of each sample is all zero; flag bit0 only on the last
block - verified on all 508 entries of the 25 a3 banks).

```
+0x00 'mmp\0'
+0x04 u32 size                       // == data_start + data_size (payload length; the chunk is zero padded to 0x80)
+0x08 u8[8] build time               // day, month, u16 year, sec, min, hour, 0  (a3: 2005-08-29 .. 2005-09-26)
+0x10 u32 0x100, u32 1, u32 0x40 (PHDp offset), u32 0x6a0 (= data_start - 0x40, meaning unknown), u32 data_start (= 0x50 + 0x50*count), u32 data_size
+0x40 'PHDp' u16 0x0a01 u16 0 u16 count u16 ...    // count = 21 in 24 banks (all endings), 4 in a3/0065
+0x50 entries[count], 0x50 bytes each
        +0x00 u16 index   +0x02 u8 0x0c u8 0x03
        +0x18 u32 pitch   (SPU2: 0x1000 = 48,000 Hz;  0x6aa -> 19,992 Hz x339, 0x800 -> 24 kHz x120, 0x2aa -> 8 kHz x23,
                           0x600 -> 18 kHz x15, 0xeb3 -> 44.1 kHz x4, 0x759 -> 22.05 kHz x3, 0xaaa -> 32 kHz x2)
        +0x20 u16 0x4040 (L/R volume?)  +0x2c f32 1.0  +0x30 'ff 00 cc 5f' (ADSR?)
        +0x38 u32 byte size of the VAG data   +0x3c u32 offset relative to data_start
data_start: VAG data, samples concatenated; several entries may share one sample (entries 14..20 of a bank usually point to
the same 0x270-byte dummy)
```

Totals: 25 banks, 508 entries, 212 distinct samples, about **8.2 minutes** of audio at the derived rates. Decoder: `mmp_vag.decode_vag`
(standard 5-filter SPU ADPCM) -> `tools/mmp_vag.py export <chunk.bin> <outdir>` (also called by `a3_parse.py export`).
Sample: `docs/samples/a3/a3_0001_sfx01.wav` (one effect of the Mitsurugi ending). The pitch-to-rate mapping is a hypothesis
confirmed by the round numbers it produces.
The a4/a5 banks use the same layout (a4 slot 10: 217 entries incl. looping samples with flags 2/3/6 and a variant entry record
starting `0x1f05xxxx`). The bank format is documented from the a2 side in `mmp.md` (olk-a2).

## 9. Parameter tables (chunks 21..) [size/structure confirmed, semantics likely]

Fixed size **5760 = 0x80 + 32 x 0xB0** bytes; one per "actor"/lighting set of the scene (92 tables in 25 files: the endings and the
Lost Cross ending; 0 in the event files).

```
+0x00 u8 count (12, 13, 14 or 18)   u8 2   u8 0|1   u8 0     // number of used records [likely]: the number of named records equals
                                                                //   `count` in 77/92 tables and is `count + 1` (12) or `count + 4` (3) elsewhere
+0x04 8 floats header (floats such as 4.12, 0.34, 0.24, 0.0, 13.18, 426.3, 0.64, 0.86)
+0x80 record[32], 0xB0 bytes each: float vectors/colours (direction + intensity for lights, colour for the others),
      `u32 0x80000001|2|6` flag word at +0x a0, ASCII 8-byte name at +0x74 (NUL padded)
```

Record names seen: `AMBIENT` (184x), `A-SPEC` (156), `CONSTANT` (156), `PARA(0)` (42), `PARA(1)` (25), `PARA(2)` (30), `Specular`
(28) and a number of 7-letter scrambled-looking identifiers (`LUAZDKK`, `ZLSKMJX`, `CROLATR`, `FDNCESZ`, `CQWCWAG`, ...), most likely
hashed/obfuscated material names. Records named `PARA(n)` hold a unit direction vector (e.g. `-0.307, 0.035, -0.951`) with a float
intensity, so the table is a **scene lighting / shader parameter set** (ambient, constant, 3 parallel lights, specular) [likely].
The same structure (and size) occurs in a4 chunk 2, so it is a generic per-model/per-actor lighting block.

## 10. Relations between files (variants) [confirmed by identical chunks]

Chunks are *shared verbatim* between files (22 MB of 61 MB is redundancy). Clusters of identical motion packs (chunk 1):

| cluster (slots) | meaning |
|---|---|
| 23 Cassandra ending, 50 Nimura test | identical pack, 9 identical camera tracks -> the test scene is a copy of the ending |
| 34 Setsuka ending, 49 Kenny ending | identical pack, 9 identical cameras |
| 51, 71, 98, 99, 107 (Siegfried vs Nightmare) | five versions of one scene; 98/99 also share the script |
| 64, 96, 112 (Tira appears; 96 = alternate, 112 = E3) | 11 identical tracks between 64 and 112 |
| 65, 113 (Zasalamel appears; 113 = E3) | identical pack + models |
| 69, 97 (new deputy master, Olcadan) ; 72, 100 (Zasalamel as the mid boss) | pairs |
| 73, 74, 101..106 (last boss 1/2 appearances) | **eight scenes sharing the same 1.34 MB motion pack and the same 3-model container** (319,872 B) |

Model-container clusters: `{4,6,7,8,21,22,90}` (one 128,000-byte container: a single 127,872-byte model), `{13,14,36}`,
`{65,113}`, the last-boss group. The most common camera chunk is the 13,696-byte "default" track (identical in 93 slots) and the
256-byte stub (identical 260 times). Practical consequence for the remake: **deduplicate by hash** and treat a3 as a set of
(script, camera set, motion pack, model set, sound bank, lighting) recipes.

## 11. Remake notes

* The container, textures, cameras, sounds, scene names, character ids and the dependency structure are fully usable today.
* Needed from other teams: character models/skeletons (a4/a5, same model blob magic but different header flavour), the shared
  motion format (a4/a5 will contain the same compressed clips); the script VM is the remake's `engine/motion_vm.gd` (section 3.3:
  the byte code is KH11's; of its event commands 4004 .. 4056, decoded in section 3.3, 4014's event camera (`engine/throw_camera.gd`)
  and 4022, 4023 and 4050 (`engine/motion_cmd.gd`, which the KH11 packs call too, so they run in a bout: `motion-commands.md` 1;
  4050 writes nothing on Lizardman's arcade weapons, 4023's word is read in the console's scenes only) are ported; the rest wait for a scene player, which
  the arcade needs for the two ending scenes 0x4b / 0x4c only (section 3.3); the query the scenes add, 27 (the language word), is ported too.
* Units: camera coordinates are large integers-ish floats (hundreds .. tens of thousands); the scene is positioned far from the
  origin (x about -27,000) so the stage geometry probably lives in the same coordinate frame in another archive (hypothesis).

## 12. Coverage and open questions

Coverage (from `python3 -I tools/a3_parse.py summary <a3dir>`): 90/90 scripts, 90/90 motion packs framed (1448 clips, header formula
exact), 487/487 camera tracks + 306/306 stubs validated, 68/68 model headers + footers, 528/528 GS uploads walked, 266/266
textures decoded, 25/25 sound banks validated and decodable, 92/92 parameter tables, 90/90 scripts decoded as KH11 VM byte code
(`tools/kh11_cmds.py --a3`), the event commands 4004 .. 4056 read from the executor (section 3.3), the clip payloads by
`animation.md`. Not exported: the models (section 7).

Open questions:

1. Meaning of the 16 camera slots: the event camera command 4014 (358 calls in the scripts) plays track n < 16 of the event block's
   list `+0x34` (section 3.3; `remake/engine/throw_camera.gd`) [L: entry n = chunk 2 + n, the list's filler not traced].
2. ~~Clip payload compression~~ **closed**: the KH11 codec (`animation.md`).
3. The header's `code_base` (its cast and stage: 3.1); of the event commands (section 3.3, solved 2026-11-21) the a3 ids the command table lacks
   (61, 64, 66, 2026, 2028, 6021, part of 5003 .. 5018).  [solved 2026-11-21] The readers of the bytes `+0xf` (4017) and `+0xe`
   (4021): the event controllers (A10 0x28e0f0 / FUN_0028e530) end the scene on `+0xf` or the human side's START; the scene task
   (FUN_0028f570) keeps `+0xe` from each script run, and set, its next readiness check (FUN_0028fb48) holds the script while an actor
   is not loaded and sets the stage task's time scale back to 1.  4056's list is a local of 7 words that FUN_002907c8 zeroes and never
   fills (A10 and B03): its 7 captions (scene 0048) all ask text id 0 (`motion-commands.md` 3 "scene").  [solved 2026-11-21] Query 27 (18 calls in 10 scenes) is the language word (A10 0x419d7c), which
   only the boot's pre-init writes, with 0: each of its 18 sites picks a scene's fade-in, the arcade's one being the plain 4007
   over 60 / 120 frames, the other language's a 1-frame fade-in from the other colour first and that fade 2 frames later
   (`motion-commands.md` 4 "misc").
4. ~~Node table and vertex stream of the model blob~~ **closed**: those of the arena models (section 7); open: an export.
5. The 7-letter record names in the parameter tables (unread by the game, as `A-SPEC` and the others: `root-a4.md` 4); semantics of the other floats.
6. Whether scene slots 0x60..0x6B are alternate arcade-route versions (so the game picks the variant at runtime).

## Appendix A - scene catalogue (all 90 files)

Columns: slot, `N`, Shift-JIS scene name, translation (literal; `Engetsu` is Tira, `Great-Scythe` Zasalamel, 3.1), non-empty
motion clips, real camera tracks / stubs, models / decoded textures, sound entries, parameter tables.

| slot | N | scene name (Shift-JIS) | translation | clips | cam tracks/stubs | models/textures | sfx | params |
|---:|---:|---|---|---:|---:|---:|---:|---:|
| 0 (0x00) | 21 | てすという゛ぇんと | test event ("test event", typo in the original) | 1 | 8/8 | 0/0 | - | - |
| 1 (0x01) | 25 | 御剣エンディング | Mitsurugi ending (script char id = 1) | 29 | 11/5 | 4/13 | 21 | 4 |
| 2 (0x02) | 24 | ミナエンディング | Mina ending (script char id = 2) | 19 | 10/6 | 3/6 | 21 | 3 |
| 3 (0x03) | 23 | タキエンディング | Taki ending (script char id = 3) | 35 | 11/5 | 2/10 | 21 | 2 |
| 4 (0x04) | 25 | マキシエンディング | Maxi ending (script char id = 4) | 14 | 8/8 | 1/5 | 21 | 4 |
| 5 (0x05) | 27 | ヴォルドエンディング | Voldo ending (script char id = 5) | 7 | 9/7 | 2/8 | 21 | 6 |
| 6 (0x06) | 22 | ソフィーエンディング | Sophitia ending (script char id = 6) | 9 | 8/8 | 1/5 | 21 | 1 |
| 7 (0x07) | 24 | ジークエンディング | Siegfried ending (script char id = 7) | 23 | 9/7 | 1/5 | 21 | 3 |
| 8 (0x08) | 26 | ロックエンディング | Rock ending (script char id = 8) | 22 | 10/6 | 1/5 | 21 | 5 |
| 11 (0x0b) | 23 | アイヴィーエンディング | Ivy ending (script char id = 11) | 15 | 10/6 | 2/11 | 21 | 2 |
| 12 (0x0c) | 25 | キリクエンディング | Kilik ending (script char id = 12) | 13 | 9/7 | 0/0 | 21 | 4 |
| 13 (0x0d) | 27 | シャンファエンディング | Xianghua ending (script char id = 13) | 20 | 12/4 | 2/10 | 21 | 6 |
| 14 (0x0e) | 23 | リザードマンエンディング | Lizardman ending (script char id = 14) | 14 | 8/8 | 2/10 | 21 | 2 |
| 15 (0x0f) | 24 | 吉光エンディング | Yoshimitsu ending (script char id = 15) | 23 | 9/7 | 1/4 | 21 | 3 |
| 17 (0x11) | 23 | ナイトメアエンディング | Nightmare ending (script char id = 17) | 21 | 11/5 | 0/0 | 21 | 2 |
| 18 (0x12) | 24 | アスタエンディング | Astaroth ending (script char id = 18) | 15 | 9/7 | 0/0 | 21 | 3 |
| 20 (0x14) | 22 | セルバンエンディング | Cervantes ending (script char id = 20) | 21 | 7/9 | 0/0 | 21 | 1 |
| 21 (0x15) | 28 | ラファエルエンディング | Raphael ending (script char id = 21) | 11 | 11/5 | 1/5 | 21 | 7 |
| 22 (0x16) | 25 | タリムエンディング | Talim ending (script char id = 22) | 8 | 8/8 | 1/5 | 21 | 4 |
| 23 (0x17) | 27 | カサンドラエンディング | Cassandra ending (script char id = 23) | 12 | 9/7 | 4/16 | 21 | 6 |
| 26 (0x1a) | 25 | ユンスンエンディング | Yun-seong ending (script char id = 26) | 12 | 9/7 | 6/19 | 21 | 4 |
| 34 (0x22) | 25 | 雪華エンディング | Setsuka ending (script char id = 34) | 13 | 9/7 | 1/4 | 21 | 4 |
| 35 (0x23) | 27 | ティラエンディング | Tira ending (script char id = 35) | 9 | 11/5 | 0/0 | 21 | 6 |
| 36 (0x24) | 22 | ザサラエンディング | Zasalamel ending (script char id = 36) | 5 | 9/7 | 2/10 | 21 | 1 |
| 37 (0x25) | 27 | オルカダンエンディング | Olcadan ending (script char id = 37) | 22 | 12/4 | 1/1 | 21 | 6 |
| 48 (0x30) | 24 | ロスクロエンディング | Lost Cross ending | 11 | 4/0 | 0/0 | - | 3 |
| 49 (0x31) | 20 | Kennyエンディング | Kenny ending (developer test) | 13 | 9/7 | 0/0 | - | - |
| 50 (0x32) | 20 | 二村テストイベント | Nimura test event (developer test) | 12 | 9/7 | 0/0 | - | - |
| 51 (0x33) | 20 | ジーク vs メア | Siegfried vs Nightmare | 12 | 6/10 | 0/0 | - | - |
| 64 (0x40) | 21 | 円月さん現る | "Mr. Engetsu appears" | 29 | 11/5 | 0/0 | - | - |
| 65 (0x41) | 21 | 大鎌さん現る | "Mr. Great-Scythe appears" | 52 | 11/5 | 1/2 | 4 | - |
| 66 (0x42) | 21 | アスタ強襲 | Astaroth assault | 16 | 8/8 | 1/1 | - | - |
| 67 (0x43) | 21 | セルバン強襲 | Cervantes assault | 13 | 8/8 | 0/0 | - | - |
| 68 (0x44) | 21 | ラファエル強襲 | Raphael assault | 8 | 8/8 | 0/0 | - | - |
| 69 (0x45) | 21 | 新師範代登場 | new deputy master appears | 77 | 8/8 | 0/0 | - | - |
| 70 (0x46) | 21 | 滑り込め！ | "Slide in!" | 16 | 8/8 | 1/5 | - | - |
| 71 (0x47) | 21 | ジーク vs メア | Siegfried vs Nightmare | 12 | 6/10 | 0/0 | - | - |
| 72 (0x48) | 21 | 大鎌（中ボス）登場 | Great-Scythe (mid boss) appears | 8 | 7/9 | 0/0 | - | - |
| 73 (0x49) | 21 | 新ラスボス登場 | new last boss appears | 56 | 8/8 | 3/12 | - | - |
| 74 (0x4a) | 21 | ラスボス２登場 | last boss 2 appears | 56 | 8/8 | 3/12 | - | - |
| 75 (0x4b) | 21 | 新ラスボス死亡登場 | new last boss death/appearance; **the arcade's Standard ending** (`03` 2.4.1) | 2 | 8/8 | 0/0 | - | - |
| 76 (0x4c) | 21 | ラスボス２死亡 | last boss 2 death; **the Standard ending after Night Terror** (`03` 2.4.1) | 2 | 8/8 | 0/0 | - | - |
| 80 (0x50) | 21 | ロスクロ１ | Lost Cross event 1 | 3 | 1/0 | 0/0 | - | - |
| 81 (0x51) | 21 | ロスクロ２ | Lost Cross event 2 | 3 | 1/0 | 0/0 | - | - |
| 82 (0x52) | 21 | ロスクロ３ | Lost Cross event 3 | 3 | 1/0 | 0/0 | - | - |
| 83 (0x53) | 21 | ロスクロ４ | Lost Cross event 4 | 3 | 1/0 | 0/0 | - | - |
| 84 (0x54) | 21 | ロスクロ５ | Lost Cross event 5 | 3 | 1/0 | 0/0 | - | - |
| 85 (0x55) | 21 | ロスクロ６ | Lost Cross event 6 | 3 | 1/0 | 0/0 | - | - |
| 86 (0x56) | 21 | ロスクロ７ | Lost Cross event 7 | 2 | 1/0 | 0/0 | - | - |
| 87 (0x57) | 21 | ロスクロ８ | Lost Cross event 8 | 2 | 1/0 | 0/0 | - | - |
| 88 (0x58) | 21 | ロスクロ９ | Lost Cross event 9 | 3 | 1/0 | 0/0 | - | - |
| 89 (0x59) | 21 | ロスクロ１０ | Lost Cross event 10 | 3 | 1/0 | 1/3 | - | - |
| 90 (0x5a) | 21 | ロスクロ１１ | Lost Cross event 11 | 6 | 4/0 | 1/5 | - | - |
| 91 (0x5b) | 21 | ロスクロ１２ | Lost Cross event 12 | 3 | 1/0 | 0/0 | - | - |
| 92 (0x5c) | 21 | ロスクロ１３ | Lost Cross event 13 | 6 | 2/0 | 0/0 | - | - |
| 96 (0x60) | 21 | 円月さん現る | "Mr. Engetsu appears" | 29 | 8/0 | 0/0 | - | - |
| 97 (0x61) | 21 | 新師範代登場 | new deputy master appears | 77 | 3/0 | 0/0 | - | - |
| 98 (0x62) | 21 | ジーク vs メア | Siegfried vs Nightmare | 12 | 2/3 | 0/0 | - | - |
| 99 (0x63) | 21 | ジーク vs メア | Siegfried vs Nightmare | 12 | 2/0 | 0/0 | - | - |
| 100 (0x64) | 21 | 大鎌（中ボス）登場 | Great-Scythe (mid boss) appears | 8 | 2/0 | 0/0 | - | - |
| 101 (0x65) | 21 | 新ラスボス登場 | new last boss appears | 56 | 6/1 | 3/12 | - | - |
| 102 (0x66) | 21 | 新ラスボス登場 | new last boss appears | 56 | 8/0 | 3/12 | - | - |
| 103 (0x67) | 21 | 新ラスボス登場 | new last boss appears | 56 | 6/1 | 3/12 | - | - |
| 104 (0x68) | 21 | 新ラスボス登場 | new last boss appears | 56 | 4/2 | 3/12 | - | - |
| 105 (0x69) | 21 | ラスボス２登場 | last boss 2 appears | 56 | 6/0 | 3/12 | - | - |
| 106 (0x6a) | 21 | ラスボス２登場 | last boss 2 appears | 56 | 4/1 | 3/12 | - | - |
| 107 (0x6b) | 21 | ジーク vs メア | Siegfried vs Nightmare | 12 | 4/0 | 0/0 | - | - |
| 112 (0x70) | 21 | Ｅ３用 円月さん現る | "Mr. Engetsu appears" (E3 version) | 29 | 11/5 | 0/0 | - | - |
| 113 (0x71) | 21 | Ｅ３用 大鎌さん現る | "Mr. Great-Scythe appears" (E3 version) | 52 | 11/5 | 1/2 | - | - |
| 128 (0x80) | 21 | 御剣＆雪華因縁 | Mitsurugi & Setsuka rivalry | 2 | 1/0 | 0/0 | - | - |
| 129 (0x81) | 21 | ミナ因縁 | Mina rivalry | 2 | 1/0 | 0/0 | - | - |
| 130 (0x82) | 21 | タキ＆セルバン因縁 | Taki & Cervantes rivalry | 2 | 1/0 | 0/0 | - | - |
| 131 (0x83) | 21 | マキシ因縁 | Maxi rivalry | 2 | 1/0 | 0/0 | - | - |
| 132 (0x84) | 21 | ヴォルド因縁 | Voldo rivalry | 2 | 1/0 | 0/0 | - | - |
| 133 (0x85) | 21 | 姉ちゃん因縁 | "Big sister" (Sophitia) rivalry | 2 | 1/0 | 0/0 | - | - |
| 134 (0x86) | 21 | ジーク因縁 | Siegfried rivalry | 2 | 1/0 | 0/0 | - | - |
| 135 (0x87) | 21 | ロック＆アスタ因縁 | Rock & Astaroth rivalry | 2 | 1/0 | 0/0 | - | - |
| 136 (0x88) | 21 | アイヴィ因縁 | Ivy rivalry | 2 | 1/0 | 0/0 | - | - |
| 137 (0x89) | 21 | キリク因縁 | Kilik rivalry | 2 | 1/0 | 0/0 | - | - |
| 138 (0x8a) | 21 | シャンファ因縁 | Xianghua rivalry | 2 | 1/0 | 0/0 | - | - |
| 139 (0x8b) | 21 | リザード因縁 | Lizardman rivalry | 2 | 1/0 | 0/0 | - | - |
| 140 (0x8c) | 21 | 吉光＆ティラ因縁 | Yoshimitsu & Tira rivalry | 2 | 1/0 | 0/0 | - | - |
| 141 (0x8d) | 21 | メア因縁 | Nightmare rivalry | 2 | 1/0 | 0/0 | - | - |
| 142 (0x8e) | 21 | ラファエル＆タリム因縁 | Raphael & Talim rivalry | 2 | 1/0 | 0/0 | - | - |
| 143 (0x8f) | 21 | カサンドラ因縁 | Cassandra rivalry | 2 | 1/0 | 0/0 | - | - |
| 144 (0x90) | 21 | ユンスン因縁 | Yun-seong rivalry | 2 | 1/0 | 0/0 | - | - |
| 145 (0x91) | 21 | ザサラ因縁 | Zasalamel rivalry | 2 | 1/0 | 0/0 | - | - |
| 146 (0x92) | 21 | オルカダン因縁 | Olcadan rivalry | 2 | 1/0 | 0/0 | - | - |
| 160 (0xa0) | 21 | リザードマン演武 | Lizardman martial-arts demo | 4 | 1/0 | 0/0 | - | - |
| 161 (0xa1) | 21 | 対戦演武 | versus martial-arts demo: Kilik vs Xianghua (3.3) | 8 | 1/0 | 0/0 | - | - |


## Appendix B - samples

| file | content |
|---|---|
| `docs/samples/a3/a3_0001_model_textures.png` | all 13 textures of the 4 models of the Mitsurugi ending (contact sheet, 1100x260) |
| `docs/samples/a3/a3_0073_model_textures.png` | textures of the last-boss scene (a3/0073), 50% scale |
| `docs/samples/a3/a3_0001_camera03_channels.png` | plot of camera slot 3 of a3/0001 (501 frames, 7 cuts) |
| `docs/samples/a3/a3_0001_sfx01.wav` | one decoded `mmp` sample (19208 samples at 24 kHz, 0.8 s) |
