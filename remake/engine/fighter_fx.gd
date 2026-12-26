class_name FighterFx
extends RefCounted
## The fighters' effect commands the viewer draws (docs/formats/motion-commands.md 5; A10 addresses).  Ported:
## * 6016 `BONE_FX` (sc3_cmd_exec case 0x1780): one task per bone of the bone set (vtable 0x4b59b8, update FUN_002a30d8) with
##   scale `s` (a2, half, default 0.1), smoke life `L` (a3, half, frames, default 60) and duration `D` (a4, half, frames,
##   default 1); a5 is a sound (< 0x10e, played once, not here).  Every frame while D > 0 (D -= tick): p / q = the bone's
##   world position this frame / last frame (matrix arrays fighter +0xb94 / +0xb98, FUN_0037f560 / FUN_0037f7c0), each put
##   at `floor(x, z) + s / 2`; FUN_0037f4a0: no floor under both -> nothing, under one -> it takes the other's height.  d =
##   (q - p) / |q - p|, dir = (-0.75, 0, 0) turned by the bone's rotation.  On the first frame one smoke at p with velocity
##   `(d + dir) s`; later frames lay smokes along p -> q every `0.075 L s'` metres (at most 10, s' = s (0.625 + 0.75 r),
##   velocity (d + dir) s', only where there is a floor, FUN_0037fa20).  The scripts use it at the foot contacts (bone sets
##   17 / 21 = the ankles, 96 = both): D = 1 makes one puff.
## * 6017 `BONE_FX_AIR` (case 0x1781): 6016's task in the air (vtable B03 0x4b21f8): p and q are the bone's own places, not on the
##   floor, and the later smokes need no floor under them (`air`); one floor under p or q is still needed (FUN_00379bb0).
## * 6026 `LINE_FX` (case 0x178a: set a1, set a2, then s, L, D, the sound of 6016): a task per pair of bones (vtable B03 0x4b5368, update
##   FUN_002a31b8 [A10 0x2a3770]): while D > 0 resting smokes from a2's bone to a1's, both on the floor, every `0.0375 L s'` metres.  The one call of the
##   packs (29 times, 0620 and 0635) names the weapon's slot 23 twice (23 and 0x8017): no way between, no smoke.
## * The smoke (FUN_0029f158 -> the class of the floor's surface under the point, FUN_001bf720 = collision polygon byte +0xc
##   >> 3: 0 stone `SmokSto`, 1 pebble, 2 wood, 3 soil, 4 water, 5 grass, 6 wire, 7 metal, 8 carpet, 9 ice, 10 lava, 11 sand;
##   none -> wood): at most 20 live (DAT_00469638), only when the stage has that surface's texture record (types 32..43,
##   StageFx.smoke; one texture at random).  A world billboard (draw type 5, `(Cs - Cd) As + Cd`, UV entry 0 = the whole
##   texture) of half size `s`, turned `r` turns, mirrored at random (+0x4d: u, v, both or none).  Init (+0x28 hook): the
##   velocity is made horizontal and reversed, length min(|v| / 2, s / 2) (FUN_0037ed10).  A frame (FUN_002a2f48): life -=
##   tick; size += 0.025 s and turn += 0.001 (FUN_0037edb0); turn += spin (0 or -(0.5 .. 1) x 0.005); velocity += wind(p) x
##   (1 - sin(life / L / 4 turn)) / 8 (FUN_0037ee10, the stage wind's emitters, FUN_001efee0); v.y -= 0.00025 down to -0.01;
##   v x= 0.9; p += v; y kept >= floor + size / 2 (FUN_0037ef20); alpha = sin(life / L / 4 turn).  On stage id 19 (0344, the
##   rain) wood and metal take the wet classes `SmokWoWa` / `SmokMeWa`: life L / 4, velocity min(0.075, 0.75 |v|), half size
##   `s + 0.025 s (L + life / 2)` (shrinking), no wind.
## * 6018 / 6019 `DUST_RING` and 6022 / 6025 `IMPACT_FX` (the same code but the sound's bound and fighter id 0x2a): per bone two ring tasks (vtable 0x4b5930, update
##   FUN_002a3a18) that live one frame: at the bone's floor point (FUN_003800b0: y = floor + size / 2) `n` smokes of size
##   `size (1 - 0.25 r)` and life `L` around a circle, angle r0 + i / n + (r - 0.5) / 8 turns, velocity `speed (0.75 + 0.25 r)`
##   along it (FUN_00100ae0); 6019's rings (vtable B03 0x4b21c0, FUN_0037a088) stand at the bone itself (`air`).  6018: size a2 (0.3), speed a3 (0.5; the inner ring half), life a4 (60), n a5 (6; inner n / 2).
##   6022: size a2 / 100 (only 1..99), speeds 0.375 / 0.625 x size, life 30, n 3 / 6; a3 / 100 > 0 also hits the stage's
##   breakable pieces (`breaks`: the first bone of the set as the command found it, last frame's pose or, with `posed`, this one's, y 0; the host finds the polygon's group code,
##   FUN_001c2ad0 / FUN_00170e38, and calls StageAnim.break_group), a4 a sound, a5 / 1000 a camera shake and rumble.
## Bone sets with bit 0x8000 (FUN_0020d368): the low byte names one bone; a weapon bone 23..31 is read through the fighter's row
## of table 0x43fd38 (resource id +0x2324: a matrix-array slot, mostly the bone itself).  The game also computes a point along
## the weapon (the row's vector 0x440100, x - 2 x length) and adds it before the slot's translation overwrites it, so the point is
## the slot's origin [C code].
## * 1000 / 1024 the weapon trails and 1004 their stop (WeaponTrail, engine/weapon_trail.gd): a trail per slot (fighter
##   +0x3c28), its sampler per slot (+0x3c24); both run from the command's frame on [C capture].
## * 1020 / 1025 and the trails' mode >= 8: the sprite system FUN_0020c588 through FUN_002139e8 (FighterSprites,
##   engine/fighter_sprites.gd) for the classes of the default emitter.  1020 (case 0x3fc, 6 / 7 arguments): kind a1, count
##   scale a2 (half), time a3, a5 the bone set, a6 the colour (0xc1 = the kind's); 1025 (0x401): kind a1, scale a2, a4 the
##   set, a5 the time, a6 the colour, flags 0x40000 (on the floor; kinds 8 / 9 also 0x4000000, the floor's colour).  Mode
##   >= 8 of 1000 / 1024 (FUN_00217de0): kind mode - 8, scale 1, the set 0x442ed8[slot] (resource 0x1b: 0x442f48, 0x23:
##   0x442fb8; resources 0xb / 0x4b: 23 -> 31), time a2 & 0x7fff (0x7fff = to the motion's end), colour a5.
## * 1005 (case 0x3ed, 4 / 5 arguments; FUN_002136e0): the ribbons of class 0x19 (mode a3 = 0, 5 a bone) or 9 (2, 8 a bone) or the
##   quads of class 0x18 (1, 24 a bone) on the bone set a1 (0x5a = the 1010 point) for a2 frames, colour a4 (`RIBBON_MODES`).
## * 1006 (case 0x3ee, 4 .. 7 arguments; FUN_00213868): the sprite system's streaks (emitter FUN_00207da0): the bone set a1,
##   time a2 frames, style a3 (0 / 1 / 2), colour a4 (4 arguments: 0xc1 = the style's), the emitter's flags a5 and width
##   scale a6 (half; 6 arguments: 1, fewer: flags 0 and 1).
## * 1010 (case 0x3f2, 2 .. 6 arguments; FUN_0020fce0): the sprite system's follow point (DAT_0043f7f4) on bone a1 (no bits
##   0xf000: the slot's origin, FUN_0020d340; else M v0 of FUN_0020d368), every frame when a2 != 0 (2 arguments: 0).
## * 1016 (case 0x3f8; FUN_00212088 (a1, set a2)): a mirrored flash of class 23 (a1 = 0) or 0x33 (1) at a set's point
##   (FighterSprites.start_flash).  1001 and 1017, whose sparks go to the shared group, are HitSparks' (`script`).
## * 1018 (case 0x3fa, 1 / 2 arguments): the sprite system's ribbons of class 9 (FighterSprites.start_ribbons) on the set a1,
##   by default 0x5a = the 1010 point, and its flash FUN_00212088 -> FUN_0020c140 (class 23 at the point, a mirrored billboard).
## * 1019 (case 0x3fb; FUN_00211b08): the side's effect group 2 side + 4 killed (FUN_00210280: its sprite groups, not those of
##   flags 0x100000 in 2 side + 5), its effect lights and dimming in EffectLights (engine/effect_lights.gd, with 1007 .. 1009
##   and 1011 .. 1015 and their points `set_point`).
## * 1029 (case 0x405; FUN_00213c80): the sprite system's bursts of class 0x37 (FUN_00208650, 16 spikes a particle) at slot
##   2's origin and class 0x38 (default emitter) at slot 14's, 64 frames, colour 8; and the task FUN_002136a8 / FUN_002136f0
##   [B03] in the side's group 2 side + 4, which ramps the scene's brightness down (`ramps`, `brightness`).
## * 1031 (case 0x407) and the round flow's clears: FUN_002101a8 [B03] (A10 FUN_00210690) kills the effect groups of the
##   fighter's side (2 side + 4 / + 5; side -1 without a fighter: the shared groups 2 / 3) after FUN_0020f7e8 (the last 1010
##   point), and FUN_002104f8 [B03] (the stun aura's words 0x528500 + 0x18 side, `aura_forget`): `clear_side`; the groups'
##   effect lights (the aura's too) end in EffectLights (`kill_side`, its command 1031).
##   The groups hold the sprite system's groups [L: and not the weapon trails, whose masters live in the fighter]; the shared
##   ones the inhale's child (InhaleFx).
## * 1032 (case 0x408) and the round flow's resets: FUN_00211588 [B03] (A10 FUN_00211a70), the standing effects' restart
##   (`standing`) [C code, 2026-11-24]: FUN_0020f7e8 (the last 1010 point), FUN_002046c8 (1011 .. 1015's one-a-side effect
##   lights 0x528438 forgotten, EffectLights.forget_sides) and FUN_002104f8 (`aura_forget`); then, with the effect pool and a fighter: on the computer's fighter
##   (DAT_004197cc) the aura of the Legend opponent's rank DAT_0041a1f0 [B03] 1 .. 4 (RoundFlow.standing passes its colour
##   code 2 / 0x70 / 0x48 / 0x88): FUN_0020c0a0(time 2, alpha 0.4, class 0x32, 1 a bone, set 0x67, flags 0x180000, the
##   streak block {0, 1.5}): one streak a bone of the set held for good (flags 0x80000) at 1.5 x width; by the fighter id
##   (+0x2320): Abyss (0x26) a trail on slot 0x1a and the inhale (FUN_002e6798, InhaleFx), Night Terror (0x27) and
##   Yoshimitsu (0xf) trails on the eye slots 0x19 / 0x1a, each FUN_002178f8(1.0, f, slot, time 5, points 14, mode 3, hue
##   0, flags 0x10 (HOLD), palette 0x400, entry 0): the mode-3 ribbon of the eyes (WeaponTrail), held at its last points.
##   Fighter 0x18 (not on the roster: FUN_00213500 on the sets 0x5f / 0x5b) is not ported.
## * The stun aura FUN_00210568 [B03; A10 0x210a50] (`aura_step`; docs/formats/motion-commands.md 5 "Stun aura", docs/09
##   3.1), which the sprite system's root task (FUN_002103e0) runs for each fighter every frame but while FUN_001997d8(0x419754)
##   holds: per side (0x528500 + 0x18 side) the level it shows (+0), its handles (+4, +8, +0xc: groups; +0x14: the light) and
##   a frame count (+0x10, + 1 a call).  A new level (value 0x13, +0x259a) lets the groups go (FUN_00210530:
##   FighterSprites.release), fades the light (FUN_00204820) and restarts the count.  Levels 1 / 2 / 3 (the Soul Charge's,
##   motions 0x8f / 0xa1 / 0xa2 of every package) take the colour code 0x78 / 0x48 / 0x38: on the first frame the 1010 point
##   on slot 0x17 (followed), an effect light of kind 2 at it (life -5: held until faded; its end clears the handle), 16
##   sparks of class 0x18 (time 2, alpha 0.6) and 3 of class 0x3d (time 6, alpha 0.7) on set 9, both endless (0x100100);
##   then one class-0x31 streak at a time (time 16, alpha 0.8 / 0.4 / 0.4, held: 0x180000), each letting the last go:
##   AURA_STREAKS.  Levels 4 / 5 / 6 (after BEGIN_STUN), the same colours, on their first frame only: a streak on the
##   resource's set (AURA_SETS; none for fighter 0x19), one on set 0x72 with the streak block {1, 1.4} and the sprite trail
##   FUN_00213500 of kind 10 on set 0x5d (scale 0.5, time 2, endless).  The other levels (0, the battle rule's 8 / 9) draw
##   nothing.  The 1010 point is one global of both sides (DAT_0043f1f4, `join`).
## The shakes (15 .. 17 too) are CameraShake's, the sounds BoutSound's, the other effect commands CommandFx's and EffectLights'.

