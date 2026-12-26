#!/usr/bin/env python3
"""mscript_commands.py - semantic table of the engine commands (CMD native 2/3 and SCHEDULE) used by KH11 motion scripts.

The commands are executed by `sc3_cmd_exec` (0x174e18, build A10): args[0] = command id, args[1..] = s16 parameters, `argc` = number of
arguments including the id (the handler switches on argc for optional parameters).  Evidence tags: C confirmed (field writes / call targets
read in the decompilation), L likely (semantics inferred from the callee), H hypothesis.  See docs/formats/motion-commands.md.

Usage (always python3 -I):
    python3 -I tools/mscript_commands.py <usage.csv from kh11_cmds.py> <out.csv>
merges the table below with the usage statistics (uses / packages / example arguments) into docs/data/mscript_commands.csv.
    python3 -I tools/mscript_commands.py --refresh docs/data/mscript_commands.csv docs/data/mscript_queries.csv docs/formats/motion-commands.md
rewrites both tables' text columns and the doc's sections 3 / 4 from CMDS / QUERIES, keeping the tables' usage columns (no game
data needed); edit the text here, never in the doc (tools/test_kh11_cmds.py fails on a drift).

Conventions used in the `args` column: `half` = s16 holding an IEEE half-float (decoded by `sign, 5-bit exponent + 0x70, 10-bit mantissa`),
usually divided by 100; `time` = frame count or time expression (values 0x6000..0x7fff, see doc 07 section 6.2); `deg` = degrees (/360 = turns);
`mm` = value/1000 engine units (metres).
"""
import csv
import re
import sys

# The a3 scripts' count an effect text quotes: "a3: N calls in M scenes" or "N calls in M a3 scenes".
A3_COUNT = re.compile(r'a3: (\d+) calls? in (\d+) scenes?|(\d+) calls? in (\d+) a3 scenes?')

# The actor argument of the event commands (sc3_cmd_exec's side mapping).
SLOT = ('actor `slot` (0 / 1 the human / computer side DAT_00419d16 / DAT_00419d15 outside battle phase 0x17, else the index '
        'itself; below 4)')