const TICK := 1.0                         # DAT_00399570 at 60 Hz (the scheduler's +0x3c)
const SMOKE_MAX := 20                     # DAT_00469638 < 0x14
const SETS := 0x58                        # bone sets below are single matrix-array slots
## Bone-set table 0x43f098 (B03 0x43ea98; 16 bytes a set: u16 count, s16 first slot, 96-bit slot mask): the sets above 0x57
## that the scripts and the stun aura name.  FUN_0020cd30 walks the mask's bits below 0x58 and the emitters read the matrix
## array at that slot (fighter +0xb94 + 0x40 slot), the weapon bones 23..31 without FUN_0020d368's remap.  Not listed: 104
## (slots 64 / 72, past the walk) and 111 / 112 (slots 32..61, past the tracked matrices).
const SET_TABLE := {
	91: [4, 7, 11], 92: [8, 12], 93: [9, 13], 94: [15, 19], 95: [16, 20], 96: [17, 21], 97: [7, 8, 9], 98: [11, 12, 13],
	99: [15, 16, 17], 100: [19, 20, 21], 101: [14, 15, 19], 102: [3, 4, 7, 11, 14, 15, 19],
	103: [2, 5, 7, 8, 11, 12, 14, 15, 16, 19, 20], 105: [7, 11, 15, 19], 106: [24, 25, 26, 27, 28, 29, 30, 31],
	107: [9, 13, 23], 108: [9, 13, 23, 24], 109: [9, 13, 23, 24, 25], 110: [9, 13, 24, 25, 26, 27, 28, 29, 30, 31],
	113: [2, 5, 7, 8, 11, 12, 14, 15, 16, 19, 20], 114: [7, 8, 9, 11],
}
const SET_MIDPOINT := 0x8000
const TRACKED := [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29,
	30, 31, 64, 72, 78]                   # placement, root, body, weapon bones 21..29; the eyes (their trails); 78: the body's centre (CommandFx)
const WEAPON_FIRST := 23                  # matrix-array slots of the weapon bones 21..29
const WEAPON_LAST := 31
## Table 0x43fd38 (per resource id, FUN_0020d368): the slot each weapon bone 23..31 of a 0x8000 set reads, where it is not itself.
const WEAPON_SLOTS := {7: [23, 23, 25, 26, 27, 28, 29, 30, 31], 17: [23, 23, 25, 26, 27, 28, 29, 30, 31],
	27: [23, 29, 30, 24, 26, 25, 27, 28, 31], 35: [23, 23, 23, 26, 27, 28, 29, 30, 31], 36: [23, 23, 25, 26, 27, 23, 23, 30, 31],
	38: [23, 23, 25, 26, 27, 23, 23, 30, 31], 39: [23, 23, 25, 26, 27, 28, 29, 30, 31], 70: [23, 24, 23, 24, 27, 28, 29, 30, 31]}
## FUN_0020d340: a set number above 0x57 under bit 0x8000 stands for the word +2 of its table entry (0x43f098).
const SET_FIRST := {88: 0, 89: 0, 90: 0, 91: 2, 92: 2, 93: 2, 94: 14, 95: 14, 96: 14, 97: 8, 98: 12, 99: 16, 100: 20, 101: 14, 102: 14, 103: 14,
	104: 5, 105: 14, 106: 27, 107: 2, 108: 2, 109: 2, 110: 2, 111: 9, 112: 13, 113: 14, 114: 2}
const BONE_FX := 6016
const BONE_FX_AIR := 6017
const DUST_RING := 6018
const DUST_RING_AIR := 6019
const IMPACT_FX := 6022
const IMPACT_FX_B := 6025
const LINE_FX := 6026
const TRAIL := 1000
const TRAIL_NATURAL := 1024
const TRAIL_STOP := 1004
const TRAIL_HIT_FADE := -0.020833332       # FUN_00215e28: 0xbcaaaaaa
const TRAIL_HIT_TIME := 8.0
const SPRITES := 1020
const SPRITES_FLOOR := 1025
const RIBBON_SET := 1005
const STREAKS := 1006
const FOLLOW := 1010
const RIBBON_MODES := {0: [0x19, 5, 0x7c], 1: [0x18, 0x18, FighterSprites.COLOUR_KIND], 2: [9, 8, 0x7c]}   # 1005: class, count a bone, colour for 0xc1
const FLASH := 1016
const RIBBONS := 1018
const KILL_GROUP := 1019                  # FUN_00211b08: the side's group 2 side + 4 (EffectLights does its lights and dimming)
const SET_MIDDLE := 0x59                  # FUN_002154a0: the midpoint of both fighters' slot 1
const SET_FLOOR := 0                      # FUN_002154a0: slot 14's origin on the floor
const FLOOR_SLOT := 14
const BURSTS := 1029
const RAMP_WAIT := 160.0                  # FUN_002136a8(0.2, 60, 160): the frames before the ramp, its frames, its end
const RAMP_TIME := 60.0
const RAMP_END := 0.19999999
const EFFECTS_CLEAR := 1031
const STANDING := 1032
## FUN_00211588 [B03]: the aura of a Legend opponent (FUN_0020c0a0's arguments) and the standing trails (FUN_002178f8's).
const AURA_CLASS := 0x32
const AURA_TIME := 2.0
const AURA_ALPHA := 0.39999998
const AURA_SET := 0x67
const AURA_FLAGS := 0x180000              # FighterSprites.F_ETERNAL | F_GROUP_B
const AURA_SCALE := 1.5                   # the streak block {flags 0, scale 1.5} (the emitter's +0xf8 / +0xfc)
## The stun aura FUN_00210568 (the header; B03 code, [C disasm] for the stack arguments of FUN_0020c0a0).
const AURA_CODES := {1: 0x78, 2: 0x48, 3: 0x38, 4: 0x78, 5: 0x48, 6: 0x38}
const AURA_CHARGE_LAST := 3               # levels 1 .. 3: the charge; 4 .. 6 the charged state
const AURA_SLOT := 0x17                   # FUN_0020f7f8(fighter, 0x17, 1, 0, 0x100000): the 1010 point, followed
const AURA_LIGHT_LIFE := -5               # FUN_00204860(.., life -5, kind 2, the fighter, ..)
const AURA_LIGHT_KIND := 2
const AURA_SPARK_SET := 9
const AURA_SPARKS := [[0x18, 2.0, 0.59999996, 16], [0x3d, 6.0, 0.69999999, 3]]   # class, time, alpha, count a bone
const AURA_ENDLESS := 0x100100            # FighterSprites.F_ENDLESS | F_GROUP_B
const AURA_HELD := 0x180000               # FighterSprites.F_ETERNAL | F_GROUP_B
const AURA_STREAK := 0x31
const AURA_STREAK_TIME := 16.0
const AURA_STREAK_ALPHA := {1: 0.79999995, 2: 0.39999998, 3: 0.39999998, 4: 0.39999998, 5: 0.39999998, 6: 0.39999998}
## Per charge level: frame -> the set of the next streak.
const AURA_STREAKS := {1: {0: 0x60, 3: 0x5f, 6: 0x5e, 9: 0xe, 12: 2, 15: 0x5b, 18: 0x5c},
	2: {0: 0x5e, 8: 0xe, 16: 2, 24: 0x5b, 32: 0x5c}, 3: {2: 0x60, 10: 0x5f}}
const AURA_CHARGED_SET := 0x72
const AURA_CHARGED_BLOCK := [1, 1.39999998]   # the streak block {flags, scale} (sp + 0x30): x 1.4 twice
const AURA_TRAIL := [10, 0.5, 2, 0x5d]    # FUN_00213500(0.5, fighter, set 0x5d, time 2, kind 10, colour, 0x100100, handle)
const AURA_NO_SET_FIGHTER := 0x19
## The s16 table B03 0x439d50 [A10 0x43a350] by resource id (+0x2324): the levels 4 .. 6's first streak's set.  It is 64
## entries long; the reads of the resources from 64 on take the bytes of the ALPHA table after it (0x439dd0), as listed.
const AURA_SETS := [
	0x6b, 0x6b, 0x6b, 0x6c, 0x6c, 0x6c, 0x6c, 0x6b, 0x6b, 0x6b, 0x6b, 0x6e, 0x6b, 0x6b, 0x6c, 0x6b, 0x6b, 0x6b, 0x6b, 0x6c,
	0x6c, 0x6b, 0x6c, 0x6c, 0x6b, 0x6c, 0x6b, 0x6c, 0x6c, 0x6b, 0x6c, 0x6b, 0x6b, 0x6c, 0x6c, 0x6d, 0x6b, 0x6b, 0x6b, 0x6b,
	0x6b, 0x6b, 0x6b, 0x6b, 0x6b, 0x6b, 0x6b, 0x6b, 0x6b, 0x6b, 0x6b, 0x6b, 0x6b, 0x6b, 0x6b, 0x6b, 0x6b, 0x6b, 0x6b, 0x6b,
	0x6b, 0x6b, 0x6b, 0x6b, 0x6c, 0x6c, 0x6c, 0x6b, 0x6b, 0x6b, 0x6c, 0x6b, 0x6b, 0x6c, 0x6b, 0x6e, 0x6c, 0x6b, 0x6c, 0x6c,
	0x6c, 0x6c, 0x6c, 0x6c, 0x6c, 0x6b, 0x6c, 0x6c, 0x6c, 0x6c, 0x6c, 0x6c, 0x6c]
const STANDING_EYES := {0xf: [0x19, 0x1a], 0x26: [0x1a], 0x27: [0x19, 0x1a]}
const STANDING_TRAIL := [5, 14, 3, 0, 0x3c00, WeaponTrail.PALETTE_OWN, 0]   # time, points, mode, hue, scale 1.0 (half), palette, entry
const ABYSS := 0x26
const SET_BONE := 0xf000                  # 1010: a bone through FUN_0020d368 (else the slot's origin)
const SPRITES_MODE := 8                   # trail modes >= 8: sprite kind mode - 8
const FLOOR_FLAGS := 0x40000              # 1025
const FLOOR_COLOUR_FLAGS := 0x4000000     # 1025 kinds 8 / 9
const FLOOR_COLOUR_KINDS := [8, 9]
## FUN_00217de0: the bone set of a sprite trail per trail slot (0x442ed8; resource 0x1b 0x442f48, 0x23 0x442fb8).
const TRAIL_SETS := [23, 24, 23, 24, 23, 23, 23, 23, 23, 14, 2, 5, 7, 8, 9, 11, 12, 13, 14, 15, 16, 17, 15, 20, 21, 64, 72]
const TRAIL_SETS_RES := {0x1b: [23, 29, 30, 24, 26, 23, 23, 23, 23, 14, 2, 5, 7, 8, 9, 11, 12, 13, 14, 15, 16, 17, 15, 20,
	21, 64, 72], 0x23: [23, 23, 23, 23, 23, 23, 23, 23, 23, 14, 2, 5, 7, 8, 9, 11, 12, 13, 14, 15, 16, 17, 15, 20, 21, 64, 72]}