# id -> (category, name, args, effect, tag, engine function / field)
CMDS = {
    # ---- fighter motion / physics --------------------------------------------------------------------------------------
    0: ('sound', 'PLAY_SYSTEM_SOUND', 'id (class nibble 0x1000 = positional)', 'play a system sound / jingle (0x27ad18); only seen scheduled with id -3', 'H', '0x27ad18'),
    2: ('anim', 'RAMP_PLAYER_WEIGHT', 'weight(half/100), time, [player mask; 3 with 3 arguments, none with 2]',
        'the running channel\'s clip players in the mask: weight +0x10 ramps to the value over `time` frames (+0x18 frames, +0x1c step); FUN_001decd8 applies a step a frame and the weight profile\'s slot weights [corrected: not a speed]', 'C', 'inline'),
    3: ('misc', 'MARKER', 'any s16 (0xdead, 0x1111, ...)', 'no effect; authoring tag left in the scripts', 'C', 'inline'),
    4: ('physics', 'SET_VELOCITY_POLAR', 'angle(deg), speed(/1000)',
        'script velocity X/Z = speed * (sin, cos)(angle + facing) -> fighter+0x4480/+0x4488 (Y kept)', 'C', '0x1e4720'),
    5: ('physics', 'SET_VELOCITY_Y', 'v(/1000)', 'script velocity Y (fighter+0x4484) = v', 'C', '0x1e4778'),
    6: ('physics', 'ZERO_VELOCITY', '-', 'script velocity (+0x4480/+0x4484/+0x4488) = 0', 'C', '0x1e4030'),
    8: ('physics', 'ZERO_VELOCITY_Y', '-', 'script velocity Y = 0', 'C', '0x1e4058'),
    11: ('facing', 'SET_TRACKING', 'strength(half/100), [time]',
         'homing/tracking strength fighter+0x432c ramps to `strength` (0..1) over `time`; consumed by the turn-to-opponent update 0x1e3b40; mode +0x4338=0', 'L', '0x1e3ab8'),
    60: ('facing', 'SET_TRACKING_MODE1', 'strength(half/100), [time]', 'same as 11 with mode +0x4338 = 1', 'L', '0x1e3ab8'),
    12: ('anim', 'START_SUB_CLIP', 'player (1 / 2), clip, [profile, weight(half/100), speed(half/100), first, last]',
         'put `clip` on clip player 1 / 2 (channel +0x84 + 4 player) of the running channel from time 0 (FUN_001b5908); defaults weight 1, speed 1, window -2..-2', 'C', '0x1b5908'),
    13: ('facing', 'TURN_TO_ANGLE', 'deg or -1 (the clip\'s root yaw)',
         'turn the fighter BY the angle (FUN_001e37a0: facing, yaw word, bearings) or by pose layer 2ch +0x9c (-1: the yaw `a` the layer\'s last evaluation left, `animation.md` 2.3; the facing takes over a throw / reaction clip\'s root yaw when the next motion starts), then the yaw word (0x1e3778) and the layers\' yaw offsets cleared (0x1b6988); skipped while a throw-sync is active (DAT_005239d8)', 'C', '0x1e37a0'),
    14: ('anim', 'POSE_BLEND', 'length(frames)',
         'cross-fade from the previous pose: slot weights +0x2018 = 1 with mask +0x2098 and fade step +0x433c = 1/length (FUN_001e3dc8, faded by FUN_001e3e58); the pose evaluator moves every slot\'s world matrix toward last frame\'s by the weight (FUN_001c73a8); needs a run frame (+0x4384) and the model part +0x3d90 [corrected: not a weapon trail]', 'C', '0x1e3dc8'),
    15: ('camera', 'CAMERA_SHAKE_ACROSS', 'amp(/1000, -1 = the decay alone), [decay(half/100)=0.5]', 'camera shake across the view (`05-rendering-audio-ui.md` 3.2 "The shake"; ported) + pad rumble 0x1e93d8 (empty in B03) [corrected: "type A, -1 = default"]', 'C', '0x227a68'),
    16: ('camera', 'CAMERA_SHAKE_UP', 'amp(/1000, -1 = the decay alone), [decay(half/100)=0.65]', 'as 15, up (world y)', 'C', '0x227ae0'),
    17: ('camera', 'CAMERA_SHAKE_ALONG', 'amp(/1000, -1 = the decay alone), [decay(half/100)=0.5]', 'as 15, level along the view (positive = toward the target)', 'C', '0x227b58'),
    18: ('combat', 'ADD_STUN_TIME', '[frames=1]', 'fighter+0x3a50 (stun elapsed counter) += frames * tick (extends/advances the hit-stun clock)', 'C', 'inline'),
    19: ('anim', 'SET_CHANNEL_OVERRIDE', 'value(half/100), [mask]', 'fighter+0x434c[ch] = value (per-channel animation override scalar)', 'L', '0x1e4c80'),
    20: ('combat', 'SET_ATTACK_CLASS', 'class 0..3', 'fighter+0x3b68 = clamp(class, 0, 3): strength class of the running attack (used by guard/guard-impact rules and AI)', 'C', 'inline'),
    21: ('anim', 'RAMP_PLAYER_SPEED', 'speed(half/100), [time], [player mask=3]', 'the running channel\'s clip players: speed +0x40 ramps to the value over `time` frames (FUN_001b56b8) [corrected: not a weight]', 'C', '0x1b56b8'),
    23: ('physics', 'DAMP_INERTIA', '-', 'inertia X,Z *= 0.7; inertia Y = |Y| * 0.3 (fighter+0x4470/+0x4478/+0x4474)', 'C', 'inline'),
    24: ('anim', 'RAMP_CHANNEL_SPEED', 'speed(half/100), time, [mask]', 'channel+0x30 speed ramps to target over `time` (step +0x38, frames +0x40)', 'C', '0x1b55b8'),
    25: ('anim', 'EASE_CHANNEL_SPEED', 'speed(half/100), factor(half/100), [mask]', 'channel speed target + exponential approach factor per frame (default 0.25)', 'L', '0x1b5650'),
    26: ('combat', 'THROW_HOLD', 'motion, clip',
         'hold a throw while the opponent is caught (+0x5360 = 5): thrower DAT_00419e04, the motion / clip pair DAT_005239d8 / dc / e0, the thrower at the victim\'s point, the victim at its height (an airborne victim lands: flags 0x15 / 0x12 cleared), both facing each other on the first hold (`06-combat-logic.md` 8.0.4)', 'C', '0x1b51c0'),
    27: ('input', 'CONSUME_COMMAND', '[cmd | first, last]',
         '0 args: clear the whole input-history ring (0x1d8490); 1 arg: clear the cached match of command `cmd`; 2 args: clear commands first..last (cache u16[0x299c+2*i])', 'C', '0x1d8490'),
    28: ('facing', 'TURN_TO_TARGET', '[mode=4]', 'yaw += bearing(mode) - facing, mode 0..3 select the reference vector (0x1e8608); mode 4 = no turn; skipped during throw-sync', 'L', '0x1e8608'),
    29: ('anim', 'SET_CLIP_YAW', 'turns/360 or -1, channel mask, [layer mask=3]', 'pose layers 2ch + k of the channels / layers in the masks: yaw offset +0x94 (FUN_001b69c0); -1 = pose layer 2ch +0x9c of the running channel (the sampled root yaw)', 'C', '0x1b69c0'),
    30: ('combat', 'SET_HIT_EFFECT', 'effect type', 'fighter+0x3a54 = type | 0x10 (hit-effect kind shown when this attack hits)', 'C', 'inline'),
    31: ('physics', 'ZERO_INERTIA', '-', 'inertia (+0x4470/+0x4474/+0x4478) = 0', 'C', '0x1e4060'),
    33: ('physics', 'ZERO_INERTIA_Y', '-', 'inertia Y (+0x4474) = 0', 'C', '0x1e4088'),
    34: ('physics', 'SET_INERTIA_Y', 'v(/1000)', 'inertia Y = v', 'C', '0x1e4828'),
    35: ('physics', 'ADD_INERTIA_Y', 'v(/1000)', 'inertia Y += v * tick', 'C', '0x1e4808'),
    36: ('combat', 'APPLY_DAMAGE_SELF', '[percent=100]',
         'release `percent` of the fighter\'s damage pool (+0x3a20..) as life loss: sc3_apply_damage_pool(self, percent, 1) (executor 0x18c914; no argument = 100); used by hit-reaction scripts to spread damage over several frames; ported (`MotionCmd`, `HitReact.damage_pool`, 2026-10-30)', 'C', '0x1e59c8'),
    37: ('combat', 'APPLY_DAMAGE_OPPONENT', '[percent=100]', 'sc3_apply_damage_pool(opponent, percent, 1): scripted damage ticks of throws and multi-hit moves; ported', 'C', '0x1e59c8'),
    38: ('combat', 'HEAL_OR_DRAIN', 'amount (signed)', 'FUN_001e5be0: life += amount x the life scale +0x3a04 (at most 240), a bit of the life display +0x3a1c (6 heal; drain 1 / 2 / 3 by flag 0x1b and +0x3b68) [corrected 2026-10-30: in state 0x13 (+0x2320) only an amount of 0 passes, not just the negative ones are skipped]; a drain also calls FUN_001e93d8 (not ported); ported (`MotionCmd.heal`)', 'C', '0x1e5be0'),
    39: ('combat', 'SET_HITBOX_MASK', '[mask16]', "FUN_001e7c80: for i = 0 .. 15 FUN_001b92f8 sets the **body** shapes (owner list `+0x200`, layers under `+0x208`) of layer i **off** when bit i is set, on when clear [corrected 2026-10-30: a bit disables; the list is the body push's, not the hit set]; no argument = 0 (all on); ported (`MotionVM.body_layer`; WorldStep reads the active body spheres)", 'C', '0x1e7c80'),
    40: ('anim', 'SET_HAND_SHAPE', 'hand (0 left, 1 right), entry (0 / 1), shape (-1 off), [weight(half/100)=1]', 'the hand entry plays clip PTR_DAT_00429be8[resource id][shape x 2 + hand] of the hand pack a5/0002 from 0 (FUN_001e7e78; `animation.md` 2.5, `remake/engine/hand_pose.gd`) [corrected: not a limb hit effect]', 'C', '0x1e7e78'),
    41: ('facing', 'TURN_BY', 'deg, [mode, frames | rate(half/100)], [channel mask]', 'yaw ramp on both clip players of the channels in the mask (+0x92..+0xa8, FUN_001b6a10): mode 0 off, 1 at once, 2 over `frames` (0 = the rest of the motion), 3 approach by `rate`; FUN_001b6b60 puts it into pose layer +0x98 a frame', 'C', '0x1b6a10'),
    42: ('combat', 'SET_REACTION_FRAME', 'frame', 'fighter+0x437c = frame: from this motion frame on the hit pass may convert a hit into type 0xd (ground/wall bounce)', 'L', 'inline'),
    43: ('combat', 'THROW_HIT', 'motion id, [?, ?]',
         'throw connects: count a throw in the stats (0x1a3568) and force the opponent into the scripted reaction motion `id` (fighter+0x494 = id, hit type 0xf)', 'L', '0x1b5498'),
    45: ('combat', 'SET_HIT_MEMORY', 'value', 'fighter+0x3b80 = value (hit-id / combo-link memory)', 'H', 'inline'),
    46: ('combat', 'BEGIN_STUN', '-', 'starts the stun gauge [corrected 2026-10-31: not a "dizzy" state]: the stun level (value 0x13, `+0x259a`, 1..3 from the player setup word at the battle start, FUN_001b1d30) becomes the state 4 / 5 / 6 and the gauge `+0x26cc` = `+0x26c8` = `+0x26bc` starts at 25..119 frames (levels 1 / 2: (frame of the running motion - 25) / 55 x 95 + 25, level 1 at most 1 share; level 3: 24), `+0x3a84` = 1, blend channel 8 = the share; any other level ends the stun (ability reset FUN_001e8ac8, hit level FUN_00210918, `+0x3a84` = 0, gauge -1; the next step of the gauge computes -1 / -1 and leaves `+0x3a84` = 1 [C code, B03 FUN_001e8428]); the gauge runs in FUN_001e8910 (09 3.1); ported (`MotionCmd.begin_stun`)', 'C', '0x1e8760'),
    47: ('camera', 'THROW_CAMERA', '[a], [a, b], [a, b, frames]', "the director's throw camera: `sc3_camera_director(fighter, 5, frames (15 by default, at most 15), flags)` with flags = a (one argument) or `a << 16 | b`; FUN_0021aad8 arms slot 3 (type 12): low half 0x8001 (0x8003: 3 in 4) plays track choice `a` of the fighter's camera sets (KH11 chunk 2), else the orbit with the flag groups (bit 0: a preset 0x4439d0); scripts use (2, -32767), (4, -32767), (97) [corrected: not a HUD popup]; ported (`engine/throw_camera.gd`, `05` 3.2), both paths equal to the game step by step (`SC3_THROW_CAPTURE`)", 'C', '0x220778'),
    48: ('camera', 'SET_TRACK_LIMITS', 'a/1000, [b(half/100)]', 'fighter+0x400c = a/1000 (default 0.3), +0x4010 = b/100 (default 1.0)', 'H', 'inline'),
    49: ('misc', 'BREATH', '[duration(frames)]', 'the fighter exhales vapour on stages with the type-24 Breath effect: 0.4 s in a fighter script, duration x dt in an event script, unless out or in a no-breath state (`stage-geometry.md` 3.3 "Breath")', 'C', '0x15c928'),
    50: ('combat', 'SET_FORCED_REACTION', 'chunk-3 entry index', 'fighter+0x3b74 = index: the opponent gets this entry of the common reaction table (KH11 chunk 3) when hit (-> +0x3b78)', 'C', 'inline'),
    51: ('anim', 'CLEAR_NEXT_MOTION', '[mask]', 'channel+0x52..0x58 = 0xffff: drop the queued next-motion data of the channel(s)', 'C', '0x1b46f8'),
    54: ('physics', 'GROUND_BOUNCE', '-', 'snap to the highest ground contact (0x1c9868), +0x4424 += dist, inertia Y *= -0.3', 'L', 'inline'),
    55: ('physics', 'GROUND_OFFSET', '-', 'position Y -= height of the root bone above the floor (0x1c8718)', 'L', 'inline'),
    56: ('physics', 'ANCHOR_POSE', '-', 'anchors the root: `+0x4420` = the root slot\'s (slot 1) position; the anchor matrix `+0x43e0` = slot 2\'s rotation x slot 0\'s transposed, the axes turned x -> z -> y (FUN_00100fa8 / FUN_00101110; in state 0x11 a copy of `+0x4210`), `+0x20a4` points at it (the pose\'s anchored root), flag 0x15; ported (`MotionCmd.anchor`)', 'C', '0x1e8498'),
    57: ('physics', 'INERTIA_FROM_DISPLACEMENT', '[scale(half/100)]', 'inertia XZ = the last frames\' move over the floor (+0x44a0 / +0x44a8, its length on x and z alone, FUN_001030f8) made 0.02 m * scale a frame; a fall\'s speed over the edge', 'C', 'inline'),
    62: ('sound', 'SHOW_SUBTITLE', 'text id, frames, [y=0x163]', 'calls the empty FUN_00283d78 (subtitle text at x 0x140; nothing in the arcade build) [corrected 2026-10-19]', 'C', '0x283d78'),
    68: ('combat', 'SET_MOVE_MODE', 'mode, [count | x, y, z]', 'status value 8 = mode; with 5 args also +0x44d0..0x44d8 = (x,y,z)/1000 and mode 4; +0x44e0 = count', 'H', '0x1b3cd8'),
    71: ('facing', 'FACE_OPPONENT', '-', 'yaw += relative bearing to the opponent (fighter+0x3b38 + 0x43a0); skipped during throw-sync', 'L', '0x1e37a0'),
    # ---- screen / effect system (1000-1999) ----------------------------------------------------------------------------
    1000: ('vfx', 'WEAPON_TRAIL', 'slot, [time=0x7fff (to the motion end; |0x8000 frozen), points=10 (max 14), mode=1, hue=0xff, scale(half)=1, palette=0x400, alpha entry=0]',
           'weapon trail of slot (fighter +0x3c28 + 12 slot; FUN_00217de0 -> FUN_00218100): a band between the blade tip and base paths recorded every frame (sampler FUN_00218c50, vectors 0x440100 through the weapon matrix), B-spline smoothed, wrapped in the circular sprites 14..24 of the effect set a2/0000 with the fighter\'s palette and hue (HSV); modes 1 / 6 / 7 = kinds 0 / 3 / 2, 2 / 3 a second draw, >= 8 the sprite system (FUN_002139e8: 1020 kind mode - 8 on the trail slot\'s bone set 0x442ed8, time a2 & 0x7fff, colour a5; ported for the default-emitter kinds) [corrected: not an effect-table spawn]', 'C', '0x217de0'),
    1001: ('vfx', 'DRAG_SPARKS', '-', "sparks at the ankles, called by the script 0x3091 alone under event flag 0x24, the hit result 2 that no code of the arcade writes: 16 bursts of the sprite system's class 8 (FUN_0020c140, two particles each) in the shared group, at random points between both ankles of the current matrix array, thrown against the ankles' mean move since the previous one (FUN_00209198 [B03 0x208cb0]) [corrected 2026-12-26: not a camera point]; ported (`HitSparks.script`)", 'C', '0x209198'),
    1003: ('anim', 'SET_EXPRESSION', 'id', 'facial expression (FUN_001d40b8 by command: +0x4654 keeps it, 0 hands back to the state\'s FUN_001e4ca8; ids > 0x30 are eyelid modes id - 0x2f): face layer 0 on selector[DAT_00426ae8[id]] of CHAR chunk 4 (`animation.md` 7, `remake/engine/face_ctl.gd`); ported [corrected 2026-12-26: the port did not run it] [corrected: not a HUD icon]', 'C', '0x1d40b8'),
    1004: ('vfx', 'STOP_TRAIL', '[slot]', 'end the weapon trail of slot (all 27 without it): the slot (fighter +0x3c28) is freed, time 0, fade -1/14; the trail retracts 2 points a frame (FUN_002164f0 / FUN_00216498)', 'C', '0x2164f0'),
    1005: ('vfx', 'SPAWN_RIBBONS', 'bone-set, time(frames, < 0 = to the motion end), mode(0..2), [colour=0xc1]', "FUN_002136e0: a group of the sprite system on the bones of the set (0x5a: on the 1010 point): mode 0 class 0x19 (ribbons, 5 a bone), 1 class 0x18 (quads, 0x18 a bone), 2 class 9 (1018's ribbons, 8 a bone); 0xc1 = the colour 0x7c for the modes 0 and 2, the class's own for 1 [corrected 2026-12-26: a time, not a length]; ported (`FighterFx._ribbon_set`)", 'C', '0x2136e0'),
    1006: ('vfx', 'SPAWN_BODY_SPRITES', 'bone-set, time(frames), style(0..2), [colour=0xc1], [flags], [width scale(half)]',
           'one streak a bone of the set from the sprite system FUN_0020c588 (FUN_00213868): style 0 / 1 / 2 -> class 0x12 / 0x13 / 0x32 (emitter FUN_00207da0: a camera-facing quad over the bone\'s vector pair, half width = the pair\'s w x 0x439720[fighter], ends moved out by 0.4 w; electric arcs of sprite 33 / smoke of 34 / 35, 16 cells in 28 frames, additive), colour alpha x 1 / 0.8 / 1 [corrected: not a size], colour 0x80 / 0x40 / 0xa0 for 0xc1, one bone a frame, each lives `time` frames (styles 0 / 1: alpha 4 -> 0 clamped to 1, style 2: 1 -> 0); a4 = the colour code, a5 = flags of the emitter (bit 0: width x 1.4), a6 = width scale (half; 1 without it); scripts use it in hit reactions (bank 2: (2, 30, 0, 0) on 11.5k calls) and throws, Mitsurugi\'s specials (92, 60, 0, 0xc1) = blue arcs on both forearms; ported (engine/fighter_sprites.gd)', 'C', '0x213868'),
    1007: ('screen', 'FADE_SCREEN_IN', '[time(frames)=12], [level(half)=0.7]', 'dim the side\'s light: ramp of its dimming value to `level` and stay (FUN_00204938 [B03 0x204450]; section 5 "Light dimming") [corrected: not a screen tint]; ported (remake/engine/effect_lights.gd)', 'C', '0x204938'),
    1008: ('screen', 'FADE_SCREEN_OUT', '[time(frames)=100], [level(half)=1.0]', 'restore the light: ramp to `level` (FUN_00204990 [B03 0x2044a8]) [corrected: not a screen tint]; ported (remake/engine/effect_lights.gd)', 'C', '0x204990'),
    1009: ('screen', 'FADE_SCREEN_RGB', '[time=12], [hold=20], [back=100], [low(half)=0.7], [high(half)=1.0]', 'dim flash: down to `low`, held, back to `high` (FUN_002049e8 [B03 0x204500]) [corrected: not an RGB tint]; ported (remake/engine/effect_lights.gd)', 'C', '0x2049e8'),
    1010: ('vfx', 'BONE_TRACKER', 'bone (|0xf000 = point FUN_0020d368), [follow=0]', 'the sprite system\'s follow point DAT_0043f7f4 (FUN_0020fce0: a task, flags 0x380, generic vtable 0x4b1790, under the effect root 0x43f830 +0xc, no drawing [L]): the bone slot\'s origin (FUN_0020d340; |0xf000: M v0 of FUN_0020d368), every frame when a2 != 0 (FUN_0020ff10), else the command frame\'s; set 0x5a of 1018 / FUN_0020c140 makes a particle array follow it (FUN_0020fe70) [corrected: 0x380 are task flags, not a size; its purpose was open]; ported (engine/fighter_sprites.gd)', 'C', '0x20fce0'),
    1011: ('vfx', 'SPAWN_COLOR_FX', 'set, kind, colour, life', 'an effect light at the point of set `set` with kind `kind` (1 = flicker), one a side (FUN_00204be8 [B03 0x204700]; section 5 "Hit effects"); ported (remake/engine/effect_lights.gd)', 'C', '0x204be8'),
    1012: ('vfx', 'SPAWN_COLOR_FX_A', 'colour, life', 'an effect light at set 0x5a (the 1010 point), kind 0 (as 1011); ported', 'C', '0x204be8'),
    1013: ('vfx', 'SPAWN_COLOR_FX_B', 'colour, life', 'as 1012 with kind 1 (flicker); ported', 'C', '0x204be8'),
    1014: ('vfx', 'SPAWN_COLOR_FX_C', 'colour, life', "an effect light at set 0x59 (the midpoint of the bodies), kind 0; colour FUN_00207560(colour), a new one fades the side's old (as 1011) [corrected: not a VU1 object]; ported", 'C', '0x204be8'),
    1015: ('vfx', 'SPAWN_COLOR_FX_D', 'colour, life', 'as 1014 with kind 1 (flicker); ported', 'C', '0x204be8'),
    1016: ('vfx', 'SPAWN_FLASH', 'kind(0, 1), bone-set', "one mirrored flash of class 0x43f870[kind] (23 as 1018's, 0x33 = sprite 11) at the point of the set (FUN_00212088 [B03 0x211ba0]); ported (`FighterSprites.start_flash`)", 'C', '0x212088'),
    1017: ('vfx', 'SPAWN_IMPACT_FX', 'a, b', 'the weak (opponent\'s hit class +0x3a68 < 2) or strong hit effects: sparks, light, the shock wave and a class-0xd burst (FUN_00212560 [B03 0x212078]; section 5 "Hit effects"); run on the script\'s own frame: the point is the mean of the thrown fighter\'s shapes of layer b, the direction the move of the opponent\'s shapes of layer a, whose trail stops (FUN_00212438); ported (`HitSparks.script`); under battle rule 72 (the console modes\' coin mission, never on in the arcade) also the opponent\'s coins (FUN_002a3ee8, `stage-geometry.md` 6 "Battle-rule pickups")', 'C', '0x212560'),
    1018: ('vfx', 'SPAWN_FX_PAIR', '[bone-set=0x5a]', 'FUN_00212088 (a sprite-system flash FUN_0020c140 of class 0x43f870[0] = 23 at the 1010 point: one default-emitter particle of sprite 31, the fixed white, half size 2.56 + 0.32 r growing from 0, alpha 1 -> 0.3 over 8 .. 10 frames, drawn by draw type 22 (descriptor flags 0x4000: the quarter-sheet lens flare mirrored into 4 quadrants)) plus 8 frames of class-9 ribbons of the sprite system FUN_0020c588 (8 a bone, colour 0x80 blue, emitter FUN_00208c50: B-spline strips of sprite 30 through each particle\'s last 16 positions; set 0x5a = one empty bone whose array follows the 1010 point FUN_0020fe70: bolts that start 2.56 .. 5.12 m above it and close in by channel 2, jittered 0.16 m a frame); all 1792 calls have no argument [corrected: not a screen flash]; ported (engine/fighter_sprites.gd)', 'C', '0x212088'),
    1019: ('screen', 'SCREEN_FLASH', '-', "kill the side's effect group 2 side + 4 (its sprite groups without flags 0x100000 and its effect lights) and restore its light dimming over 100 frames (FUN_00211ff0 [B03 0x211b08]) [corrected: not a screen flash]; ported (remake/engine/effect_lights.gd, FighterFx)", 'C', '0x211ff0'),
    1020: ('vfx', 'SPAWN_BONE_SPRITES', 'kind(0..18), count scale(half), time(frames, < 0 = to the motion end), -, bone-set, [colour=0xc1]',
           'sprite-system particles (FUN_002139e8 -> FUN_0020c588) on a bone set: class 0x43f930[kind], max(4, (int) (0x43f980[kind] x scale)) particles a bone, colour 0x43f9d0[kind] for 0xc1 with its alpha x 0x43fa20[kind] [corrected: not a size]; spawned along the bones\' movement, rising (motion-commands.md 5); Mitsurugi\'s bank-0 specials with value 19 = 4 / 5: kind 0 on the weapon slot 23 = 48 flames of class 39 (sprite 26, 8 x 8 cells) until the motion\'s end; kinds 14..16 are the ribbons of classes 0x1b / 0x1c / 0x3b (emitter FUN_00208c50: arcs that follow the bone, falling sparks); kinds 0..17 ported (engine/fighter_sprites.gd)', 'C', '0x2139e8'),
    1021: ('screen', 'SCREEN_PARAM_RAMP', '[time=12], [level(half)=0.98], [c]', "ramp of the side's second value (table 0x437fd0 [B03 0x4379d0]) to `level`; the largest of the five goes to DAT_003941b0 + 0x114 each frame: the picture output's motion blur (section 5 \"The motion blur\"); no bout of the arcade reaches it (FUN_00204580 [B03 0x204098])", 'C', '0x204580'),
    1022: ('screen', 'SCREEN_PARAM_RAMP2', '[time=12]', 'ramp that value back to 0 (FUN_002045c0 [B03 0x2040d8])', 'C', '0x2045c0'),
    1024: ('vfx', 'WEAPON_TRAIL_NATURAL', 'same as 1000', '1000 with flags bit 0: natural cubic splines through the recorded points (FUN_00215e68 / FUN_002160f0, 6 points between) instead of the B-spline', 'C', '0x217de0'),
    1025: ('vfx', 'SPAWN_BONE_SPRITES_B', 'kind, count scale(half), -, bone-set, time, [colour=0xc1]', 'as 1020 with the argument order of the bone set and time swapped and flags 0x40000 = spawned no higher than the floor (kinds 8 / 9: 0x4040000, also the floor polygon\'s colour, not ported)', 'C', '0x2139e8'),
    1026: ('anim', 'OVERLAY_EXPRESSION', 'id, weight(half)', 'face layer 4 (brows and mouth) on selector[DAT_00426ae8[id]] by the weight, `+0x4660` / `+0x4664`, until the next expression (FUN_001d4148 [B03 0x1d4120]) [corrected 2026-12-26: not a HUD icon]; ported (`FaceCtl.overlay`)', 'C', '0x1d4148'),
    1029: ('vfx', 'KO_BURSTS', '[a]', 'FUN_00213c80: 64 frames of sprite-system bursts at the slot origins of the command\'s frame, colour 8: class 0x37 (emitter FUN_00208650: 8 particles at slot 2, each 16 spikes of sprite 7 up to 0.64 .. 5.44 m long growing with channel 2) and class 0x38 (default emitter: 64 sparkles of sprite 27 at slot 14, rising 0.015 a frame); also FUN_00213b90 (the brightness word +0x410 of the render context eased to 0.2 over 60 frames after 160: the effects drawn after it darken) and DAT_0043f7e4 = 1 (FUN_0020ffc0); Mitsurugi\'s 0x102a issues it once with a = 64 [corrected: not "set life to 0 with fade"]; the bursts (engine/fighter_sprites.gd) and the ramp (FighterFx.brightness) ported', 'C', '0x213c80'),
    1030: ('screen', 'SET_SCENE_TASK_WORD', 'a, b, c', "writes `c << 16 | b` into word +0x28 of the task of kind 15 in the side's group, which only command 5002 makes; no pack calls 5002, so it does nothing in the arcade [corrected 2026-12-26: no overlay]", 'C', '0x129718'),
    1031: ('vfx', 'CLEAR_SIDE_FX', '-', 'FUN_00210690 [B03 FUN_002101a8] on the fighter: the 1010 point cleared (FUN_0020fcd0), the effect tasks of the side\'s groups 2 side + 4 / + 5 of the effect root 0x43f830 killed (the sprite system\'s groups, the inhale\'s master) and the stun aura\'s words 0x528b00 + 0x18 side (FUN_002109e0); also run by the round flow\'s clears (with side -1: the shared groups 2 / 3), the groups\' effect lights included [corrected: not an overlay control]; ported (engine/fighter_fx.gd `clear_side`, engine/effect_lights.gd `kill_side`)', 'C', '0x210690'),
    1032: ('vfx', 'RESTART_STANDING_FX', '-', 'FUN_00211a70 [B03 FUN_00211588]: the standing effects\' restart (the clears of 1031\'s 1010 point, 1014\'s effect light and the stun aura, then: the computer\'s Legend aura, class 0x32 streaks on set 0x67 held for good; the eyes\' mode-3 ribbons of Yoshimitsu / Night Terror / Abyss; Abyss\'s inhale FUN_002e6d50); also run by every fighter reset FUN_001e3d88 and the round flow (motion-commands.md 5) [corrected: not an overlay control]; ported (engine/fighter_fx.gd `standing`, engine/inhale_fx.gd) but fighter 0x18', 'C', '0x211a70'),
    # ---- sound (2000-2999) ------------------------------------------------------------------------------------------------
    2000: ('sound', 'PLAY_SE', 'se id', "FUN_0027b4b0: the SE table a2/0005 chunk 14 (bank 0 global, 1 the side's weapon bank, 3 the stage bank by surface) or a remapped id (`05-rendering-audio-ui.md` 5.3; ported: `SoundSE`)", 'C', '0x27b4b0'),
    2001: ('sound', 'PLAY_VOICE_LINE', 'voice id, [variant=0]', "FUN_0027bc90: a voice line of the side (CHAR chunk 8's voice table -> voice bank entry + variant; ids & 0x4000 the face expression; 5.4; ported)", 'C', '0x27bc90'),
    2007: ('vfx', 'BODY_DUST', '-', "FUN_00280d08 [B03 0x280750]: floor dust at the slots 1, 5, 9, 13, 16, 17, 20, 21 on the surface under the root, as a sliding foot's (`06-combat-logic.md` 8.0.10); one pack, a5/0633 [corrected 2026-12-24: not a sound]; ported (engine/foot_steps.gd `script_dust`)", 'C', '0x280d08'),
    2013: ('sound', 'PLAY_SCABBARD', '-', "SE 0x9c (the scabbard) at volume 1.5 [corrected 2026-12-24: not a stop]; ported (engine/sound_se.gd)", 'C', '0x281b58'),
    2015: ('sound', 'PLAY_VOICE_SEQUENCE', 'group, [variant + 1]', "FUN_00278588: a vtb voice sequence of the group (no variant: the group's cursor, then + 1), its steps play voice lines after their delays (`05-rendering-audio-ui.md` 5.4; ported: `VoiceSeq`) [corrected 2026-10-19: not a sound at a bone]", 'C', '0x278588'),
    2018: ('vfx', 'BODY_IMPACT', 'bone-set, size/100, strength/100, [se id], [shake/1000]', "FUN_002806c0 [B03 0x280108] with kind 1: a body's fall, slam or throw: dust bursts at the root, grass blades, a wind blast, the SE (0x62 also hits the breakable pieces), the shake (`06-combat-logic.md` 8.0.2 \"The body's impact\") [corrected 2026-12-24: not a sound with parameters]; ported (engine/body_impact.gd)", 'C', '0x2806c0'),
    2019: ('vfx', 'BODY_IMPACT_FLASH', 'bone-set, size/100, strength/100, [se id], [shake/1000]', "as 2018 with kind 8: added flashes and larger smoke [corrected 2026-12-24]; ported (engine/body_impact.gd)", 'C', '0x2806c0'),
    2022: ('sound', 'PLAY_SE_LOOP', 'se id', "FUN_0027b4b0 with the side's handle 0x53c648 + 0x24 side (2023 stops it; ported)", 'C', '0x27b4b0'),
    2023: ('sound', 'STOP_SE_LOOP', '-', "stops the voice of the side's handle (2022's); ported", 'C', '0x27bbe8'),
    2025: ('sound', 'SHOW_SUBTITLE_MS', 'text id, ms, [y]', 'FUN_00283d80: the text, then the empty FUN_00283d78 for ms / 1000 / dt frames (nothing in the arcade build) [corrected 2026-10-19]', 'C', '0x283d80'),
    # ---- motion-channel / status ------------------------------------------------------------------------------------------
    3000: ('anim', 'SET_MOTION_LENGTH', 'channel(1|2), frames | -1 (player 0) | -2 (player 1) | -3 (min of both)', 'channel+0x18 = length; -1/-2/-3 take it from the clip players\' remaining length', 'C', 'inline'),
    3001: ('misc', 'SET_WEAPON_DRAWN', 'flag', "fighter+0x2338 = (flag != 0): the weapon drawn (FUN_001e1c20's weapon word; the weapon's model task WPNMDL FUN_001e1878 draws it while set); called by bands of bank-1 motions, each pack its own (0x1002 .. 0x1045, 0x1138 .. 0x1150), which no captured bout reaches (in 293,920 fighter-frames of 31 captures the weapon word is 0 under a drawn body only for Olcadan, FUN_001e1c20's rule) [corrected: not a control lock, docs/README.md register 2026-12-08]; ported (the viewer draws the weapon's meshes by it, `FighterRig.show_drawn`)", 'C', 'inline'),
    3002: ('anim', 'RAMP_WEAPON_SCALE', 'slot(1 buki_1 / 2 buki_2), axis(1 y, 2 z, else x), target(half float), frames', "the weapon slot's scale vector (+0x52f0 + 0x10 (slot - 1)): target +0x40, step +0x20 = (target - value) / frames (at once when frames < 1); FUN_001e9258 eases it into the weapon slot's axes", 'C', 'inline'),
    4004: ('scene', 'SET_STAGE', 'code (stage OR layout << 8)', 'FUN_001e9738: the stage DAT_00419c8c = code & 0xff, its layout (code >> 8) & 0xf, both in DAT_00419c88 (the encoding of the random stage table); event scripts only: 31 calls in 21 a3 scenes (the endings and the last-boss entrances: stages 3, 18, 25 .. 31, 33, 34, 36 .. 38, 40, 41), none in the KH11 packs, and no a3 scene runs in the arcade (`a3-scene-package.md` 3.3)', 'C', '0x1e9738'),
    4010: ('scene', 'SET_ACTOR', 'slot, id, [k=-1], [w=-1]', 'FUN_001d6720 loads fighter `id` into an actor (slot 0 the human side DAT_00419d16, 1 the computer side DAT_00419d15, 2 / 3 the extra actors; the slot as given in battle phase 0x17) with variant k (-1: the stored DAT_0041a7e8) and weapon w (-1: sc3_player_set_fighter\'s default), and marks the actor in the event block (+0x20 + 2 slot: bit 0 off, bit 1 on; bit `slot` of +0x30 on); event scripts only: 31 calls in 14 a3 scenes (Abyss 38 / Night Terror 39 in the last-boss entrances), none in the KH11 packs', 'C', '0x1d6720'),
    # ---- event-scene commands (the a3 scripts; counts from tools/kh11_cmds.py --a3; the event block is FUN_00290660's) --------
    4006: ('scene', 'FADE_OUT', 'frames, [colour 0 black / 1 white], [flag]', 'FUN_001a5cf8(c, c, c, 1, frames / dt): the screen fade level runs 0 -> 1 to black (0) or white (1); another colour value starts nothing; flag != 0 also stores -1 in DAT_0041ad74 (FUN_001a6820); a3: 114 calls in 38 scenes', 'C', '0x1a5cf8'),
    4007: ('scene', 'FADE_IN', 'frames, [colour 0 black / 1 white]', 'FUN_001a5cf8(c, c, c, 2, frames / dt): the fade level runs 1 -> 0 from black / white; another colour value does nothing; a3: 102 calls in 30 scenes', 'C', '0x1a5cf8'),
    4008: ('scene', 'ACTOR_DRAW', 'slot, on, [b=-1]', SLOT + ': FUN_001e1c28 [B03 FUN_001e1c20] starts no motion, it stores the actor\'s three draw flags +0x2334 = on (the body), +0x2338 = b (the weapon, -1: on), +0x233c = the select scene\'s third (-1: on; 0 when FUN_001e6c10 holds, which also zeroes b when FUN_001e7808 accepts the fighter id +0x2320) and, with a model loaded (+0x3d68), shows or hides it (FUN_00295a78 when b != 0 while DAT_00419d02 is not 2 or 3, else FUN_00295ae0); in a battle scene the fighter\'s model task FUN_001e1878 rewrites +0x233c = 1 each frame (modes 0, 1, 5 on); the select\'s previews use it too [corrected: not a motion, docs/README.md register 2026-11-24]; a3: 462 calls in 90 scenes', 'C', '0x1e1c28'),
    4011: ('scene', 'ACTOR_PLACE', 'slot, x, y, z', SLOT + ': FUN_001e3670 puts the actor at (x, y, z) (+0x4420 / +0x4450, +0x3d70 with y + 1.2), clears its velocity words and its five motion channels\' offsets; a3: 13 calls in 7 scenes', 'C', '0x1e3670'),
    4012: ('scene', 'ACTOR_YAW', 'slot, deg', SLOT + ': FUN_001e3738(deg / 360, actor): the facing +0x43d4 in turns, +0x43d0 / +0x43d8 cleared; a3: 6 calls in 5 scenes', 'C', '0x1e3738'),
    4013: ('scene', 'SET_EVENT_BYTE_0C', 'v', 'the event block\'s byte +0xc = v (query 4002 compares it); a3: 337 calls in 85 scenes', 'C', 'inline'),
    4014: ('scene', 'EVENT_CAMERA', 'track (below 16)', 'FUN_00224a48 hands the camera director\'s event slot the track at the event block\'s list +0x34 [track], FUN_00224ad8 resets the camera; the event block\'s +0x14 = 1 and +8 = 0; ported (`remake/engine/throw_camera.gd`, the a3 camera chunk); a3: 358 calls in 90 scenes', 'C', '0x224a48'),
    4015: ('scene', 'STAGE_TIME_SCALE', 'percent', 'the stage task DAT_00419cb4: +0x58 = percent / 100 and flag 0x20 in +0x6a [L: the stage animation\'s time scale]; a3: 17 calls in 10 scenes', 'C', 'inline'),
    4016: ('scene', 'NOP_4016', 'a, b', 'sc3_cmd_exec has no case for it (no effect in this build); a3: 7 calls in 1 scene', 'C', '-'),
    4017: ('scene', 'EVENT_END', '-', 'the event block\'s byte +0xf = 1, the scene\'s end: the event controllers (A10 sc3_eventctrl_task_update 0x28e0f0, the scenes '
           'of a bout and of mode 1; FUN_0028e530, those of the modes 0xf / 0x12 / 0x13) end the scene when it is set or the human side '
           'presses START (bit 0x8000; FUN_0028e530 only in mode 0x13): the two scene tasks (block +0xd4 / +0xd8) end, '
           'FUN_0027d5e8(-1, 0, 2, 1) [L: the BGM fades] and the flow goes on (a bout\'s phase 0x16 to phase 1, the fight, or 0x1a after '
           'the scenes 0x49 / 0x66; mode 0x13 to scene 0xd / 0xb, mode 1 to scene 0x2f) [corrected 2026-11-21: its reader]; every '
           'scene calls it; a3: 318 calls in 90 scenes', 'C', 'inline'),
    4018: ('scene', 'SET_FLAG_2B_ALL', '-', 'sc3_set_flag(channel, 0x2b, 1, mode 0xf); no script uses it', 'C', 'inline'),
    4019: ('scene', 'EVENT_ACTOR', 'slot', 'the event block\'s +0x1c = actor[slot] (the index itself; below 0: DAT_00419dd0, the human player\'s fighter): the fighter the scene script\'s commands and queries act on (sc3_cmd_exec and sc3_mscript_query take +0x1c for fighter 0); a3: 90 calls in 28 scenes', 'C', 'inline'),
    4020: ('scene', 'ACTOR_EVENT_MOTION', 'n, [w]', 'on the running fighter: FUN_001b5908 starts motion n OR 0x3000 on its first channel (+0x820; flag 0x80 when w & 0x100), clears +0x840 / +0x85c / +0x4388 and resets +0x4630; the event block\'s word +0x20 + 2 side gets bit 0 and the word +0x28 + 2 side = w (2 without it); a3: 411 calls in 28 scenes', 'C', '0x1b5908'),
    4021: ('scene', 'SET_EVENT_BYTE_0E', '-', 'the event block\'s byte +0xe = 1: the scene task (A10 FUN_0028f570) clears it before each run of the script and keeps it in its '
           '+0x80, which the next frame\'s readiness check (FUN_0028fb48) reads: set, the scene waits (its script does not run) while an '
           'actor of the setup (event word +0x20 + 2i bit 1) is not ready, where it otherwise runs on without it, and once the loads '
           'are done the stage task DAT_00419cb4\'s time scale (4015) goes back to 1 (+0x58 = 1.0, flags 0x28 in +0x6a, 0x20 alone '
           'for stage codes >= 0x1a) [corrected 2026-11-21: its reader]; a3: 38 calls in 25 scenes', 'C', 'inline'),
    4022: ('combat', 'SET_VALUE_ALL', 'index, value', 'status value[index] = value for all channels (mode 0xf); a3: 126 calls in 37 scenes', 'C', '0x1b3cd8'),
    4023: ('scene', 'SET_EVENT_WORD', 'v', 'two arguments only: the event block\'s word +0x28 + 2 x the running fighter\'s side (+0x22c0) = v (4020 and 4033 write it too) [corrected 2026-11-21: not a per-player table]; its reader, the pose step (A10 FUN_001df448), takes it only in the battle phases 0x16 / 0x17 (an a3 scene before the fight, the demo) and then evaluates the pose (FUN_001c5f00) with flag 0x20 for word & 0xf = 1 (of the root slot only the float +0xbe4 takes the size factor +0x3c4), 0x10 for 2 (the root slot not scaled), 0 for 0 (the whole root slot scaled, the flag of the other phases), and not at all for 3 .. 15 (a fighter whose +0x2378 is 0 takes flag 1 in any phase) [C code, 2026-11-22]; the 27 KH11 packs call it too, so it runs in arcade bouts, where no one reads the word; a3: 9 calls in 5 scenes; ported (`MotionCmd.event_word`), its reader too (`FighterMotion.eval_flags`, for the console\'s scenes 0xa0 / 0xa1: the word is 1 there [C capture, 2026-12-25])', 'C', 'inline'),
    4024: ('scene', 'SET_EVENT_COUNTER', 'v', 'DAT_0041a6a2 = v, the word query 4005 returns; a3: 75 calls in 45 scenes', 'C', 'inline'),
    4025: ('scene', 'RESTART_MOVER', 'v', 'FUN_00162598(0, v): restarts kind-3 mover 0 on the path whose byte +9 is v (stage-geometry.md 3.1); a3: 4 calls in 2 scenes', 'C', '0x162598'),
    4026: ('scene', 'MOVER_SPEED', 'percent', 'DAT_003dcfb0 = percent / 100, the kind-3 movers\' speed factor (stage-geometry.md 3.1); a3: 2 calls in 2 scenes (65)', 'C', 'inline'),
    4027: ('scene', 'SET_OPPONENT', 'slot (below 4)', 'the running fighter\'s opponent pointer +0x22cc = actor[slot] (the index itself, no side mapping); a3: 53 calls in 15 scenes', 'C', 'inline'),
    4028: ('scene', 'EVENT_OBJ_CREATE', 'object (below 8), model (below 8)', 'the event objects (manager at the event block\'s +0xdc): FUN_00290b58 ends the object slot\'s old task and creates an `EventObject` task of the model +0x50 [model] with its motion +0x70 [model]; a3: 62 calls in 32 scenes', 'C', '0x290b58'),
    4029: ('scene', 'EVENT_OBJ_FLAG', 'object, v', 'FUN_00290fd0: the object task\'s byte +0x69 = v [L: shown]; a3: 151 calls in 32 scenes', 'C', '0x290fd0'),
    4030: ('scene', 'EVENT_OBJ_ATTACH', 'object, slot, bone', 'FUN_00290f28: the object follows bone `bone` of the side-mapped actor `slot`: +0xb0 [object] = (slot << 8) OR bone, -1 for a slot below 0; a3: 93 calls in 32 scenes', 'C', '0x290f28'),
    4031: ('scene', 'RESTORE_ACTOR', '-', 'outside battle phase 0x17: FUN_001d6720 reloads the human side\'s actor with the stored id / k / w (DAT_0041a7e6 / e8 / ea) and sets its +0x20 bits as 4010 does (not 4010\'s +0x30 bit); a3: 2 calls in 2 scenes', 'C', '0x1d6720'),
    4032: ('scene', 'SET_EVENT_BYTE_12', '-', 'the event block\'s byte +0x12 = 1 (query 4008 reads it); no script uses it', 'C', 'inline'),
    4033: ('scene', 'CLEAR_EVENT_WORDS', '-', 'DAT_0041a6a4 = 1; for both sides the event word +0x28 + 2 side = 0 and sc3_set_flag(actor, 8, 0, 3); no script uses it', 'C', 'inline'),
    4034: ('scene', 'CRACK_WALLS', 'v', 'FUN_0016f3f0(1.0, v) posts the stage-event queue\'s kind 1, **crack** {group v, power 1.0} (FUN_0016c060): the breakable walls of group v crack as under a wall hit (stage-geometry.md 3.1); a3: 12 calls in 10 scenes', 'C', '0x16f3f0'),
    4035: ('scene', 'EVENT_OBJ_PLACE', 'object, x, y, z', 'FUN_00290cf0: the object\'s position +0x130 = (x, y, z) (the s16 values as floats), matrix rebuilt, detached (+0xb0 = -1); a3: 8 calls in 8 scenes', 'C', '0x290cf0'),
    4036: ('scene', 'EVENT_OBJ_ROT_0', 'object, deg', 'FUN_00290d60: the object\'s rotation component +0x140 = deg / 360 (turns), matrix rebuilt, detached; no script uses it', 'C', '0x290d60'),
    4037: ('scene', 'EVENT_OBJ_ROT_1', 'object, deg', 'FUN_00290df8: the same for +0x144; no script uses it', 'C', '0x290df8'),
    4038: ('scene', 'EVENT_OBJ_ROT_2', 'object, deg', 'FUN_00290e90: the same for +0x148; no script uses it', 'C', '0x290e90'),
    4039: ('scene', 'CROSSFADE', 'frames', 'FUN_0014e368: an `X-Fade` task over frames / dt from the frame copy at DAT_0041b254; a3: 10 calls in 6 scenes', 'C', '0x14e368'),
    4040: ('scene', 'SET_STAGE_WEIGHT', 'index, value(half)', 'in the stage file DAT_00419cb8 with a version word (byte 0 x 1000 + byte 1) above 9004: the float that entry `index` of the list at +0x44 points at = value (0x3c00 = 1.0) (the model table +0x44: weight words, operands of the stage\'s node programs, the list the lightning writes too, stage-geometry.md 3.3); a3: 82 calls in 27 scenes', 'C', 'inline'),
    4041: ('scene', 'EVENT_OBJ_PLAY', 'object, clip, loop', 'FUN_00290f88: when the model slot has a motion (+0x70 [object]) the object plays `clip` (+0x160, state +0x164 = 2, time +0x15c = 0, +0x168 = loop != 0); no script uses it', 'C', '0x290f88'),
    4042: ('scene', 'BGM_PLAY', 'id', 'at argc 2 only (the id included): FUN_0027d0f0(id) [B03 0x27cb38]: the gate, the stream started on track `id` by its second path (FUN_00276b40(id, 1) [B03 0x276588]: the file entered in CRI ADXT\'s list and the list started, the seamless play [L]), the level 1.0 and the current id DAT_00464e58 = id, as `play` without the CHALLENGER line; then FUN_0027daa8(0.7) [B03 0x27d4f0]: the level 0.7 without a fade [C code, 2026-12-08]; a3: 75 calls in 48 scenes; ported for the martial-arts demos (`Bgm.play_event`, `EndingScene`)', 'C', '0x27d0f0'),
    4043: ('scene', 'TINT_MODELS', 'a, b, c, [d=0.5], [e=1.0] (halves)', 'FUN_002f8db0 on the running fighter\'s model objects +0x22d0 and +0x22d4 (body, weapon): two passes over every model part\'s texture palettes with the five values [L: a colour treatment]; a3: 9 calls in 4 scenes', 'L', '0x2f8db0'),
    4044: ('scene', 'PICTURE_FADE_IN', 'frames', 'FUN_0014ea18: the overlay task (one at a time) draws the event block\'s picture +0xe0 with its alpha rising by 1 / (frames / dt) a frame; a3: 3 calls in 3 scenes', 'C', '0x14ea18'),
    4045: ('scene', 'PICTURE_FADE_OUT', 'frames', 'FUN_0014ea40: the same with the alpha falling to 0; no script uses it', 'C', '0x14ea40'),
    4046: ('scene', 'PICTURE_ALPHA', 'value(half)', 'FUN_0014ea68: the overlay\'s alpha = value, no ramp; no script uses it', 'C', '0x14ea68'),
    4047: ('scene', 'PICTURE_END', '-', 'FUN_0014ea90: ends the overlay task; no script uses it', 'C', '0x14ea90'),
    4048: ('scene', 'PICTURE_COLOUR', 'r, g, b (halves)', 'FUN_0014eaa8: the overlay\'s colour (DAT_0039bed8 ..), redrawn when it changes; no script uses it', 'C', '0x14eaa8'),
    4049: ('scene', 'SET_ACTOR_MOTION_WORD', 'slot, v', SLOT + ': the actor\'s +0x233c = v (the third draw flag of 4008); no script uses it', 'C', 'inline'),
    4050: ('scene', 'SET_WEAPON_WEIGHT', 'index, flag', 'the list of 4040 in the running fighter\'s weapon object (+0x22d4, its file at +0x50, version above 9004): the entry\'s float = 1.0 for flag 1, else 0 (the bound check lets index equal the count, one past the list) [corrected 2026-11-21: not a scene object list]; no a3 scene uses it: 8 calls in script 0 of Lizardman\'s small pack 0632 (indices 1 .. 4, flags 0 / 1), his demonstration of game mode 10, which the arcade never starts [corrected 2026-12-25: "run in his arcade bouts"], and there they write nothing: his arcade WEAP files 464 .. 471 (version 9014) have empty tables (count 0; of the WEAP groups only Night Terror\'s 592 .. 597 hold one word, entry 1 = 1.0 at file +0x100, the weight of his wings\' draw nodes, `model.md` 3.2 "Modifier programs" [corrected 2026-12-22: "not a draw node\'s weight word"]) [corrected 2026-11-21: no weight word switches]; the console\'s weapons 1267 .. 1274 have the table they are for, five words: script 0 clears 1 .. 4 and sets the one of his costume and colour k = 0 / 1 / 8 / 9 (query 142), one severed tail per colour (`a3-scene-package.md` 3.3 "The tail comes off") [C data + C capture of k 0 and 1, 2026-12-25]; the other code that touches a model\'s +0x44 table works on the stage model (the lightning\'s LgtCtrl FUN_00158328, the type-9 rings) or relocates it at load (FUN_00149650 / FUN_001496c8), so Night Terror\'s word keeps its file value in every bout [C code, 2026-11-22]; ported (MotionCmd.weapon_weight)', 'C', 'inline'),
    4051: ('scene', 'BGM_SWITCH', 'id', 'FUN_0027d150(id): FUN_00276680(id) and the current id DAT_00464e58 = id [L: a BGM change without 4042\'s restart and volume]; a3: 44 calls in 23 scenes', 'L', '0x27d150'),
    4052: ('scene', 'BGM_VOLUME_ZERO', 'frames', 'FUN_0027dba0(0, -1, frames / dt): the BGM volume word set to 0 with the target kept at it, so it is silent at once [L: the volume words]; no script uses it', 'C', '0x27dba0'),
    4053: ('scene', 'BGM_FADE_OUT', 'frames', 'FUN_0027dba0(-1, 0, frames / dt): the BGM volume ramps from its current value to 0 [L]; a3: 4 calls in 3 scenes', 'C', '0x27dba0'),
    4054: ('scene', 'EVENT_LIGHTS', 'index (below 24)', 'FUN_0022b770, the STAGE LIGHT loader (root-a4.md), on the light table of the event block\'s list +0x74 [index] when it is set: the scene\'s lights and fog parameters; a3: 172 calls in 25 scenes', 'C', '0x22b770'),
    4055: ('scene', 'WIND_SCALE', 'value(half)', 'WindRoot (0x42a7f0) +0x54 = clamp(value, 0, 128), the wind scale (model.md 5.6: 0.2 in the stage intro, 1 in the bout); a3: 2 calls in 2 scenes (0)', 'C', 'inline'),
    4056: ('scene', 'CAPTION', 'entry, frames, [y=355]', 'FUN_002907c8(entry, frames, 320, y): a text task (FUN_00290150) at (320, y) for `frames` with the text id of entry `entry` '
           'of a local list of 7 words that the function zeroes (memset) and never fills, in A10 as in B03: every entry asks text id 0 '
           '(bank 0 index 0, the first string of the language file\'s table 0: a button-assignment prompt in a2/0009) in the text '
           'language DAT_00419e3c [corrected 2026-11-21: the list is empty]; a3: 7 calls in 1 scene (0048, entries 0 .. 6)', 'C', '0x2907c8'),
    # ---- particle / bone-attached emitters (5000, 6000 series) ---------------------------------------------------------------
    5000: ('vfx', 'GLITTER', 'bone-set, [frames=1, half size(half)=0.3, colour]',
        'glitter from the set\'s first bone: a spark every 3rd frame, white and coloured, sized and turned anew each frame (B03 FUN_002dfdb0; section 5 "The effect commands 5000 .. 6015"; ported)', 'C', '0x2e0368'),
    5001: ('vfx', 'LIGHT_DOME', 'bone-set, life(half), size(half), [ring height(half)=1, colour, ALPHA index]',
        'a dome of light on the floor under each bone, white-hot to blue, with a dark disc and eleven rings (B03 FUN_002e5d28; section 5 "The effect commands 5000 .. 6015"; ported)', 'C', '0x2e62e0'),
    5005: ('scene', 'EVENT_SHADOW_TASK', 'x0, y0, z0, x1, y1, z1 (halves)', 'six arguments (case 0x138d): A10 FUN_002e6870 [B03 FUN_002e62b8] '
           'creates a task under the event objects\' manager (the event block\'s +0xdc) with the manager\'s model slot +0x50, the start point '
           '(x0, y0, z0) and the heading atan2(x1 - x0, z1 - z0) (A10 FUN_002eb390); its init (A10 FUN_002eb3f0 [B03 FUN_002eae38], vtable 0x4bbc98) '
           'loads the model and gives it one shadow volume (FUN_001fc9e8 with the size (0.3, 2.6, 2.6, 3.0), `05-rendering-audio-ui.md` 3 "Shadows") '
           '[L: a moving scene object]; a3: 2 calls in 1 scene (0049: (0, 5, 0) to (0, 0, 0)), so never in the arcade [C code, 2026-11-27]', 'C', '0x2e6870'),
    5016: ('scene', 'EVENT_OBJ_SHADOW', 'object (below 8), x, y, z, ..., w (halves)', 'eight arguments (case 0x1398): A10 FUN_002ec410 [B03 FUN_002ebe58] '
           'adds one shadow volume (FUN_001fc9e8, flag 1) of the size (x, y, z, w) to event object `object` (the manager\'s +0x90 [object]); '
           'no script uses it [C code, 2026-11-27]', 'C', '0x2ec410'),
    5007: ('vfx', 'TWISTER', 'x, y, z (half)', 'the Twister (DAT_00540f70) at the point (FUN_002f1db0) and a whirl of arcs over it (`motion-commands.md` 5); it pulls the grass blades of effect type 65 (`stage-geometry.md` 3.3); event scripts only', 'C', '0x2f1db0'),
    5009: ('vfx', 'TWISTER_SET', '0, active | 1, radius factor(half)', 'the Twister\'s active byte or radius factor, every whirl\'s too (case 0x1391, FUN_002f1e90 [B03 FUN_002f18d8]); event scripts only', 'C', '0x2f1e90'),
    5008: ('vfx', 'ABYSS_AURA', 'bone-set, life(half), size(half)',
        'six added and subtracted sprites held on each bone, fading in 10 frames after its life (\'abyssb\', B03 FUN_002e6378; section 5 "The effect commands 5000 .. 6015"; ported)', 'C', '0x2e6930'),
    5010: ('vfx', 'EXPLOSION', 'bone-set, [not read]',
        'at each bone of the set three bursts of smoke, two lights, a point that trails puffs and three chips (B03 FUN_002e6458 -> FUN_002f3c20; section 5 "The effect commands 5000 .. 6015"; ported) [corrected: the second argument has no reader]', 'C', '0x2e6a10'),
    5012: ('vfx', 'MIST', 'bone-set, puff life(half), life(half), colour, [speed(half, /60)=9, size(half)=1, yaw(deg), pitch(deg)]',
        'a puff every other frame along the bone\'s x turned by the two angles (\'mistM\', B03 FUN_002e64a8; the scripts pass the angles as halves, the case reads whole degrees: 22944 is 264 degrees; section 5 "The effect commands 5000 .. 6015"; ported)', 'C', '0x2e6a60'),
    5015: ('vfx', 'FRAME_WARP', 'bone-set',
        'with exactly two arguments, the id included: at each bone of the set a lens and two spreading rings that bend the picture behind them (B03 FUN_002e60c0; section 5 "The lens and the rings of 5015"; ported) [corrected: not an emitter variant]', 'C', '0x2e6678'),
    5017: ('vfx', 'BEAM', 'bone-set, yaw(half, deg), pitch(half, deg), time(half), speed(half, /60), half width(half), [flags 1 follow / 2 turn, colour, ALPHA index]',
        'a band of light that runs out of each bone, turned to the camera, and narrows after its time (B03 FUN_002e65f8 -> FUN_002f7b10; section 5 "The effect commands 5000 .. 6015"; ported)', 'C', '0x2e6bb0'),
    5019: ('vfx', 'INHALE', 'bone-set, life(half), radius(half), pull(half), spread(deg), size(half), [flags=4, 2 turns(deg), colour, ALPHA index]',
        'Abyss\'s inhale: 20 specks drawn into each bone, about the axis to the opponent (\'inhaleM\', B03 FUN_002e6798; section 5 "The effect commands 5000 .. 6015"; ported for the six arguments the scripts pass)', 'C', '0x2e6d50'),
    5023: ('misc', 'RESET_BONE_SIZES', '[1|2]',
        "not an effect: puts the bone sizes +0x3c0 / +0x3c4 and the rest translations of the computer side's skeleton back to 1 (B03 FUN_001c4d38, undoing FUN_0025b820); only the motions 0x10e4 .. 0x10e6 of a3 scene 0x46 run it, which the arcade never plays; not ported [corrected: not a ring effect]", 'C', '0x1c4d60'),
    5024: ('misc', 'STAT_MOVE_BIT', '-', "the battle statistics' move bit of this frame, +0x46e0 |= 0x4000 (B03 0x2e5a68): event bit 0x4000 of FUN_002fb6d0 (docs/06 section 12)", 'C', '0x2e6020'),
    6000: ('vfx', 'SHOCK_WAVE', 'bone-set, [colour, ALPHA index, thickness(half)=0.5, radius(half)=1.5, growth(half)=0, speed(half)=1/16, life(half)=20, sheet]',
        'the hits\' shock wave of six cones on the matrix of each bone, at half the alpha and whole behind (\'SHEfShWa\', B03 FUN_002abcc0; section 5 "The effect commands 5000 .. 6015"; ported)', 'C', '0x128bb0'),
    6001: ('vfx', 'SHOCK_WAVE_B', 'as 6000',
        'the same with the hits\' own cones, clear behind (B03 FUN_002acd20; section 5 "The effect commands 5000 .. 6015"; ported)', 'C', '0x128bb0'),
    6002: ('vfx', 'SWEAT', 'bone-set, [colour, speed(half)=0.05, life(half)=15]',
        'five drops, each a line, thrown off each bone with 0.075 of its movement (\'SHEfSwea\', B03 FUN_002aa860; section 5 "The effect commands 5000 .. 6015"; ported)', 'C', '0x128bb0'),
    6012: ('vfx', 'PILLAR', 'bone-set, [colour, ALPHA index, height(half)=2, rate(half), far radius(half)=1.25, rate(half), base radius(half)=0, rate(half), life(half)=60, sheet]',
        'a ring of 13 columns on the floor under each bone, fading upwards (\'SHEfPiGr\', B03 FUN_002a6bb0; section 5 "The effect commands 5000 .. 6015"; ported)', 'C', '0x128bb0'),
    6014: ('vfx', 'ROCKS', 'bone-set, [size(half)=0.25, speed(half)=0.1, life(half)=60]',
        'at each bone\'s floor six rocks that bounce and split (\'SHEfRoBr\'), twelve specks of dust (\'SHEfRoSp\') and a disc of the pillar (B03 FUN_002af0f0, FUN_002a6310, FUN_002a6bb0; section 5 "The effect commands 5000 .. 6015"; ported)', 'C', '0x128bb0'),
    6015: ('vfx', 'SPARK_MESH', 'bone-set, [colour, ALPHA index, size(half)=0.025, speed(half)=0.1, life(half)=40]',
        'the hits\' spark mesh, 15 sparks, at each bone (\'SHEfClDs\', B03 FUN_002a5740; section 5 "The effect commands 5000 .. 6015"; ported)', 'C', '0x128bb0'),
    6016: ('vfx', 'BONE_DUST', 'bone-set, [scale(half)=0.1, smoke life(half, frames)=60, duration(half, frames)=1, sound]', 'floor dust under each bone of the set (task vtable 0x4b59b8, FUN_002a30d8): a smoke of the floor surface class (FUN_0029f158, 12 classes `SmokSto`..`SmokSand`, stage textures types 32..43) on the first frame, then along the bone path while the duration lasts; optional sound id (<0x10e, 0x27b4b0) [corrected: not a generic bone effect]', 'C', '0x2a30d8'),
    6017: ('vfx', 'BONE_DUST_AIR', 'as 6016',
        '6016\'s smokes at the bone itself instead of the floor under it (task vtable 0x4b27f8; section 5; ported) [corrected: "variant of 6016"]', 'C', '0x2a30d8'),
    6018: ('vfx', 'DUST_RING', 'bone-set, [size(half)=0.3, speed(half)=0.5, smoke life(half, frames)=60, smokes=6, sound]', 'a ring of floor smokes at each bone of the set (two one-frame tasks, vtable 0x4b5930, FUN_002a3a18: n / 2 at half speed and n), surface class from the floor as in 6016 [corrected: not a trail]', 'C', '0x2a3a18'),
    6019: ('vfx', 'DUST_RING_AIR', 'as 6018',
        '6018\'s rings at the bone itself instead of the floor under it (ring vtable 0x4b27c0; section 5; ported) [corrected: "the same code as 6018"]', 'C', '0x2a3a18'),
    6022: ('vfx', 'IMPACT_FX', 'bone-set(|0x8000 = weapon point), size(/100, 1..99 else none), strength(/100), [sound, shake/1000]', 'two rings of 3 / 6 floor smokes (life 30, speeds 0.375 / 0.625 x size, as 6018) at each bone; strength > 0 also hits the breakable stage objects at the point (FUN_001c2ad0 / FUN_00170e38; without a floor polygon a stale code that breaks nothing, `stage-geometry.md` 6); sound (<0x10d), camera shake up as command 16 with the decay 0.65 (only with all five arguments and shake > 0) and pad rumble (0x1e93d8, empty in B03)', 'C', '0x2a3a18'),
    6025: ('vfx', 'IMPACT_FX_B', 'as 6022',
        '6022 again: the same rings, hit and shake, without its test of the resource id 0x2a and with the sound id 0x10d allowed (section 5; ported)', 'C', '0x2a3a18'),
    6026: ('vfx', 'BONE_LINE_DUST', 'bone-set-1, bone-set-2, [scale(half)=0.1, smoke life(half, frames)=60, duration(half, frames)=1, sound]',
        'floor smokes at rest along the line from each bone of set 2 to each of set 1 (task vtable 0x4b5968, FUN_002a3770).  The packs\' one call names the same bone twice, so nothing is drawn, and its sound 0 is the empty SE_DUMMY (section 5; ported) [corrected: "effect linking two bone sets (e.g. beams)"]', 'C', '0x2a3770'),
    6027: ('vfx', 'TEAR', 'bone-set, [colour, ALPHA index, size(half)=0.006, tail rate(half)=0.005]',
        'a tear falls from each bone (the scripts: the eye slots 64 / 72), runs out on the floor and leaves a stain (B03 vtables 0x4b5fb8, 0x4b6438; section 5 "The effect commands 5000 .. 6015"; ported) [corrected: "particle burst variant"]', 'C', '0x128bb0'),
}


# QUERY ids (native 0/1 `sc3_mscript_query` 0x18d130; native 37 = id 8).  id -> (category, name, args, meaning, tag)
# `self`/`opp` = this fighter / the opponent (fighter+0x22cc).  Pattern words: see doc 07 section 7.2.
QUERIES = {
    0: ('input', 'TAP_COUNT_RAW_DIR', 'pattern, taps, [window=10]', 'screen-relative direction (fighter+0x22f0, history +0x2a9c) matches `pattern` now and again `taps-1` times after neutral gaps within `window` frames (double-tap = 2)', 'C'),
    1: ('input', 'RAW_NIBBLE_ANY', 'mask', '(fighter+0x22f8 & mask) != 0: raw direction nibble held (bit0 fwd, bit1 back, bit2 down, bit3 up)', 'C'),
    2: ('input', 'TAP_COUNT_3D_DIR', 'pattern, taps, [window=10]', 'same as 0 on the facing-relative 3D direction (+0x2304, history +0x2a98)', 'C'),
    3: ('input', 'DIR16_ANY', 'mask', '(fighter+0x230c & mask) != 0', 'C'),
    5: ('input', 'TAP_COUNT_BUTTONS', 'pattern, taps, [window=10]', 'buttons held (+0x22e8, history +0x2a94) match `pattern` (0x8000 none, 0x8001 any, 0x8002 always, bits: (p>>8)&0xf all, p&0xf any) taps times', 'C'),
    6: ('input', 'BUTTONS_PRESSED_WITHIN', 'pattern, frames', 'OR of the pressed-edge bits (+0x22ec, history +0x2a96) over the last `frames` entries tested against `pattern`', 'C'),
    8: ('time', 'FRAME_AT / FRAME_IN', 't | t0, t1', 'motion frame equals time-expression t (argc 2) or lies in [t0, t1] (argc 3, 0x7fff = open); tolerant of frames skipped by speed > 1 (0x1b6c10). Native 37 is the shorthand', 'C'),
    9: ('anim', 'CLIP_ENDED', '-', 'channel word +0x24 (1 once the clip passed its end)', 'L'),
    11: ('flags', 'FLAG_SET', 'index', 'self.flag[index] (fighter+0x2370+index)', 'C'),
    12: ('flags', 'FLAG_CLEAR', 'index', '!self.flag[index]', 'C'),
    13: ('scene', 'SCENE_IS', 'id', 'DAT_0041ad08 == id (event-scene / mode id)', 'C'),
    14: ('anim', 'CLIP_IS', 'clip id', 'current clip id (channel +2) == id', 'L'),
    16: ('anim', 'MOTION_STARTING', '-', 'channel +0x26: 1 while the motion\'s start script runs (sc3_motion_start; the scripts run every frame)', 'C'),
    17: ('state', 'FIGHTER_ID_IS', 'id', 'fighter id (fighter+0x2320, the id given to the spawn function) == id', 'C'),
    18: ('anim', 'OTHER_CHANNEL_ACTIVE', '-', 'the other motion channel is playing a motion', 'C'),
    19: ('geometry', 'OPP_BEARING_IN_ARC', 'from_deg, to_deg', 'bearing to the opponent (+0x3b34, turns) lies in the arc [from, to] with wrap-around', 'C'),
    20: ('geometry', 'DISTANCE_IN', 'min_mm, max_mm', 'distance to the opponent (+0x3b30) within [min, max]/1000 (0x7fff = open)', 'C'),
    21: ('scene', 'BATTLE_PHASE_IS', 'phase', 'DAT_00419d28 == phase', 'C'),
    22: ('scene', 'IS_FOCUS_PLAYER', '-', 'player slot (+0x22c0) == DAT_00419d1a', 'L'),
    23: ('state', 'SUBSTATE_IS', 'v', '(fighter+0x232e & 7) == v (v = 8 / 16 / 24 never match, see 04 2.2.1)', 'C'),
    24: ('state', 'SLOT_IS', 'slot', 'player slot (+0x22c0) == slot', 'C'),
    25: ('round', 'ROUND_DECIDED', '-', 'a round result is set / the fighter is KO by life*scale < 0', 'L'),
    26: ('combat', 'STUN_WINDOW', '[a, [b]]', 'stun clock test: 0 args stun > 0; 1 arg a in [stun, previous stun) or a == 0x7fff; 2 args a <= stun <= b', 'C'),
    27: ('misc', 'LANGUAGE_SET', '-', 'the language word (A10 0x419d7c, B03 0x41977c, an s16) != 0; sc3_main_pre_init (A10 0x192360) '
        'stores 0 and nothing else writes it, so the arcade answers 0; a3: 18 calls in 10 scenes, each before a scene\'s fade-in '
        '(4007 over 60 / 120 frames): != 0 adds a 1-frame fade-in from the other colour and runs the scene\'s own 2 frames later, '
        '0 runs it at once; ported (`MotionQuery.LANGUAGE`)', 'C'),
    28: ('flags', 'OPP_FLAG_SET', 'index', 'opp.flag[index]', 'C'),
    29: ('flags', 'OPP_FLAG_CLEAR', 'index', '!opp.flag[index]', 'C'),
    30: ('geometry', 'GROUND_DISTANCE_BELOW', 'bone, [margin/1000]', 'false while rising (inertia Y + script Y > 0); true when the height of the bone over the floor (mode 0, FUN_001c28d8) is below -margin (0x1b6858; one height a bone and frame, +0x4018)', 'C'),
    31: ('anim', 'MOTION_RESTARTED', '-', 'channel +0x1e: the motion was started again while it ran', 'C'),
    32: ('input', 'BUTTONS_HELD_FOR', 'pattern, frames', 'buttons held (+0x22e8) match `pattern` for `frames` consecutive frames', 'C'),
    34: ('flags', 'VALUE_IS', 'index, v', 'self.value[index] (u16 at +0x2574+2*index) == v', 'C'),
    35: ('flags', 'OPP_VALUE_IS', 'index, v', 'opp.value[index] == v', 'C'),
    36: ('input', 'PATTERN_ALL_HELD', 'p1, p2, ...', 'all patterns hold on the held state: 0x1000|d 3D dir (+0x2304), 0x2000|d raw dir (+0x22f0), 0x3000|m dir16 mask (+0x230c), 0x4000|m raw nibble (+0x22f8); digit 5 any, 10 non-zero, 0 neutral', 'C'),
    37: ('input', 'PATTERN_ALL_PRESSED', 'p1, p2, ...', 'same on the pressed-edge fields (+0x22fc, +0x2310, +0x2314, +0x2300)', 'C'),
    38: ('input', 'RAW_DIR_PRESSED_IS', 'd', 'pressed raw direction (+0x22fc) == d', 'C'),
    40: ('input', 'DIR_PRESSED_IS', 'd', 'pressed 3D direction (+0x2310) == d', 'C'),
    42: ('combat', 'HIT_SIDE_TEST', 'v', 'tests the hit side class (+0x3b4c) of the contact', 'H'),
    43: ('input', 'COMMAND_STRICT', 'command id', 'sc3_input_command_match(self, cmd, 1) (0x1d8578), strict window', 'C'),
    44: ('input', 'COMMAND_RELAXED', 'command id', 'sc3_input_command_match(self, cmd, 0)', 'C'),
    45: ('input', 'GUARD_INPUT', 'mode 0..2', 'mode 0: flag 1 = guard held; mode 1: neutral-guard rule with flag 0x36; mode 2: 0x1e65f0; sets +0x3a9c bit', 'L'),
    46: ('anim', 'CHANNEL_SPEED_SIGN', 'v (0 / 1 / -1)', 'the running channel\'s speed +0x30 is 0 / > 0 / < 0', 'C'),
    47: ('misc', 'ROUND_STATE_GE3', '-', '!( +0x5254 < 3 )', 'H'),
    48: ('combat', 'OPP_ATTACK_KIND_IS', 'kind', 'the opponent\'s current attack record +0x34 == kind (uses +0x3b58 while comboed)', 'C'),
    49: ('combat', 'ATTACK_KIND_IS', 'kind', 'own current attack record +0x34 == kind', 'C'),
    51: ('combat', 'ATTACK_FLAGS_AND', 'mask', 'own attack record +0x32 & mask', 'C'),
    53: ('combat', 'OPP_HIT_CLASS_IS', '[c1, c2...]', 'opponent hit-strength class (+0x3a68) in the list, or >= 2 without arguments', 'C'),
    58: ('round', 'MATCH_POINT', '-', 'both fighters one round from the match (rounds won +0x39c8 >= needed +0x39cc - 1, FUN_001a1dd8); 0 in scenes 6 / 8 [corrected: not a random]', 'C'),
    60: ('state', 'OPP_FIGHTER_ID_IS', 'id', 'opponent fighter id == id', 'C'),
    62: ('misc', 'IS_HUMAN_PAD', '-', 'fighter+0x22c6 == 1', 'L'),
    64: ('round', 'ALIVE', '-', 'life >= KO threshold', 'C'),
    65: ('anim', 'NEXT_MOTION_PENDING', '-', 'a next motion is queued on the channel (+0x64 / +0x52 != -1)', 'L'),
    66: ('geometry', 'REL_BEARING_IN_ARC', 'from, to', 'relative bearing +0x3b38 in arc (see 19)', 'C'),
    68: ('geometry', 'BODY_X_TILT_IS', 'v', 'fighter+0x43a8 == v: the quarter class 0..3 of the pitch of slot 2\'s x axis (FUN_001d95f0 in the 2ND task, hysteresis 3/16 / 1/16 turn)', 'C'),
    69: ('geometry', 'BODY_Z_TILT_IS', 'v', 'fighter+0x43aa == v: the quarter class 4..7 of the negated pitch of slot 2\'s z axis (FUN_001d95f0)', 'C'),
    70: ('misc', 'FLOAT_43BC_POSITIVE', '-', 'fighter+0x43bc > 0', 'H'),
    72: ('state', 'FIGHTER_CLASS_IS', 'v', 'class of the opponent character id (two groups; inverted when opp flag +0x239c) == v', 'H'),
    73: ('combat', 'CONTACT_VALUE_3B8A', '[v]', 'recorded contact value +0x3b8a: no arg = >= 0 flag, with arg == v (guard-impact timing data)', 'L'),
    74: ('combat', 'CONTACT_VALUE_3B8C', '[v]', 'same for +0x3b8c', 'L'),
    75: ('combat', 'CONTACT_VALUE_3A40', '[v]', 'same for +0x3a40, the opponent\'s +0x3b8a while this fighter attacks (`06-combat-logic.md` 12.1 "The feet task")', 'L'),
    76: ('combat', 'CONTACT_VALUE_3A42', '[v]', 'same for +0x3a42, the opponent\'s +0x3b8c then', 'L'),
    78: ('combat', 'CONTACT_DELTA', '[v]', '+0x3a42 - +0x3b8a (> 0 or == v)', 'L'),
    81: ('flags', 'FLAG_2396', '-', 'byte +0x2396', 'C'),
    84: ('anim', 'MOTION_ENDING', '-', 'channel +0x28: 1 while the ending motion\'s script runs (FUN_001b45d8)', 'C'),
    85: ('script', 'LAST_RESULT', '-', 'DAT_00423994 (result of the previous script op)', 'L'),
    87: ('geometry', 'BONE_ON_GROUND', 'bone', 'ground contact of a collision shape / bone (0x1c9770), false while rising', 'L'),
    89: ('misc', 'FEMALE_IS', 'v', "the female byte +6 of the fighter's info record (+0x234c, `04` 2.3) == v; the common motion 0 picks its VS"
            " pose 4 / 5 by it, 6 / 7 for 1 (`03` 2.3 \"The load\") [corrected 2026-12-10: earlier \"byte 6 of the character package"
            " header\", H]", 'C'),
    90: ('misc', 'OPP_FEMALE_IS', 'v', 'same for the opponent', 'C'),
    91: ('scene', 'PAUSE_FLAG', 'v', 'DAT_00419e40 != 0 (v != 0) / == 0', 'L'),
    92: ('scene', 'GAME_SCENE_IS', 'id', 'DAT_00419d1e == id (game mode scene, doc 03)', 'C'),
    93: ('geometry', 'OPP_BEARING_FROM_OPP_IN_ARC', 'from, to', 'bearing +0x3b34 of the opponent in the arc', 'C'),
    95: ('flags', 'PREV_FLAG_SET', 'index', 'previous-frame copy flag (+0x23c6+index)', 'C'),
    97: ('flags', 'OPP_PREV_FLAG_SET', 'index', 'same for the opponent', 'C'),
    98: ('flags', 'OPP_PREV_FLAG_CLEAR', 'index', 'opp previous flag == 0', 'C'),
    101: ('misc', 'WORD_4270_IS', 'v', 'fighter+0x4270 == v', 'H'),
    102: ('flags', 'FLAG_RISING', 'index', 'flag delta (+0x2472+index) == 1: set this frame', 'C'),
    103: ('flags', 'FLAG_FALLING', 'index', 'flag delta == -1: cleared this frame', 'C'),
    107: ('state', 'RESOURCE_ID_IS', 'id', 'resource fighter id (+0x2322, after the 0x26-0x2a base-id mapping) == id', 'C'),
    111: ('round', 'LIFE_BELOW_OPP', '-', 'self life*scale < opponent life*scale', 'C'),
    115: ('scene', 'STAGE_IS', 'id', 'stage id (DAT_00419c8c) == id', 'C'),
    116: ('misc', 'BYTE_23B6', '-', 'returns byte +0x23b6', 'H'),
    117: ('state', 'WEAPON_IS', 'v', 'weapon id (+0x235a, spawn parameter 5) == v', 'C'),
    119: ('rules', 'BATTLE_RULE', 'id', 'battle rule `id` on the fighter\'s side (the word [side x 99 + id] of DAT_00465fd4 under the side\'s slot mask DAT_00465fd0, formats/stage-geometry.md 6; read only while DAT_0041a7f4 says a rule is set, else false) [corrected: not a training option]', 'C'),
    120: ('rules', 'OPP_BATTLE_RULE', 'id', 'the same on the opponent\'s side', 'C'),
    121: ('misc', 'ALWAYS_FALSE', '-', 'placeholder id: the handler returns 0', 'C'),
    122: ('scene', 'NTSC_IS', '[v=1]', 'DAT_00399558 == v (0 = 60 Hz / 1 = 50 Hz mode)', 'C'),
    123: ('round', 'LIFE_AT_LEAST', 'percent', 'life >= percent * 240 / 100', 'C'),
    124: ('round', 'ROUND_RESULT_IS', 'group', 'round result code (+0x39d8) in group: 1 {1,2,10 win-type}, 3 {3, 0xb ring-out}, 4 {4, 0xc time up}, else exact', 'L'),
    125: ('misc', 'WORD_51E8_IS', 'v', 'fighter+0x51e8 == v', 'H'),
    126: ('round', 'CLOCK_ELAPSED_GE', 'seconds', 'round clock elapsed >= seconds', 'L'),
    127: ('misc', 'RANDOM_PERCENT', 'percent', 'random(0..1) <= percent / 100 (0x154d68)', 'L'),
    128: ('misc', 'FIGHTER_SIGN_1E140', 'v', 'sign bit tests of the words at +0x1e140 (v 0 = >= 0, 1 = < 0)', 'H'),
    130: ('misc', 'FIGHTER_SIGN_1E13C', 'v', 'same for +0x1e13c', 'H'),
    132: ('input', 'COMMAND_MODE2', 'command id', 'sc3_input_command_match(self, cmd, 2)', 'C'),
    133: ('state', 'CLASS_IS', 'v', 'the class byte +7 of the fighter\'s info record (+0x234c, `04` 2.3; FUN_001b1bf8 = B03 '
          '0x1b1c38: lw / jr / lb 7) == v; every one of the scripts\' uses asks 8 (a console-mode class), false for every arcade '
          'fighter (2, the bosses too) [corrected 2026-12-11: earlier "0x1b1bf8() == v (battle sub-phase)", L]', 'C'),
    134: ('state', 'OPP_CLASS_IS', 'v', 'same for the opponent; no script uses it', 'C'),
    135: ('misc', 'WORD_2348_IS', 'v', 'fighter+0x2348 == v', 'H'),
    142: ('state', 'SECONDARY_STATE_IS', 'id', 'fighter+0x232e == id: the costume and colour number k the fighter was loaded with (`04-content-tables.md` 2.2.1); 4 calls, all in script 0 of Lizardman\'s pack 0632, before command 4050 [C code + data; corrected 2026-12-25: "a stance/sub-state word; its role is unresolved"]', 'C'),
    143: ('anim', 'NEXT_MOTION_QUEUED', '[mask]', 'channel(s) in mask have +0x52 != -1 (queued next motion)', 'C'),
    145: ('input', 'OPP_PATTERN_ALL_PRESSED', 'p1, ...', 'query 37 on the opponent', 'C'),
    147: ('input', 'OPP_BUTTONS_PRESSED_WITHIN', 'pattern, frames', 'query 6 on the opponent', 'C'),
    1000: ('vfx', 'CYCLE_A', '-', "0x213e60 (B03 0x213978): the fighter's cycle counter 1 .. n (n = 3 / 2 / 1 by the byte table B03 0x43f470, capped at 2 for class byte 3 or an id above 0x27 on a resource below it), stepped once per VSync count (the stamp is the query's) - not an effect slot's state; `MotionQuery._cycle`", 'C'),
    1001: ('vfx', 'CYCLE_B', '-', '0x213fb8 (B03 0x213ad0): the same with the table B03 0x43f4d0 (4 / 3 / 1) and 1 off the limit for class byte 3', 'C'),
    2000: ('state', 'WALL_CLASS_IS', 'v', 'surface class (word +0xc >> 3) of the wall polygon the stage push touched last (DAT_004269a8[slot], 0x1bfc38) == v', 'C'),
    2001: ('state', 'WALL_ANGLE_IN', 'lo, hi', 'lo <= the move\'s bearing against that wall\'s normal (degrees - 180, DAT_00426978[slot], 0x1bfc90) <= hi', 'C'),
    2002: ('state', 'POINT_ON_GROUND', 'point id', 'FUN_00283540 [corrected 2026-10-31: not "sound playing"]: the fighter\'s point `id` (0..0x1f a matrix slot, 0x20..0x2c a body probe, 0x2d..0x31 the extents, 0x10c the middle of slots 21 / 17, 0x103 / 0x104 a weapon tip) is over ground: the surface class under it (any polygon, FUN_001c28d8 mode 2) is not 12 (ring-out), and always without a stage table; ported (`StagePush.point_on_ground`)', 'C'),
    2003: ('state', 'WALL_TURN_IN', 'lo, hi', 'lo <= the wall normal\'s bearing off the facing (degrees, DAT_00426988[slot], 0x1bfce8) <= hi', 'C'),
    2004: ('state', 'WALL_CRACKED', '-', 'a breakable wall cracked under the fighter (the crack frame DAT_004269f8[slot] != 0, 0x1bfd10)', 'C'),
    2005: ('state', 'WALL_KIND', '-', 'that wall polygon\'s kind (word +0xc & 7): 1 -> 2, 5 -> 1, else 0 (0x1bfd30)', 'C'),
    3002: ('combat', 'CONTACT_VALUE_3A44', '[v]', 'recorded contact value +0x3a44, the opponent\'s +0x3b8e then (query 0x4b)', 'L'),
    3003: ('combat', 'CONTACT_VALUE_3A46', '[v]', 'recorded contact value +0x3a46, the opponent\'s +0x3b90 then (query 0x4b)', 'L'),
    3005: ('combat', 'ATTACK_DAMAGE_AT_LEAST', 'damage', 'damage of the attack that hit (record +0x3b50 +0x3a, else *(+0x3b54)) >= value [corrected: at least]', 'C'),
    3006: ('state', 'FIGHTER_CLASS_IS_SELF', 'v', 'same as 72 for this fighter', 'H'),
    4001: ('scene', 'EVENT_TIME_WINDOW', 't, [t2]', 'FUN_002906f0 on the event clock (A10 0x41a890: +0 now, +4 the previous step, 1/300 s = 5 a frame): the step covers frame t, lo < 5t <= hi with lo / hi the two clocks in order; with t2 it overlaps t .. t2 (5t <= hi and lo < 5 t2); 0x7fff is an open bound; the block stays 0 in a bout, so only t = 0x7fff holds there; the a3 scripts\' time gate (6438 calls in 90 scenes); ported (`MotionQuery._event_window`) [corrected: not an object query]', 'C'),
    4002: ('scene', 'EVENT_BYTE_0C', '[v]', 'the event block\'s byte +0xc (== v), the byte command 4013 sets', 'C'),
    4003: ('scene', 'EVENT_TIME_WINDOW_B', 't, [t2]', 'the same window as 4001', 'C'),
    4004: ('scene', 'EVENT_SCENE_SLOT', '[v]', 'DAT_0041a6a0 (== v): the a3 scene slot the battle load plays instead of a stage when it is 0x40 or more (FUN_00199238); scene 8\'s init (FUN_001a7138) sets 0xffff outside modes 0xf / 0x13, which the arcade never stores', 'C'),
    4005: ('scene', 'EVENT_COUNTER', '-', 'DAT_0041a6a2, the word command 4024 sets [corrected 2026-11-21: named COUNTER_41A6A2, H]', 'C'),
    4006: ('state', 'FIGHTER_ID_IN_LIST', '[id1, id2...]', 'fighter id in the list (no arg: returns the id)', 'C'),
    4007: ('scene', 'EVENT_TIME_FRAMES', '-', 'the event clock in frames: +0 / 5 truncated toward zero, as s16; a3: 50 calls in 2 scenes', 'C'),
    4008: ('scene', 'EVENT_BYTE_12', '-', 'the event block\'s byte +0x12 (argc 1 only, else 0), the byte command 4032 sets', 'C'),
    4009: ('state', 'OPP_FIGHTER_ID_IN_LIST', '[id1, id2...]', 'same for the opponent', 'C'),
}