const TRAIL_SET_SWAP := {0xb: true, 0x4b: true}   # their set 23 becomes 31
const RING_SIZE := 0.29999998               # 6018 defaults: size, speed, life, smokes
const RING_SPEED := 0.5
const RING_LIFE := 60.0
const RING_COUNT := 6
const IMPACT_LIFE := 30.0
const IMPACT_SPEEDS := [0.375, 0.625]
const IMPACT_COUNTS := [3, 6]
const RING_JITTER := 0.125
const RING_LO := 0.75
const RING_SPAN := 0.25
const RING_SHRINK := 1.75
const DEF_SCALE := 0.099999994
const DEF_LIFE := 60.0
const DEF_TIME := 1.0
const SOUND_MAX := 0x10d
const DIR := -0.75                        # the bone's x axis x -0.75 (FUN_002a30d8)
const FIRST := 1.125                      # D0 - 1.125 tick < D: the first frame
const STEP := 0.074999996                 # 0.025 x 3 x L: the spacing of the trail smokes per metre of size
const LINE_STEP := 0.037499998            # 0.025 x 1.5 x L (B03 FUN_002a31b8)
const TRAIL_MAX := 10
const TRAIL_LO := 0.625
const TRAIL_SPAN := 0.75
const GROWTH := 0.024999999
const TURN := 0.0009999999
const SPIN := 0.005
const SINK := 0.00024999998
const SINK_MAX := -0.01
const DRAG := 0.9
const WIND := 0.125
const WET_STAGE := 19                     # DAT_00419c8c: 0344
const WET_LIFE := 0.25
const WET_PUSH := 0.074999996
const WET_K := 0.75
const SURF_WOOD := 2
const SURF_METAL := 7
const FLIPS := [1, 2, 3, 0]                  # FUN_002a2b38: random & 3 -> sprite +0x4d (bit 0 u, bit 1 v: FUN_00110d30's UV
                                             # corners 0123 / 1032 / 2301 / 3210 for 0 .. 3 [C code])

var tasks: Array = []                     # [{slot, to (6026's second bone, else -1), air, s, life, t, t0, colour}]
var rings: Array = []                     # [{slot, air, size, speed, life, n, colour}] (one frame each)
var pending_breaks: Array = []            # [{slot, power, posed}] from 6022 / 6025 this frame
var breaks: Array = []                    # [{at: Vector3, power}] of the last step, for the host's breakables
var smoke: Array = []                     # [{p, v, size, base, grow, life, life0, turn, spin, flip, colour, wet, tex}]
var textures := {}                        # surface class -> [Texture2D] (StageFx.smoke)
var stage_id := -1
var resource_id := 0                      # fighter +0x2324 (the weapon slot table's row)
var trail_springs := [-1, -1]             # trail slot 9's springs flagged 2 / 1 (WeaponTrail.bone_springs of extras.sc3_swing)
var fighter_id := 0                       # fighter +0x2320 (the trails' hue and palette)
var trails: Array = []                    # live WeaponTrail
var trail_slots := {}                     # trail slot -> its WeaponTrail (fighter +0x3c28 + 12 slot)
var samplers := {}                        # trail slot -> WeaponTrail.Sampler (+0x3c24 + 12 slot)
var new_samplers := []                    # the trail slots whose sampler has not run yet
var fx_sprites := {}                      # sprite id -> Texture2D of the effect set (fx_0000.glb, WeaponTrail.load_pack)
var fx_palettes := {}                     # sprite id -> [Texture2D per palette]
var sprites: FighterSprites               # the sprite system's groups (1020 / 1025, trail modes >= 8)
var ramps: Array = []                     # 1029's live brightness ramps: [frames to wait, share, the word written or -1]
var inhales: Array = []                   # live InhaleFx (Abyss's standing effect)
var shown := true                         # the fighter drawn (its +0x22d0 object's +0x69; the host's): the inhale's draw type
var aura_of := Callable()                 # () -> the aura's colour code or -1 (RoundFlow.aura_of on this side's fighter)
var lights: EffectLights                  # the host's effect lights (the stun aura's; null: none)
var owner := 0                            # the fighter (EeMem address): the stun aura light's owner
var aura_level := 0                       # the stun aura's words (0x528500 + 0x18 side): the level shown,
var aura_t := 0.0                         # its frame count (+0x10),
var aura_groups: Array = [null, null, null]   # its handles +4 / +8 / +0xc (FighterSprites.Group)
var aura_light: EffectLights.Light        # and +0x14
var rng: GameRng                          # libc rand: the smokes, the bone trails and the rings (A10 0x29e5d8 .. 0x2a3b64) [C]
var meshes := {}                          # Texture2D -> MultiMeshInstance3D
var _prev := {}                           # slot -> last frame's world transform
var _host: StageFx
var _parent: Node


## textures: StageFx.smoke; host / parent: where the billboards go (null: no drawing, the tests).
func _init(smoke_textures: Dictionary, stage := -1, seed_value := 0, host: StageFx = null, parent: Node = null) -> void:
	textures = smoke_textures
	stage_id = stage
	rng = GameRng.seeded(seed_value)
	sprites = FighterSprites.new(seed_value)
	_host = host
	_parent = parent


## The host's generator from now on, for the smokes, the sprite system and the inhale (the game's one state of each generator).
func share(shared: GameRng) -> void:
	rng = shared
	sprites.share(shared)
	for ih: InhaleFx in inhales:
		ih._rng = shared


## The other side's effects `other`: both sides have one last 1010 point (FighterSprites.join).
func join(other: FighterFx) -> void:
	sprites.join(other.sprites)


## `extras.sc3_fx_pack` of an instanced fx_0000.glb: Godot puts the glb's root node under a scene root, so the extras sit on
## the scene root or on one of its children.
static func fx_pack(scene: Node) -> Dictionary:
	for n: Node in [scene] + scene.get_children():
		var ex: Dictionary = n.get_meta("extras", {})
		if ex.has("sc3_fx_pack"):
			return ex.sc3_fx_pack
	return {}


## Slot `slot` of the last pass (before this frame's: the matrices a script's command sees), `now`'s for a slot not kept.
func last_world(slot: int, now: Callable) -> Transform3D:
	return _prev[slot] if _prev.has(slot) else now.call(slot)


func is_shown() -> bool:
	return shown


## The slots of bone set `k` (FUN_0020d130 / FUN_0020d218): a slot below 0x58, else the table's; bit 0x8000 one bone through
## FUN_0020d368 (`res` = the resource id).
static func set_slots(k: int, res := 0) -> Array:
	if k & SET_MIDPOINT:
		var b := k & 0xff
		b = SET_FIRST.get(b, b) if b >= SETS else b
		if b >= WEAPON_FIRST and b <= WEAPON_LAST:
			return [(WEAPON_SLOTS[res] as Array)[b - WEAPON_FIRST] if WEAPON_SLOTS.has(res) else b]
		return [b]
	if k < SETS:
		return [k]
	return SET_TABLE.get(k, [])


## An effect command of the motion VM (MotionVM.on_effect: args[0] = the id; `times` = the running channel's frame and
## length and the attack's end frame or -1 when it ran, FighterMotion; `posed`: it ran after this frame's pose, CommandFx.Source).
## Returns true when it is ported.
func command(args: PackedInt32Array, times := Vector3(0.0, 0.0, -1.0), posed := false) -> bool:
	if args.is_empty():
		return false
	match args[0]:
		TRAIL:
			return _trail(args, times, 0)
		TRAIL_NATURAL:
			return _trail(args, times, WeaponTrail.NATURAL)
		TRAIL_STOP:
			return _trail_stop(args)
		SPRITES:
			return _sprites(args, times, false)
		SPRITES_FLOOR:
			return _sprites(args, times, true)
		RIBBON_SET:
			return _ribbon_set(args, times)
		STREAKS:
			return _streaks(args)
		FOLLOW:
			return _follow(args)
		FLASH:                                       # FUN_00212088 (kind a1 at the set a2)
			return args.size() == 3 and (sprites.start_flash(args[2], args[1]) != null or args[2] == FighterSprites.FOLLOW_SET)
		RIBBONS:
			return _ribbons(args)
		BURSTS:
			return _bursts()
		EFFECTS_CLEAR:
			clear_side()
			return true
		KILL_GROUP:
			sprites.clear_group(false)
			ramps.clear()
			return true
		STANDING:
			standing()
			return true
	if args.size() < 2:
		return false
	match args[0]:
		BONE_FX, BONE_FX_AIR:
			return _bone_fx(args)
		DUST_RING, DUST_RING_AIR:
			return _dust_ring(args)
		IMPACT_FX, IMPACT_FX_B:
			return _impact(args, posed)
		LINE_FX:
			return _line_fx(args)
	return false


func _bone_fx(args: PackedInt32Array) -> bool:
	var argc := args.size()
	var s := EeMem.half(args[2]) if argc > 2 else DEF_SCALE
	var life := (EeMem.half(args[3]) if argc > 3 else DEF_LIFE)
	var t := (EeMem.half(args[4]) if argc > 4 else DEF_TIME)
	for slot in set_slots(args[1], resource_id):
		tasks.append({slot = int(slot), to = -1, air = args[0] == BONE_FX_AIR, s = s, life = life, t = t, t0 = t, colour = Color.WHITE})
	return true