def load_usage(path):
    out = {}
    with open(path, newline='') as f:
        for r in csv.DictReader(f):
            if r['kind'] in ('cmd', 'sched-cmd'):
                d = out.setdefault(int(r['id']), {'uses': 0, 'packages': 0, 'argc': set(), 'ex': r['example_args']})
                d['uses'] += int(r['uses'])
                d['packages'] = max(d['packages'], int(r['packages']))
                d['argc'].update(r['argc_set'].split('/'))
    return out


def write_csv(usage, out_path):
    ids = sorted(set(CMDS) | set(usage))
    with open(out_path, 'w', newline='') as f:
        w = csv.writer(f, lineterminator='\n')   # the tracked file has LF line ends
        w.writerow(['id', 'hex', 'category', 'name', 'args', 'effect', 'confidence', 'engine', 'argc_seen', 'uses', 'packages', 'example_args'])
        for i in ids:
            c = CMDS.get(i, ('', '', '', '', '', ''))
            u = usage.get(i, {'uses': 0, 'packages': 0, 'argc': set(), 'ex': ''})
            w.writerow([i, '0x%x' % i, c[0], c[1], c[2], c[3], c[4], c[5], '/'.join(sorted(u['argc'], key=lambda s: int(s) if s.isdigit() else 0)),
                        u['uses'], u['packages'], u['ex']])