## 6026 (case 0x178a): a task for each bone of the first set with each of the second.
func _line_fx(args: PackedInt32Array) -> bool:
	if args.size() < 3 or args.size() > 7:
		return true
	var s := EeMem.half(args[3]) if args.size() > 3 else DEF_SCALE
	var life := EeMem.half(args[4]) if args.size() > 4 else DEF_LIFE
	var t := EeMem.half(args[5]) if args.size() > 5 else DEF_TIME
	for slot in set_slots(args[1], resource_id):
		for to in set_slots(args[2], resource_id):
			tasks.append({slot = int(slot), to = int(to), air = false, s = s, life = life, t = t, t0 = t, colour = Color.WHITE})
	return true


## 6018 / 6019 (sc3_cmd_exec cases 0x1782 / 0x1783): the inner ring takes half the speed and half the smokes.
func _dust_ring(args: PackedInt32Array) -> bool:
	var argc := args.size()
	var size := EeMem.half(args[2]) if argc > 2 else RING_SIZE
	var speed := EeMem.half(args[3]) if argc > 3 else RING_SPEED
	var life := EeMem.half(args[4]) if argc > 4 else RING_LIFE
	var n := (args[5] & 0xffff) if argc > 5 else RING_COUNT
	var air := args[0] == DUST_RING_AIR
	for slot in set_slots(args[1], resource_id):
		rings.append({slot = int(slot), air = air, size = size, speed = speed * 0.5, life = life, n = (n >> 1) & 0xff, colour = Color.WHITE})
		rings.append({slot = int(slot), air = air, size = size, speed = speed, life = life, n = n & 0xff, colour = Color.WHITE})
	return true


## 6022 / 6025 (cases 0x1786 / 0x1789): size a2 / 100 when 1..99, else no smoke; strength a3 / 100 > 0 hits the breakables.
func _impact(args: PackedInt32Array, posed: bool) -> bool:
	if args.size() > 3 and args[3] * 0.01 > 0.0:
		var first := set_slots(args[1], resource_id)
		if not first.is_empty():
			pending_breaks.append({slot = int(first[0]), power = args[3] * 0.01, posed = posed})
	var size := -0.25
	if args.size() > 2 and args[2] - 1 >= 0 and args[2] - 1 < 99:
		size = args[2] * 0.01
	if size <= 0.0:
		return true
	for slot in set_slots(args[1], resource_id):
		for k in 2:
			rings.append({slot = int(slot), air = false, size = size, speed = size * IMPACT_SPEEDS[k], life = IMPACT_LIFE,
					n = IMPACT_COUNTS[k], colour = Color.WHITE})
	return true


## Cases 1000 / 1024 (0x176378) -> FUN_00217de0 -> FUN_00218100: start or restart the trail of slot a1 (WeaponTrail).
func _trail(args: PackedInt32Array, times: Vector3, flags: int) -> bool:
	var argc := args.size()
	if argc < 2:
		return false
	var slot := args[1]
	var t := args[2] if argc > 2 else WeaponTrail.TO_END
	var pts := args[3] if argc > 3 else -1
	var mode := args[4] if argc > 4 else 0
	var hue := args[5] if argc > 5 else WeaponTrail.HUE_OWN
	var scale := EeMem.half(args[6]) if argc > 6 else 1.0
	var pal := args[7] if argc > 7 else WeaponTrail.PALETTE_OWN
	var entry := args[8] if argc > 8 else 0
	if slot == WeaponTrail.GATED_SLOT and (resource_id < 0 or resource_id >= WeaponTrail.SLOT1_GATE.size()
			or WeaponTrail.SLOT1_GATE[resource_id] < 2):
		return true
	if fighter_id in WeaponTrail.ALPHA5_CHARS and mode == 0:
		entry = WeaponTrail.ALPHA5_ENTRY
	if entry < 0 or entry >= WeaponTrail.ALPHA_REGS.size() or WeaponTrail.blend_of(WeaponTrail.ALPHA_REGS[entry]).is_empty():
		return false                                  # past the table or entry 7's C = Ad: not ported (no command passes a8)
	var res23 := false
	if (mode + 1) & 0xffff < 2:
		res23 = slot not in WeaponTrail.WIDE_SLOTS and resource_id == WeaponTrail.WIDE_RESOURCE
		mode = 2 if slot in WeaponTrail.WIDE_SLOTS or res23 else 1
	if mode == -2:
		mode = 1
	if mode >= SPRITES_MODE:
		return _sprite_trail(slot, t, mode - SPRITES_MODE, hue, times)
	var ribbon := WeaponTrail.RIBBON_WIDTHS.has(mode)  # modes 2 / 3: FUN_00217560 [B03 0x217078], kind 1's ribbon
	if not ribbon and not WeaponTrail.MODE_KINDS.has(mode):
		return false
	if mode == 6:
		scale *= WeaponTrail.MODE6_SCALE
		hue = WeaponTrail.WHITE
	var tr: WeaponTrail = trail_slots.get(slot)
	if tr == null:
		var sm: WeaponTrail.Sampler = samplers.get(slot)
		if sm == null:
			sm = WeaponTrail.trail_sampler(resource_id, slot, trail_springs)
			if sm == null:
				return false
			samplers[slot] = sm
			new_samplers.append(slot)
		tr = WeaponTrail.new()
		tr.slot = slot
		tr.head = sm.head
		trails.append(tr)
		trail_slots[slot] = tr
	tr.palette = WeaponTrail.palette_of(pal, fighter_id)
	tr.alpha_reg = WeaponTrail.ALPHA_REGS[entry]
	tr.start(scale, t, pts, WeaponTrail.RIBBON_KIND if ribbon else WeaponTrail.MODE_KINDS[mode], hue, flags, fighter_id, times)
	tr.ribbon = ribbon
	tr.width = WeaponTrail.ribbon_width(mode, slot, res23) if ribbon else 0.0
	return true


## FUN_00217de0 with mode >= 8: FUN_002139e8 on the trail slot's bone set.
func _sprite_trail(slot: int, t: int, kind: int, colour: int, times: Vector3) -> bool:
	if slot < 0 or slot >= TRAIL_SETS.size():
		return false
	var k: int = (TRAIL_SETS_RES.get(resource_id, TRAIL_SETS) as Array)[slot]
	if TRAIL_SET_SWAP.has(resource_id) and k == WEAPON_FIRST:
		k = WEAPON_LAST
	var time := -1 if t & WeaponTrail.TO_END == WeaponTrail.TO_END else t & WeaponTrail.TO_END
	return sprites.start(kind, 1.0, time, set_slots(k, resource_id), colour, 0, times, fighter_id) != null


## The battle rules' puffs (BattleRules.life_rate, FUN_001d5150: Poison, Regeneration, rule 0x3e): FUN_002139e8 on bone set
## `set` with particle scale `scale`, `time` frames, `kind` and `colour` (HitReact.on_puff).
func puff(scale: float, set: int, time: int, kind: int, colour: int) -> bool:
	return sprites.start(kind, scale, time, set_slots(set, resource_id), colour, 0, Vector3.ZERO, fighter_id) != null


## Cases 1020 (0x3fc) / 1025 (0x401): FUN_002139e8 with 6 or 7 arguments.
func _sprites(args: PackedInt32Array, times: Vector3, on_floor: bool) -> bool:
	var argc := args.size()
	if argc != 6 and argc != 7:
		return false
	var kind := args[1]
	var scale := EeMem.half(args[2])
	var k := args[4] if on_floor else args[5]
	var time := args[5] if on_floor else args[3]
	var colour := args[6] if argc == 7 else FighterSprites.COLOUR_KIND
	var flags := 0
	if on_floor:
		flags = FLOOR_FLAGS | (FLOOR_COLOUR_FLAGS if kind in FLOOR_COLOUR_KINDS else 0)
	if k & SET_MIDPOINT:
		return false                             # FUN_0020d130 reads such a set as a table entry
	return sprites.start(kind, scale, time, set_slots(k, resource_id), colour, flags, times, fighter_id) != null