def markdown_queries(usage):
    """Markdown table of the query ids grouped by category."""
    lines = []
    order = ['input', 'time', 'state', 'flags', 'combat', 'geometry', 'anim', 'round', 'scene', 'rules', 'sound', 'vfx', 'script', 'misc']
    for e in QUERIES.values():          # a category outside the order goes last (it was dropped before 2026-11-22)
        if e[0] not in order:
            order.append(e[0])
    for cat in order:
        rows = [(i, e) for i, e in sorted(QUERIES.items()) if e[0] == cat]
        if not rows:
            continue
        lines += ['', '### %s' % cat, '', '| id | hex | name | arguments | meaning | tag | uses |', '|---:|---:|---|---|---|---|---:|']
        for i, e in rows:
            u = usage.get(i)
            lines.append('| %d | 0x%x | `%s` | %s | %s | %s | %s |' % (i, i, e[1], cell(e[2]), cell(e[3]), e[4], uses_cell(u, e[3], '%(uses)d')))
    return '\n'.join(lines)


def a3_count(effect):
    """(calls, scenes) of the a3 scripts that an effect text quotes, else None."""
    m = A3_COUNT.search(effect)
    if not m:
        return None
    calls, scenes = (int(g) for g in m.groups() if g is not None)
    return calls, scenes


def uses_cell(u: dict | None, effect: str, kh11_form: str = '%(uses)d (%(packages)d)') -> str:
    """The tables' uses column: the KH11 packs' count (`kh11_form` of the usage row, or '-') and the a3 scripts' count the text
    quotes."""
    a3 = a3_count(effect)
    a3 = 'a3: %d in %d scene%s' % (a3[0], a3[1], '' if a3[1] == 1 else 's') if a3 else ''
    if u:
        kh11 = kh11_form % u
        return '%s, %s' % (kh11, a3) if a3 else kh11
    return '- (%s)' % a3 if a3 else '-'


def cell(text: str) -> str:
    """A table cell of the markdown: a `|` of the text escaped, so the cell reads as the CSV does."""
    return text.replace('|', '\\|')


def markdown_table(usage):
    """Markdown table of the commands grouped by category (used for docs/formats/motion-commands.md)."""
    order = ['physics', 'facing', 'anim', 'combat', 'input', 'camera', 'ui', 'sound', 'screen', 'vfx', 'fx', 'scene', 'misc']
    lines = []
    for cat in order:
        rows = [(i, e) for i, e in sorted(CMDS.items()) if e[0] == cat]
        if not rows:
            continue
        lines.append('')
        lines.append('### %s' % cat)
        lines.append('')
        lines.append('| id | name | arguments | effect | tag | uses (packages) |')
        lines.append('|---:|---|---|---|---|---:|')
        for i, e in rows:
            u = usage.get(i)
            lines.append('| %d | `%s` | %s | %s | %s | %s |' % (i, e[1], cell(e[2]), cell(e[3]), e[4],
                                                              uses_cell(u, e[3])))
    return '\n'.join(lines)