## Case 1005 (0x3ed): FUN_002136e0 (set a1, time a2 in frames, < 0 to the motion's end, mode a3, colour a4 or 0xc1): the group of
## RIBBON_MODES[a3], 0xc1 the mode's own colour.  Nothing with another count of arguments or mode.  Set 0x5a runs on the
## 1010 point, without one nothing: the bolt that strikes the lying fighter in Nightmare's 2A+B throw (its motions 0x2328 / 0x2329;
## regression: `set_slots` has no such set, so no bolt came).
func _ribbon_set(args: PackedInt32Array, times: Vector3) -> bool:
	var argc := args.size()
	if argc != 4 and argc != 5 or not RIBBON_MODES.has(args[3]) or args[1] & SET_MIDPOINT:
		return false
	var md: Array = RIBBON_MODES[args[3]]
	var colour := args[4] if argc == 5 else FighterSprites.COLOUR_KIND
	if colour == FighterSprites.COLOUR_KIND:
		colour = md[2]
	var t := times.y - times.x if args[2] < 0 else float(args[2])
	t = t if t > 0.0 else 1.0
	if args[1] == FighterSprites.FOLLOW_SET:
		sprites.start_following(md[0], t, 1.0, md[1], colour, 0, fighter_id)
		return true
	return sprites.start_class(md[0], t, 1.0, md[1], set_slots(args[1], resource_id), colour, 0, fighter_id) != null


## Case 1006 (0x3ee): FUN_00213868 with 4 .. 7 arguments (the executor's 6 / 7 pass {a5, 1 or half a6} as the emitter's
## flags and scale).
func _streaks(args: PackedInt32Array) -> bool:
	var argc := args.size()
	if argc < 4 or argc > 7:
		return false
	var k := args[1]
	if k & SET_MIDPOINT:
		return false                             # FUN_0020d130 reads such a set as a table entry
	var colour := args[4] if argc >= 5 else FighterSprites.COLOUR_KIND
	var flags := args[5] if argc >= 6 else 0
	var scale := EeMem.half(args[6]) if argc == 7 else 1.0
	return sprites.start_streaks(args[3], args[2], set_slots(k, resource_id), colour, flags, scale, fighter_id) != null


## Case 1010 (0x3f2): FUN_0020fce0 (fighter, a1, a2 or 0, no offset).
func _follow(args: PackedInt32Array) -> bool:
	var argc := args.size()
	if argc < 2 or argc > 6:
		return false
	var bone := args[1] & 0xfff
	var b: int = SET_FIRST.get(bone, bone) if bone >= SETS else bone   # FUN_0020d340
	var live := argc > 2 and args[2] != 0
	if args[1] & SET_BONE == 0:
		sprites.start_follow(b, null, live)
		return true
	var vv := sprite_vectors(b)
	if vv.is_empty():
		return false
	sprites.start_follow(int(vv[0]), vv[1], live)
	return true


## Case 1018 (0x3fa): FUN_00212088 (the class-23 flash) and FUN_0020c588 of class 9 on the set a1 (0x5a without it).
func _ribbons(args: PackedInt32Array) -> bool:
	var argc := args.size()
	if argc > 2:
		return false
	var k := args[1] if argc == 2 else FighterSprites.FOLLOW_SET
	if k & SET_MIDPOINT:
		return false                             # FUN_0020d130 reads such a set as a table entry
	var slots := [] if k == FighterSprites.FOLLOW_SET else set_slots(k, resource_id)
	if k != FighterSprites.FOLLOW_SET and slots.is_empty():
		return false
	var flash := sprites.start_flash(k)
	return sprites.start_ribbons(slots, fighter_id) != null or flash != null


## Case 1029 (0x405, any arguments): FUN_00213c80 [0x213798 B03]: the brightness ramp FUN_002136a8 and the bursts (classes 0x37 /
## 0x38); FUN_0020ffc0 (DAT_0043f7e4 = 1), read by the array update no call reaches, is not ported.
func _bursts() -> bool:
	ramps.append([RAMP_WAIT, 0.0, -1.0])
	return not sprites.start_bursts(fighter_id).is_empty()


## FUN_002136f0, a frame of each ramp: after its wait the word +0x410 from 1 (what the last frame's end left) to RAMP_END,
## where it stays until the side's group is killed.
func _ramp_step() -> void:
	for r: Array in ramps:
		if r[0] > 0.0:
			r[0] -= 1.0
		else:
			r[2] = 1.0 - r[1] + RAMP_END * r[1]
			r[1] = minf(r[1] + 1.0 / RAMP_TIME, 1.0)


## The brightness word this side's ramps write this frame, `now` without one.  The frame's end sets it back to 1 (FUN_001447e8), so
## in the game only the effects whose tasks run after the ramp's are darker, the port darkens all [port].
func brightness(now := 1.0) -> float:
	for r: Array in ramps:
		if r[2] >= 0.0:
			now = r[2]
	return now


## FUN_002154a0 [0x215988]: the point of set `k` for an effect light (1011 .. 1015, FUN_00204700): 0x59 the midpoint of
## both fighters' slot 1 (FUN_00103080 at 0.5), 0 slot 14's origin at the floor's height, 0x5a the 1010 point (a Follow,
## null without one), else the origin of the set's slot (FUN_0020ce58 [0x20d340]: a slot below 0x58, a table set's first),
## with bit 0xf000 M v0 of the bone (FUN_0020ce80 [0x20d368], `sprite_vectors`).  `now` / `other`: this frame's slot matrices
## of this fighter and of the opponent (fighter +0xb94, +0x22cc's +0xb94); `ground` (x, z) -> Vector2(height, surface).
func set_point(k: int, now: Callable, other: Callable, ground: Callable) -> Variant:
	var s := k & 0xfff
	if s == SET_MIDDLE:
		var a: Vector3 = (now.call(1) as Transform3D).origin
		var b: Vector3 = (other.call(1) as Transform3D).origin if other.is_valid() else a
		return a.lerp(b, 0.5)
	if s == SET_FLOOR:
		var p: Vector3 = (now.call(FLOOR_SLOT) as Transform3D).origin
		if ground.is_valid():
			p.y = (ground.call(p.x, p.z) as Vector2).x
		return p
	if s == FighterSprites.FOLLOW_SET:
		return sprites.follow
	var slot: int = SET_FIRST.get(s, s) if s >= SETS else s
	if k & SET_BONE:
		var vv := sprite_vectors(slot)
		if not vv.is_empty():
			return (now.call(int(vv[0])) as Transform3D) * (vv[1] as Vector3)
	return (now.call(slot) as Transform3D).origin


## 1031 / FUN_002101a8 [B03]: the side's effect groups killed (the sprite groups, the inhale's master, whose child drains), or
## with `shared` the shared groups 2 / 3 (the inhale's children end at once); either drops the last 1010 point.
func clear_side(shared := false) -> void:
	sprites.follow = null                         # FUN_0020f7e8
	if shared:
		for ih: InhaleFx in inhales:
			ih.free_draw()
		inhales.clear()
		return
	sprites.clear()
	ramps.clear()
	for ih: InhaleFx in inhales:
		ih.master = false                         # FUN_002f8dc8: the child's +0x144 = 0
	aura_forget()                                 # FUN_002104f8


## FUN_002104f8: the stun aura's words zeroed (the level, the handles; the count and the groups run on).
func aura_forget() -> void:
	aura_level = 0
	aura_groups = [null, null, null]
	aura_light = null


## FUN_00210568: one frame of the stun aura for stun level `level` (value 0x13); the caller skips it while
## FUN_001997d8(0x419754) holds (EffectLights.held).
func aura_step(level: int) -> void:
	if level != aura_level:
		for g in aura_groups:
			FighterSprites.release(g)                 # FUN_00210530
		aura_groups = [null, null, null]
		if aura_light:
			EffectLights.fade(aura_light)             # FUN_00204820
			aura_light = null
		aura_level = level
		aura_t = 0.0
	var t := aura_t
	aura_t = t + 1.0
	var code: int = AURA_CODES.get(level, -1)
	if code < 0:
		return
	var first := t <= 0.0 and 0.0 < t + 1.0
	if level <= AURA_CHARGE_LAST:
		if first:
			var fol := sprites.start_follow(AURA_SLOT, null, true)
			if lights and fol:
				aura_light = lights.create(null, EffectLights.hsv_of(code, fighter_id), AURA_LIGHT_LIFE, AURA_LIGHT_KIND,
						owner, fol, false, _aura_light_end)
			var sp: Array = AURA_SPARKS[0]
			aura_groups[0] = sprites.start_class(sp[0], sp[1], sp[2], sp[3], set_slots(AURA_SPARK_SET, resource_id), code,
					AURA_ENDLESS, fighter_id)
			sp = AURA_SPARKS[1]
			aura_groups[2] = sprites.start_class(sp[0], sp[1], sp[2], sp[3], set_slots(AURA_SPARK_SET, resource_id), code,
					AURA_ENDLESS, fighter_id)
		var k: int = (AURA_STREAKS[level] as Dictionary).get(int(t), -1) if t == floorf(t) else -1
		if k >= 0:
			FighterSprites.release(aura_groups[1])
			aura_groups[1] = _aura_streak(k, level, code)
		return
	if not first:
		return
	if fighter_id != AURA_NO_SET_FIGHTER and resource_id >= 0 and resource_id < AURA_SETS.size():
		aura_groups[0] = _aura_streak(AURA_SETS[resource_id], level, code)
	aura_groups[1] = _aura_streak(AURA_CHARGED_SET, level, code, AURA_CHARGED_BLOCK)
	aura_groups[2] = sprites.start(AURA_TRAIL[0], AURA_TRAIL[1], AURA_TRAIL[2], set_slots(AURA_TRAIL[3], resource_id), code,
			AURA_ENDLESS, Vector3(0.0, 0.0, -1.0), fighter_id)