def load_query_usage(path):
    out = {}
    with open(path, newline='') as f:
        for r in csv.DictReader(f):
            if r['kind'] == 'query':
                out[int(r['id'])] = {'uses': int(r['uses']), 'packages': int(r['packages']), 'argc': r['argc_set'], 'ex': r['example_args']}
    return out


def write_query_csv(usage, out_path):
    ids = sorted(set(QUERIES) | set(usage))
    with open(out_path, 'w', newline='') as f:
        w = csv.writer(f, lineterminator='\n')   # the tracked file has LF line ends
        w.writerow(['id', 'hex', 'category', 'name', 'args', 'meaning', 'confidence', 'argc_seen', 'uses', 'packages', 'example_args'])
        for i in ids:
            q = QUERIES.get(i, ('', '', '', '', ''))
            u = usage.get(i, {'uses': 0, 'packages': 0, 'argc': '', 'ex': ''})
            w.writerow([i, '0x%x' % i, q[0], q[1], q[2], q[3], q[4], u['argc'], u['uses'], u['packages'], u['ex']])


def table_usage(path: str, queries: bool = False) -> dict[int, dict]:
    """The usage columns of a tracked table (docs/data/mscript_commands.csv, or mscript_queries.csv with `queries`) in the form
    load_usage / load_query_usage give them, so the tables can be rebuilt from the documented text without the game's data."""
    out = {}
    with open(path, newline='') as f:
        for r in csv.DictReader(f):
            if int(r['uses']):
                argc = r['argc_seen'] if queries else set(r['argc_seen'].split('/'))
                out[int(r['id'])] = {'uses': int(r['uses']), 'packages': int(r['packages']), 'argc': argc, 'ex': r['example_args']}
    return out