## FUN_0020c0a0 of the aura's class-0x31 streak (one a bone, held) on set `k`; `block` the streak block {flags, scale}
## (FUN_002078b8: none -> {0, 1}; flags bit 0 widens by 1.4).
func _aura_streak(k: int, level: int, code: int, block := [0, 1.0]) -> FighterSprites.Group:
	var g := sprites.start_class(AURA_STREAK, AURA_STREAK_TIME, AURA_STREAK_ALPHA[level], 1, set_slots(k, resource_id), code,
			AURA_HELD, fighter_id)
	if g:
		g.streak_scale = float(block[1]) * (FighterSprites.STREAK_WIDE if int(block[0]) & FighterSprites.STREAK_FLAG_WIDE else 1.0)
	return g


## FUN_00204fb0's handle clear: the light's end forgets it.
func _aura_light_end(t: EffectLights.Light) -> void:
	if aura_light == t:
		aura_light = null


## 1032 / FUN_00211588 [B03]: the standing effects' restart (the header): the computer's Legend aura (`aura_of`), the eyes'
## trails and Abyss's inhale.
func standing() -> void:
	sprites.follow = null                         # FUN_0020f7e8; FUN_002046c8: EffectLights.forget_sides
	aura_forget()                                 # FUN_002104f8
	var aura: int = aura_of.call() if aura_of.is_valid() else -1
	if aura >= 0:
		var g := sprites.start_class(AURA_CLASS, AURA_TIME, AURA_ALPHA, 1, set_slots(AURA_SET, resource_id), aura,
				AURA_FLAGS, fighter_id)
		if g:
			g.streak_scale = AURA_SCALE
	for slot in STANDING_EYES.get(fighter_id, []):
		_trail(PackedInt32Array([TRAIL, slot] + STANDING_TRAIL), Vector3(0.0, 0.0, -1.0), WeaponTrail.HOLD)
	if fighter_id == ABYSS:
		inhales.append(InhaleFx.new(rng))         # FUN_002e6798


## FUN_0020d368 for the sprite system: [matrix slot, v0, v1, half width] of a bone slot (weapon bones through the trail
## table, their row's width; body slots 0x4433a0 x 0x439720[fighter id]), [] none.
func sprite_vectors(slot: int) -> Array:
	if slot >= WEAPON_FIRST and slot <= WEAPON_LAST:
		var sm := WeaponTrail.sampler_for(resource_id, slot - WEAPON_FIRST)
		return [sm.matrix_slot, sm.tip_local, sm.base_local, sm.width] if sm else []
	if slot >= 0 and slot < FighterSprites.BODY_VECTORS.size():
		var v: Array = FighterSprites.BODY_VECTORS[slot]
		return [slot, v[0], v[1], FighterSprites.BODY_WIDTHS[slot] * FighterSprites.fighter_width(fighter_id)]
	return []


## Case 1004 (0x3ec): FUN_00216498 (all slots) / FUN_002164f0 (slot a1): the slot is free, the trail's time ends.
func _trail_stop(args: PackedInt32Array) -> bool:
	var which: Array = trail_slots.keys() if args.size() < 2 else [args[1]]
	for slot in which:
		var tr: WeaponTrail = trail_slots.get(slot)
		if tr == null:
			continue
		trail_slots.erase(slot)
		if tr.flags & WeaponTrail.HOLD == 0:
			tr.time = 0.0
			tr.fade = WeaponTrail.FADE
	return true


## FUN_00215e28 (B03; the hit sparks' contact helper on the attacker's slot 0 / 1 / 0x14 / 0x17): the slot's trail freezes
## (flags 8) and fades over 8 more frames (+0x64 = -1/48, +0x54 = 8) and leaves the slot.  Returns whether there was one.
func trail_hit(slot: int) -> bool:
	var tr: WeaponTrail = trail_slots.get(slot)
	if tr == null:
		return false
	tr.flags |= WeaponTrail.FROZEN
	tr.fade = TRAIL_HIT_FADE
	tr.time = TRAIL_HIT_TIME
	trail_slots.erase(slot)
	return true


## The samplers record (the first run also last frame's matrices, FUN_00218ec8), then each trail runs FUN_00216e58.
func _trails_step(cur: Dictionary, slot_world: Callable) -> void:
	for slot in samplers:
		var sm: WeaponTrail.Sampler = samplers[slot]
		var b := sm.base_matrix_slot()
		for s in [sm.matrix_slot, b]:
			if not cur.has(s):
				cur[s] = slot_world.call(s)
		var now: Transform3D = cur[sm.matrix_slot]
		if new_samplers.has(slot):
			sm.record(_prev.get(sm.matrix_slot, now), _prev.get(b, cur[b]))
		sm.record(now, cur[b])
	new_samplers.clear()
	var keep: Array = []
	for tr: WeaponTrail in trails:
		var alive := tr.update(samplers[tr.slot], TICK)
		if tr.time <= 0.0 and trail_slots.get(tr.slot) == tr:
			trail_slots.erase(tr.slot)
		if alive:
			keep.append(tr)
			tr.draw(_parent, fx_sprites, fx_palettes)
		else:
			tr.free_mesh()
	trails = keep


## FUN_002a3a18: one frame of a ring task, `n` smokes around the bone's floor point or (`air`) the bone.
func _ring_step(rg: Dictionary, now: Transform3D, ground: Callable) -> void:
	var g: Vector2 = ground.call(now.origin.x, now.origin.z)
	var p := now.origin if rg.air else Vector3(now.origin.x, g.x + rg.size * 0.5, now.origin.z)
	var n: int = rg.n
	var a := rng.libc_float()                    # drawn before the count's test
	if n == 0:
		return
	for i in n:
		var k := rng.libc_float() * RING_SPAN + RING_LO
		var sp: float = rg.speed * k
		var ang := a + (rng.libc_float() - 0.5) * RING_JITTER
		a += 1.0 / n
		var v := Vector3(sin(ang * TAU) * sp, 0.0, cos(ang * TAU) * sp)
		spawn(rg.size * (RING_SHRINK - k), rg.life, p, v, rg.colour, int(g.y))


## The 1010 points' frame, run for both sides before either's `step` (FighterSprites.step_points).
func step_points(slot_world: Callable) -> void:
	sprites.step_points(slot_world, func(s: int) -> Transform3D: return last_world(s, slot_world))