def refresh_doc(text: str, usage: dict, query_usage: dict) -> str:
    """docs/formats/motion-commands.md with its generated tables rebuilt: in section 3 (commands) and section 4 (queries) from
    the first category heading to the next section's heading; the headings, the prose before the tables and the rest of the
    text are kept."""
    s4 = text.index('\n## 4. ')
    s5 = text.index('\n## 5. ', s4)
    c0 = tables_start(text, text.index('\n## 3. '), s4)
    q0 = tables_start(text, s4, s5)
    return text[:c0] + markdown_table(usage) + '\n' + text[s4:q0] + markdown_queries(query_usage) + '\n' + text[s5:]


def tables_start(text: str, section: int, end: int) -> int:
    """Where a section's generated tables begin: the newline before its first '### ' heading, or, with none yet, the position
    after the last line of the section's text before `end` (one newline kept; the tables start with a blank line)."""
    q = text.find('\n### ', section, end)
    if q >= 0:
        return q
    q = end
    while q > section and text[q - 1] == '\n':
        q -= 1
    return q + 1


def refresh(cmd_csv: str, query_csv: str, doc: str) -> None:
    """Rewrite the two tracked tables and the doc's tables from CMDS / QUERIES, keeping the usage columns the tables hold."""
    usage, query_usage = table_usage(cmd_csv), table_usage(query_csv, queries=True)
    write_csv(usage, cmd_csv)
    write_query_csv(query_usage, query_csv)
    with open(doc, encoding='utf-8') as f:
        text = f.read()
    with open(doc, 'w', encoding='utf-8', newline='\n') as f:
        f.write(refresh_doc(text, usage, query_usage))


def main():
    if len(sys.argv) > 1 and sys.argv[1] == '--refresh':
        if len(sys.argv) != 5:
            sys.exit('usage: mscript_commands.py --refresh <mscript_commands.csv> <mscript_queries.csv> <motion-commands.md>')
        refresh(sys.argv[2], sys.argv[3], sys.argv[4])
        return
    if len(sys.argv) > 3 and sys.argv[1] == '--queries':
        write_query_csv(load_query_usage(sys.argv[2]), sys.argv[3])
        print('queries', len(QUERIES), 'undocumented used', sorted(set(load_query_usage(sys.argv[2])) - set(QUERIES)))
        return
    if len(sys.argv) > 2 and sys.argv[1] == '--markdown-queries':
        print(markdown_queries(load_query_usage(sys.argv[2])))
        return
    if len(sys.argv) > 2 and sys.argv[1] == '--markdown':
        print(markdown_table(load_usage(sys.argv[2])))
        return
    usage = load_usage(sys.argv[1])
    write_csv(usage, sys.argv[2])
    missing = sorted(set(usage) - set(CMDS))
    print('commands', len(CMDS), 'used', len(usage), 'undocumented used ids', missing)


if __name__ == '__main__':
    main()