## One frame (after the pose): `slot_world(slot) -> Transform3D` gives a matrix-array slot's world matrix, `ground(x, z) ->
## Vector2(floor height (< 0: none), surface class (-1: none))` the collision under a point, `wind` the stage wind (or null).
func step(slot_world: Callable, ground: Callable, wind: StageWind = null) -> void:
	var cur := {}
	var keep: Array = []
	for slot in TRACKED:                          # every frame: a new task's first frame needs last frame's matrix
		cur[slot] = slot_world.call(slot)
	for slot: int in trail_springs:
		if slot >= 0:
			cur[slot] = slot_world.call(slot)
	for tk in tasks:
		for slot: int in [tk.slot, tk.to]:
			if slot >= 0 and not cur.has(slot):
				cur[slot] = slot_world.call(slot)
	for tk in tasks:
		if tk.t <= 0.0:
			continue
		tk.t -= TICK
		keep.append(tk)
		if tk.to < 0:
			_bone_step(tk, cur[tk.slot], _prev.get(tk.slot, cur[tk.slot]), ground)
		else:
			_line_step(tk, cur[tk.to], cur[tk.slot], ground)
	tasks = keep
	breaks.clear()
	for pb in pending_breaks:                       # the case reads the array it finds: last frame's unless the pose was written
		var at := (slot_world.call(pb.slot) as Transform3D if pb.posed else last_world(pb.slot, slot_world)).origin
		breaks.append({at = Vector3(at.x, 0.0, at.z), power = pb.power})
	pending_breaks.clear()
	for rg in rings:
		_ring_step(rg, cur[rg.slot] if cur.has(rg.slot) else slot_world.call(rg.slot), ground)
	rings.clear()
	_init_new()
	for sm in smoke.duplicate():                    # the ones made in this pass too: their tasks stand behind it [C capture]
		_smoke_step(sm, ground, wind)
	_trails_step(cur, slot_world)
	var now := func(s: int) -> Transform3D: return cur[s] if cur.has(s) else slot_world.call(s)
	var last := func(s: int) -> Transform3D: return _prev[s] if _prev.has(s) else now.call(s)
	_ramp_step()
	sprites.step(now, last, ground, sprite_vectors)
	sprites.draw(_host, _parent, fx_sprites)
	var live_inhales: Array = []
	for ih: InhaleFx in inhales:                  # the shared group 2 runs before the side's group (the master) [L]
		if ih.step((now.call(InhaleFx.SLOT) as Transform3D).origin):
			ih.draw(_host, _parent, fx_sprites.get(InhaleFx.SPRITE), shown)
			live_inhales.append(ih)
		else:
			ih.free_draw()
	inhales = live_inhales
	_prev = cur
	_draw()


func _on_floor(m: Transform3D, s: float, ground: Callable) -> Vector3:
	var g: Vector2 = ground.call(m.origin.x, m.origin.z)
	return Vector3(m.origin.x, g.x + s * 0.5, m.origin.z)


## FUN_0037f4a0 and its two copies: a point without a floor takes the other's height; [p, q], or nothing with no floor under either.
static func _over_floor(p: Vector3, q: Vector3, ground: Callable) -> PackedVector3Array:
	var fp: float = (ground.call(p.x, p.z) as Vector2).x
	var fq: float = (ground.call(q.x, q.z) as Vector2).x
	if fp < 0.0:
		if fq < 0.0:
			return []
		p.y = q.y
	elif fq < 0.0:
		q.y = p.y
	return [p, q]


func _bone_step(tk: Dictionary, now: Transform3D, last: Transform3D, ground: Callable) -> void:
	var s: float = tk.s
	var ends := _over_floor(now.origin if tk.air else _on_floor(now, s, ground), last.origin if tk.air else _on_floor(last, s, ground), ground)
	if ends.is_empty():
		return
	var p := ends[0]
	var way := ends[1] - p
	var dist := way.length()
	var d := way / dist if dist > 0.0 else Vector3.ZERO  # the EE's 1 / 0 is the largest float: 0 x it = 0
	var push := d + now.basis.x * DIR
	if tk.t0 - TICK * FIRST < tk.t:
		spawn(s, tk.life, p, push * s, tk.colour, int((ground.call(p.x, p.z) as Vector2).y))
		return
	_lay(tk, p, d, dist, STEP, push, ground)


## B03 FUN_002a31b8: resting smokes on the floor between two bones.
func _line_step(tk: Dictionary, from: Transform3D, to: Transform3D, ground: Callable) -> void:
	var ends := _over_floor(_on_floor(from, tk.s, ground), _on_floor(to, tk.s, ground), ground)
	if ends.is_empty():
		return
	var way := ends[1] - ends[0]
	_lay(tk, ends[0], way.normalized(), way.length(), LINE_STEP, Vector3.ZERO, ground)


## The smokes from `p` along `d` over `dist` metres, `step_size` x life x size apart, each with the velocity `push` x its size.
func _lay(tk: Dictionary, p: Vector3, d: Vector3, dist: float, step_size: float, push: Vector3, ground: Callable) -> void:
	var spacing: float = tk.life * step_size
	if spacing <= 0.0 or dist <= 0.0:
		return
	var along := 0.0
	for n in TRAIL_MAX:
		var s2: float = tk.s * (rng.libc_float() * TRAIL_SPAN + TRAIL_LO)
		var pt := p + d * along
		var g: Vector2 = ground.call(pt.x, pt.z)
		if tk.air or g.x >= 0.0:                  # FUN_0037fa20; 6017's class takes every point
			spawn(s2, tk.life, pt, push * s2, tk.colour, int(g.y))
		along += spacing * s2
		if along >= dist:
			break


## FUN_0029f158 and the class constructors (FUN_002a12f8 ..: libc rand's odd bit and the spin's r): a smoke of the surface
## class at p; its init (FUN_002a2b38: the texture, the turn and the mirror) and first update run in the pass that makes it, behind the
## tasks before it (`_init_new`) [C capture].  Returns false when none is made.
func spawn(s: float, life: float, p: Vector3, v: Vector3, colour: Color, surface: int) -> bool:
	var k := surface if surface >= 0 and surface < StageFx.SMOKE_CLASSES else SURF_WOOD
	var texs: Array = textures.get(k, [])
	if smoke.size() >= SMOKE_MAX or texs.is_empty():
		return false
	var wet := stage_id == WET_STAGE and (k == SURF_WOOD or k == SURF_METAL)
	var odd := rng.rand() & 1
	var spin := -float(odd) * (rng.libc_float() * 0.5 + 0.5) * SPIN
	var sm := {p = p, v = v, size = s, base = s, grow = s * GROWTH, life = life * (WET_LIFE if wet else 1.0), life0 = life,
			turn = 0.0, spin = spin, flip = 0, colour = colour, alpha = colour.a, wet = wet, tex = null, texs = texs,
			fresh = true}
	var len_v := v.length()
	var h := Vector3(v.x, 0.0, v.z)
	var k_len := minf(WET_PUSH, len_v * WET_K) if wet else minf(len_v * 0.5, s * 0.5)
	sm.v = h.normalized() * -k_len if h.length() > 0.0 else Vector3.ZERO
	smoke.append(sm)
	return true


## FUN_002a2b38, every smoke made since the last call in its order: a texture of the class (libc rand % count), the turn
## (libc r) and the mirror (libc rand & 3).
func _init_new() -> void:
	for sm: Dictionary in smoke:
		if sm.fresh:
			var texs: Array = sm.texs
			sm.tex = texs[rng.rand() % texs.size()]
			sm.turn = rng.libc_float()
			sm.flip = FLIPS[rng.rand() & 3]
			sm.fresh = false


func _smoke_step(sm: Dictionary, ground: Callable, wind: StageWind) -> void:
	if sm.life <= 0.0:
		smoke.erase(sm)
		return
	sm.life -= TICK
	var f := sin(sm.life / sm.life0 * 0.25 * TAU)
	if sm.wet:
		sm.half = sm.base + sm.grow * (sm.life0 + sm.life * 0.5)
	else:
		sm.size += sm.grow
		sm.half = sm.size
	sm.turn += TURN + sm.spin
	if not sm.wet and wind:
		sm.v += wind.sample(sm.p) * ((1.0 - f) * WIND)
	sm.v.y = maxf(sm.v.y - SINK, SINK_MAX)
	sm.v *= DRAG
	sm.p += sm.v
	var floor_y: float = (ground.call(sm.p.x, sm.p.z) as Vector2).x + sm.size * 0.5
	sm.p.y = maxf(sm.p.y, floor_y)
	sm.alpha = sm.colour.a * f


func _draw() -> void:
	if _host == null or _parent == null:
		return
	var used := {}
	for t in meshes:
		used[t] = 0
	for sm in smoke:
		var t: Texture2D = sm.tex
		if not meshes.has(t):
			meshes[t] = _host.billboards(_parent, t, SMOKE_MAX, true)
			used[t] = 0
		var mm: MultiMesh = (meshes[t] as MultiMeshInstance3D).multimesh
		var i: int = used[t]
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, sm.p))
		mm.set_instance_color(i, Color(sm.colour.r, sm.colour.g, sm.colour.b, clampf(sm.alpha, 0.0, 1.0)))
		mm.set_instance_custom_data(i, Color(sm.half, sm.half, sm.turn, 256 * int(sm.flip)))
		used[t] = i + 1
	for t in meshes:
		var mm: MultiMesh = (meshes[t] as MultiMeshInstance3D).multimesh
		for i in range(used[t], SMOKE_MAX):
			mm.set_instance_color(i, Color(1, 1, 1, 0))
