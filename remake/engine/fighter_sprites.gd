class_name FighterSprites
extends RefCounted
## The generic sprite system FUN_0020c588 of the fighters' effect commands (docs/formats/motion-commands.md 5; A10 addresses)
## for the classes of the default emitter: 1020 / 1025 (FUN_002139e8) kinds 0..13 and 17, and 1000 / 1024 with mode >= 8,
## of the streak emitter: 1006 (FUN_00213868), of the ribbon emitter: 1005, 1018 and 1020 kinds 14..16, the flashes of 1016 and
## 1018 (classes 23 and 0x33, FUN_0020c140), 1001's sparks (class 8) and 1029's bursts (FUN_00213c80), and the quad emitter's
## classes 0x18 / 0x1d (FUN_0020f648; 1005's mode 1).
## * FUN_002139e8 (scale, fighter, bone set, time, kind, colour, flags): class 0x43f930[kind], particles a bone max(4,
##   (int) (0x43f980[kind] x scale)), size 0x43fa20[kind] (kind 17: 0.5 while fighter +0x232e == 0), colour 0xc1 ->
##   0x43f9d0[kind]; time < 0 = to the motion's end (running channel +0x10 - +8), <= 0 -> 1.
## * FUN_0020c588: three sibling tasks under the effect root: the group (FUN_0020e718, update FUN_0020e7d8) emits, the
##   particle array (FUN_0020d7a0: a pool of count x bones particles of 0x1a0 bytes, newest first; update FUN_0020d8d8) moves
##   them, the emitter (default kind FUN_0020eef0, draw FUN_0020f1e8) writes one sprite each (draw type 5, ALPHA 0x48 = Cs As
##   + Cd; sprites 0x24 / 0x25: 0x44 = (Cs - Cd) As + Cd, FUN_0020f0a0).  Class table 0x43e270 (0x50 bytes): +0x00 the spawn template, +0x04 the emission channel, +0x08 the rate, +0x10 /
##   +0x1c / +0x20 / +0x2c the size callback (FUN_0020af00 / 0x20b088), +0x30 / +0x34 the life, +0x38 the channel block,
##   +0x3c the force block, +0x40 the sprite descriptor, +0x48 the flags.
## * Group frame (FUN_0020e7d8): flags 1 -> spawn (int) (rate x emission channel) particles (FUN_0020e978); the emission
##   channel steps (FUN_0020b388); flags 8 -> time -= 1, the group ends at time <= 0 (the particles live on).
## * Spawn (FUN_0020e978, flags 0x40 = on the bones): life scale s = life0 + life1 r; the bone of the set's iterator
##   (FUN_0020d218, round robin); the bone's vector pair (FUN_0020d368: weapon bones 23..31 through the trail table
##   0x43fd38 / 0x440100, the others 0x4433a0) through this and last frame's matrices, both lerped by t = 0.1 + 0.4 r (the
##   same r), the point lerped from this frame's toward last frame's by (i + 1/2) / n; flags 0x40000 puts it no higher than
##   the floor; unless flags 0x200, a point whose squared move is below 0.2 (FUN_00103158: less than 0.447 m) ends this
##   frame's spawning after it.  With the array's target (+0x24, a 1010 point) the point is the target's.  FUN_0020b308:
##   d = (cube r - offset)^ (template +0x10 / +0x20), velocity d (v0 + v1 r), position += d (r0 + r1 r).  Size callback:
##   half size a + c r, depth scale b + d r.  Channels (FUN_00209438): 8 x (value, rate) from the block, rates / s (but a
##   wrapping or bouncing channel 5); flags 0x1000 adds r to channel 4.
## * Particle frame (FUN_0020d8d8 / FUN_002094c8 / FUN_002071e0 / FUN_002072a0): the channels step (FUN_0020b388: clamp,
##   wrap (+0x80 bits) or bounce (+0x84 bits) in [min, max] of block +0 / +8); channel 0 <= 0 kills; p += (v + F) dt with F =
##   force (0.6 + 0.4 r) (one r a frame for the array; plus the zero vector 0x439620 x block +0x14), v *= drag^dt.
## * Sprite (FUN_0020f1e8 / FUN_0020f580; record format stage-geometry.md 3.3): a new particle takes its half size and a
##   random flip (descriptor flags 0x8000: bits 1 / 2) and variant (descriptor +6 >= 2); cell = variant base + (int) (frames x
##   channel 5); scale x / y = channels 1 / 2, turn = channel 4, alpha = channel 6 (<= 1 with flags 0x2000000) x colour alpha;
##   colour FUN_002076b8: hue code / 32 sextants (0xc0 / 0xc1 white, 0xff the fighter's) with 0x43f5d0 = (s 0.78, v 1.5,
##   a 2.0), rgb clamped to 1 (FUN_0011aed0), alpha x size.  The sprites come from the effect set a2/0000 (fx_0000.glb), the
##   cells from the descriptor's UV table (a grid).
## * Streaks (emitter FUN_00207da0 of classes 0x12 / 0x13 / 0x30 / 0x31 / 0x32, init FUN_00207f80 / FUN_00208028, frame
##   FUN_002080f8 / FUN_00208428; 1006 through FUN_00213868): the particle gives only the cell, the alpha and its bone; each
##   frame after its first a quad spans the bone's vector pair (FUN_0020d368: P0 = M v0, P1 = M v1 with this frame's matrix,
##   half width w = the pair's w (body: 0x4433a0 entry +0xc x 0x439720[fighter +0x2320]; weapon bones: the trail row's
##   0x44010c + 0x20 row) x the emitter's scale (+0xfc, x 1.4 with its flags bit 0)).  In the camera frame (view matrix
##   0x398a08 +0x44c): both ends move out by 0.4 w along P0 - P1; if the screen part of P0 - P1 is shorter than 2 w, both
##   take the middle's depth and P1 / P0 move down / up by w and the axis is vertical; corners P1 -+ n, P0 -+ n with n =
##   (axis x z)^ w (UV corners 0 .. 3 of the cell).  Draw type 9 (task flags 0x289) through the projection (record +0x1d =
##   2, matrix +0x454), ALPHA 0x48 = Cs As + Cd.
## * Ribbons (emitter FUN_00208c50 of classes 9 / 0x19 .. 0x1c / 0x3a / 0x3b, init FUN_00208e00 / FUN_00208e88, frame
##   FUN_00208ef8): every particle keeps a ring of its last 16 positions (+0x60, the array's head +0x14 steps down by one a
##   frame; the spawn fills all 16).  FUN_0020d8d8 writes the new head from the old one: with array flags 0x8000 lerp(old, P,
##   channel 2), P = the target's point or lerp(M v1, M v0, channel 3) of the bone (this frame's matrix), else old + (v + F) dt
##   (v = 0 with 0x2000; v x= drag); then 0x4000 adds 0.32 r - 0.16 per axis to the OLD head (0x10000 under 0x8000: 0.08 r -
##   0.04); 0x400000 stops the head before slot 0 and sets 0x2000.  The strip (FUN_00214c20): [h, h, h + 1 .. h + 15, h + 15]
##   through the trails' B-spline (FUN_00215cc0, table +0xa8: 0 = the knots only, 2 = 3 points a segment), in the camera frame
##   widened by the half size (+0x180) along each step turned a quarter turn about z (FUN_00214cb8, joints averaged), arc
##   length along the - side (FUN_00214ef0); FUN_00215788: pairs (+ side, UV the cell's centre; - side, UV on the circle of the
##   cell at the arc length) with alpha A (1 - i / n), A = channel 6 x colour alpha.  Draw type 9, ALPHA 0x48, sprite 30.
## * 1010 (FUN_0020fce0): the follow point DAT_0043f7f4 (a task: the slot's origin, or M v0 of a bit-0xf000 bone, + 0; a2 != 0
##   follows every frame (FUN_0020ff10), else the command's frame only); set 0x5a (1018) makes the array's target this point.
## * Flash (FUN_00212088 -> FUN_0020c140, class 23): one default particle at the 1010 point (or a slot's origin), the fixed
##   white; its descriptor's flags 0x4000 make the task draw type 22 (FUN_001167e0): the quarter sheet mirrored about the point.
## * Point source (FUN_002095b0, a call's point): classes without flags 0x8040 spawn at it.
## * Quads (FUN_0020f648 / FUN_0020f948 / FUN_0020fbc0): one quad a particle from ring[head + 3] to ring[head], widened by the
##   half size along the step's quarter turn.  Bursts (FUN_00208650 / FUN_00208980 / FUN_00214fc0, class 0x37 of 1029): 16
##   spikes a particle, tips head + half x channel 2 x (dir_k turned by the velocity's angles), width w_k x channel 2 x 0.2.
## * Bursts (FUN_0020c140, B03 FUN_0020bc58; the hit sparks HitSparks, 1018's flash): (time, size scale, class, count,
##   descriptor (every caller -1: the class's), colour (an entry of the fixed colours 0x439630, < 0 the class's +0x44), direction,
##   point, flags, fighter (0: the shared group 2, or 3 with flags 0x100000)) without a bone set (count particles), the size
##   callback's four terms x the scale (FUN_0020af00), the emitter's colour pointer on the fixed entry (no HSV, no alpha
##   scale), the direction in the group (+0xe0) and the point as the source (none: the array's target = the 1010 point).  Its
##   emitter by class: 5 quads, 0xb discs, 0xd / 0xe ribbons (+0xa8 = 2), 0x12 streaks, 0x25 annuli, 0x26 bursts, the others
##   the default emitter.
## * The spawn's direction (FUN_0020b200 / FUN_0020b308): d = cube r - offset + the group's direction, normalised (unless
##   shorter than 1e-7, FUN_00214228); flags 0x80 then sets the velocity to the direction.  FUN_0020c588's direction is 0.
## * Discs (emitter FUN_0020cab8, class 0xb; frame FUN_0020cd70): a fan of 16 triangles a particle from its head: the 16 points
##   of the list 0x528a48 (FUN_0020ca90 at the boot: (0, 1, 0) turned about z by k / 16 turn (FUN_00214338), x (0.3 + 0.7 r))
##   scaled by half size x channel 2 and turned by the velocity read as three angles (FUN_0020bf70 with FUN_00101638; the axis
##   scale 0x43f600 is 1); centre UV the cell's centre, rim UV the cell's circle at the angle of the list's NEXT entry
##   (FUN_0020bf70 copies +0x1c; the last entry's is a heap word [H: taken as 1]); alpha channel 6 x the colour's alpha.
## * Annuli (emitter FUN_00207840, class 0x25; frame FUN_00207ac0): per particle a strip of 32 segments between the polar
##   angles 0.1 x channel 2 and that + 0.025 turn (FUN_00214558: (0, 0, 1) about x, then about z by k / 32), moved by (0, 0,
##   -1) and scaled by the half size (+0x184), then turned to the burst's direction (FUN_002148e8: pitch -atan2(y, |xz|), yaw
##   atan2(x, z)) at the head (FUN_00214688); UV radius 0 (inner) -> 1 (outer, the cell's circle), alpha channel 6 x the
##   colour's alpha.
## * Floor bounce (array flags 0x20000, class 5; FUN_0020d8d8): the particle starts with one bounce (+0x194 = 1); each frame
##   after the new head FUN_001bfda8 casts old -> new head through the collision table (StagePush.bounce): a hit reflects the
##   step into the velocity and puts the head at the hit point + it, no drag that frame; without the push table the cast
##   answers -1, a hit without a turn; any hit with no bounce left kills the particle.  Checked on sprite_attract3.json.
## The depth (GsDepth): the sprites' depth scale (`depth`, record +0x38: Z x it) and the streaks' w bias (FUN_00207f80: record
## +0x1f = 8, +0x28 = STREAK_BIAS, negative with the emitter's flags bit 0) [C code].
## Not ported: FUN_0020dd90 (flags 0x200000: no call passes them), class 0x36, kind 18 (class 36 has no time limit), the
## negative / > 0xff colour codes, the floor colour of flags 0x4000000, kind 17's +0x232e size [L] (the renderer's near fade,
## alpha x w below w = 1, is the billboards', StageFx.billboards); the sorted sprites (F_SORT, `sort_order`) are ordered within their group only (the game's
## ordering table interleaves every sorted packet of the frame; a group's draw order matters only for the mixing sprites).

const TICK := 1.0
const KINDS := 19
## 0x43f930 / 0x43f980 / 0x43f9d0 / 0x43fa20 per 1020 kind: class, particles a bone, colour code, size.
const KIND_CLASS := [39, 40, 41, 42, 31, 32, 33, 34, 43, 35, 46, 45, 44, 57, 27, 28, 59, 47, 36]
const KIND_COUNT := [48, 48, 48, 48, 48, 48, 48, 48, 48, 48, 48, 48, 24, 4, 16, 16, 4, 4, 4]
const KIND_COLOUR := [8, 0xc0, 4, 0xc1, 8, 0xc0, 4, 0xc1, 0xc0, 0xc0, 0x90, 0x90, 4, 0x90, 0x80, 0x60, 0xb0, 8, 0xc1]
const KIND_SIZE := [1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 0.69999999, 0.69999999, 1.0, 1.0, 1.0, 0.39999998, 1.0, 1.0,
	1.0, 0.39999998, 1.0]
const COUNT_MIN := 4
const COLOUR_KIND := 0xc1                 # the kind's colour
const WHITE_FIRST := 0xc0                 # 0xc0 / 0xc1: saturation 0
const HUE_OWN := 0xff
const HUE_STEP := 0.03125
const HSV_DEFAULT := [0.0, 0.78, 1.5, 2.0]  # 0x43f5d0 (FUN_0020ca20): h, s, v, a
## Class flags (+0x48, or-ed with the call's).
const F_EMIT := 0x1
const F_COUNTED := 0x4
const F_TIMED := 0x8
const F_FLIP := 0x10
const F_LIFE_TIME := 0x20
const F_BONES := 0x40
const F_COPY_VELOCITY := 0x80
const F_ENDLESS := 0x100                  # FUN_0020e7d8: the count and time limits (4 / 8) off: emits until released
const F_EVERY := 0x200                    # no slow-point rule
const F_PHASE := 0x1000
const F_FLOOR := 0x40000
const F_ETERNAL := 0x80000                 # FUN_0020d3f0 [B03]: FUN_00208fe0's mask 0x41, channels 0 (the life) and 6 held
const F_GROUP_B := 0x100000                # FUN_0020c0a0: the side's second effect group (2 side + 5); the port clears both
const ETERNAL_HOLD := 0x41
const F_FLOOR_COLOUR := 0x4000000          # the floor polygon's colour (not ported)
const F_SORT := 0x1000000                  # the draw record's +0xa = 1 (FUN_0020f0a0): the sprites go through the ordering table
const F_ALPHA_CLAMP := 0x2000000
const PORTED_FLAGS := F_EMIT | F_COUNTED | F_TIMED | F_FLIP | F_LIFE_TIME | F_BONES | F_COPY_VELOCITY | F_EVERY | F_PHASE | \
		F_FLOOR | F_FLOOR_COLOUR | F_SORT | F_ALPHA_CLAMP | F_ETERNAL | F_GROUP_B | F_ENDLESS
## Array flags of the ring (FUN_0020d8d8), ported for the ringed emitters (the default emitter draws only the head).
const F_STILL := 0x2000                     # no velocity
const F_JITTER := 0x4000                    # the old head += 0.32 r - 0.16 per axis
const F_FOLLOW := 0x8000                    # the head follows the bone (or the target) by channel 2
const F_JITTER_FINE := 0x10000              # under 0x8000 without 0x4000: 0.08 r - 0.04
const F_BOUNCE := 0x20000                   # one floor bounce (FUN_001bfda8), +0x194 = 1 at the spawn
const F_HOLD := 0x400000                    # the head stops before slot 0 (and sets 0x2000)
const RIBBON_FLAGS := F_STILL | F_JITTER | F_FOLLOW | F_JITTER_FINE | F_HOLD | F_BOUNCE
const JITTER := [0.32, 0.16]
const JITTER_FINE := [0.08, 0.04]
const RING := 16
const CH_FOLLOW := 2
const CH_ALONG := 3
## FUN_0020c588: the ribbon classes (emitter FUN_00208c50) and their B-spline table (+0xa8: 2 for 0x1a / 0x1c / 0x3a).
const RIBBON_CLASSES := [9, 0x19, 0x1a, 0x1b, 0x1c, 0x3a, 0x3b]
const RIBBON_WEIGHTS := {0x1a: 2, 0x1c: 2, 0x3a: 2}
## FUN_0020f648 (classes 0x18 / 0x1d): one quad a particle from its position 3 frames ago to its head.
const QUAD_CLASSES := [0x18, 0x1d]
const QUAD_BACK := 3
## FUN_00208650 (class 0x37): 16 spikes a particle (FUN_00214488: (1, 0, 0) turned by three random angles, w 0.4 + 0.6 r).
const BURST_CLASSES := [0x37]
const BURST_SPIKES := 16
const BURST_W := [0.39999998, 0.59999996]
const BURST_WIDTH := 0.19999999            # FUN_00208980: width = channel 2 x 0.2 x w
const BURST_TIP := 0.099999994             # FUN_00214fc0: the + corner's UV at 0.1 turn on the cell's circle
## Descriptor flags 0x4000 (FUN_0020f0a0): task flags 0x396 = draw type 22 (FUN_001167e0): the cell mirrored into 4 quadrants
## (corners UV corner 0, edge midpoints corners 1 / 2, the centre corner 3).
const DESC_MIRROR := 0x4000
## FUN_00212088 (1016, 1018): FUN_0020c140 (time 1, size scale 1, class 0x43f870[kind], one particle, the class's colour).  The
## scripts ask for the kinds 0 (1018's too) and 1.
const FLASH_CLASSES := [23, 0x33]
## FUN_00209198 (1001): FUN_0020c140 (time 1, size scale 1, class 8, two particles, the class's colour), 16 times.
const DRAG_CLASS := 8
const DRAG_COUNT := 2
## The 15 fixed colours (FUN_00207328 = B03 FUN_00206e40: rgba floats, up to 2 / 3): the bursts' colour argument and the
## classes' +0x44 (`fixed` of a class row, 0 without).
const FIXED := [Color(1.0, 1.0, 1.0, 1.0), Color(0.92549014, 0.49019605, 0.30588233, 0.79999995), Color(1.4, 1.4, 2.0, 1.0),
	Color(0.9960784, 0.9647058, 0.6588235, 1.0), Color(1.0, 1.0, 1.0, 0.39999998), Color(1.0, 1.0, 1.0, 2.0),
	Color(1.5999999, 1.5999999, 1.5999999, 1.0), Color(0.39999998, 0.79999995, 1.0, 1.0), Color(0.39999998, 0.79999995, 1.0, 1.0),
	Color(0.59999996, 1.0, 0.79999995, 1.0), Color(0.59999996, 1.0, 1.0, 1.0), Color(1.0, 0.29999998, 0.29999998, 3.0),
	Color(0.9, 0.7, 0.7, 1.0), Color(0.9, 0.79999995, 0.59999996, 1.0), Color(0.75, 1.0, 0.25, 1.0)]
## FUN_0020c140's emitter by class (the others: the default emitter FUN_0020eef0).
enum Emitter { DEFAULT, STREAK, RIBBON, QUAD, BURST, DISC, ANNULUS }
const BURST_EMITTERS := {5: Emitter.QUAD, 0xb: Emitter.DISC, 0xd: Emitter.RIBBON, 0xe: Emitter.RIBBON, 0x12: Emitter.STREAK,
	0x25: Emitter.ANNULUS, 0x26: Emitter.BURST}
const BURST_RIBBON_WEIGHTS := 2              # its 0xd / 0xe ribbons: +0xa8 = 2
## FUN_0020ca90 (B03 FUN_0020c5a8): the disc emitter's 16 points (FUN_00214338 (0, 1, 1, 0x442d70 = (0, 1, 0), 1, 2, 16, 0)),
## each x (0.3 + 0.7 r).
const DISC_POINTS := 16
const DISC_RADIUS := [0.29999998, 0.7]
const DISC_LAST_ANGLE := 0.0                 # the angle word after the list, in the next heap block: 0 in every state read [C capture]
const DISC_SEED := 0x528a48
## FUN_00207ac0: the annulus' polar band (turns) and segments; its frame (0x43a4b0: angles 0, 0x43a4c0: the offset).
const ANNULUS_BAND := [0.099999994, 0.024999999]
const ANNULUS_SEGS := 32
const ANNULUS_OFFSET := Vector3(0.0, 0.0, -1.0)
## 1029 (case 0x405, FUN_00213c80): FUN_0020c588 (64 frames, alpha 1, class, count, colour 8) at a slot's origin, set 0.
const BURST_CMD := [[0x37, 8, 2], [0x38, 64, 14]]   # class, count, point slot (FUN_00215988)
const BURST_TIME := 64.0
const BURST_COLOUR := 8
const RIBBON_SEGS := 15                     # FUN_00215cc0 over the 18 points of FUN_00214c20
## 1018 (case 0x3fa): FUN_0020c588 (8 frames, alpha 1, class 9, 8 a bone, colour 0x80) on the set a1 (0x5a without it).
const SET_SLOTS := 0x58                     # bone sets below are single matrix-array slots
const FOLLOW_SET := 0x5a                    # the array's target = the 1010 point (FUN_0020fe70)
const RIBBON_CMD := [9, 8.0, 1.0, 8, 0x80]
const SLOW := 0.19999999                   # FUN_00103158 (the squared distance) < 0.2: one particle this frame
const ALONG_LO := 0.29999998               # t = (0.4 r + 0.3) - 0.2
const ALONG_SPAN := 0.39999998
const ALONG_OFF := 0.19999999
const FORCE_LO := 0.59999996               # FUN_002071e0: 0.4 r + 0.6
const FORCE_SPAN := 0.39999998
const LIFE_TIME := 0.01                    # flags 0x20: life scale = time x 0.01
const CH_LIFE := 0
const CH_SCALE_X := 1
const CH_SCALE_Y := 2
const CH_TURN := 4
const CH_FRAME := 5
const CH_ALPHA := 6
const CHANNELS_N := 8
const FLIP_RANDOM := 0x8000
const MIX_SPRITES := [0x24, 0x25]
## FUN_00207da0: the streak emitter's classes; FUN_00213868 per 1006 style: class, alpha factor, colour for 0xc1.
const STREAK_CLASSES := [0x12, 0x13, 0x30, 0x31, 0x32]
const STREAK_STYLES := [[0x12, 1.0, 0x80], [0x13, 0.79999995, 0x40], [0x32, 1.0, 0xa0]]
const STREAK_GROW := 0.39999998            # FUN_00208428: the ends move out by 0.4 w
const STREAK_WIDE := 1.4                   # emitter flags bit 0: w x 1.4
const STREAK_BIAS := 0.5                    # FUN_00207f80: the record's +0x28 with +0x1f = 8 (w less it), -0.5 with flags bit 0
const SORT_KEY_MAX := 12.5                 # FUN_0010d868: a packet whose key (depth scale / w) is outside 0 .. 12.5 is not drawn
const SORT_KEY_SCALE := 0.12               # its bucket: min(key x 0.12, 1) x SORT_BUCKETS, truncated
const SORT_BUCKETS := 8168.0               # DAT_004e5334 [B03 0x4e4d34]: 0x1fea / 1 layer - 2 in all twelve save states
const STREAK_FLAG_WIDE := 0x1
## 0x4433a0 entry +0xc per body slot 0..22 (FUN_0020d368): the half width, times 0x439720[fighter id] (FIGHTER_WIDTH).
const BODY_WIDTHS := [0.019999998, 0.019999998, 0.32999995, 0.32999995, 0.19999997, 0.19999997, 0.19999997, 0.15999998,
	0.12799999, 0.09599999, 0.19999997, 0.15999998, 0.12799999, 0.09599999, 0.29999995, 0.29999995, 0.19999997, 0.13999999,
	0.059999995, 0.29999995, 0.19999997, 0.13999999, 0.059999995]
## 0x439720 per fighter id (+0x2320); ids 41 .. 231 hold 0.9.
const FIGHTER_WIDTH := [0.9, 0.95, 0.59999996, 0.59999996, 0.79999995, 0.75, 0.59999996, 0.79999995, 1.0999999, 0.9, 0.95,
	0.59999996, 0.79999995, 0.59999996, 0.95, 0.79999995, 0.84999996, 0.79999995, 1.0999999, 0.79999995, 0.79999995, 0.79999995,
	0.59999996, 0.59999996, 0.95, 0.59999996, 0.75, 0.79999995, 0.84999996, 0.84999996, 0.9, 0.79999995, 1.0, 0.79999995,
	0.59999996, 0.59999996, 0.95, 0.95, 0.95, 0.79999995, 0.59999996]
const FIGHTER_WIDTH_REST := 0.9
const FIGHTER_WIDTH_IDS := 232
const STREAK_MIN := 9.9999994e-08        # FUN_00214228: shorter vectors are not normalised (no quad)
const STREAK_UP := Vector3(0.0, 1.0, 0.0)
const CAMERA_AXIS := Vector3(0.0, 0.0, -1.0)  # FUN_00208428's z through Godot's camera, which looks along -z
## The draw type 9 triangles: Cs As + Cd with As = vertex alpha x texel alpha, the vertex colours the GS's bytes (GsDepth.stored: up to
## 255 / 128, which some fixed colours reach).
const STREAK_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
uniform sampler2D tex : filter_linear;
uniform float bias = 0.0;                  // the streaks' STREAK_BIAS: the depth of w less it (FUN_00113388 with +0x1f)
varying float lost;
varying vec4 tint_w;                      // the vertex colour x its w, and that w (GsDepth.funcs)
varying float over_w;
GS_DEPTH_FUNCS
void vertex() {
	vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	over_w = gs_clip_w(PROJECTION_MATRIX, view);
	tint_w = gs_colour(COLOR) * over_w;
	POSITION = gs_at_depth(PROJECTION_MATRIX, view, bias == 0.0 ? -view.z : gs_biased_w(-view.z, bias));
	lost = gs_lost(PROJECTION_MATRIX, view.xyz, vec2(0.0)) ? 1.0 : 0.0;
}
void fragment() {
	if (lost > 0.0) {
		discard;                                  // a triangle with a vertex off the GS's coordinates
	}
	vec4 t = texture(tex, UV);
	ALBEDO = gs_added(t, tint_w / over_w).rgb;
	ALPHA = 1.0;
}
"""
       # FUN_0020f0a0: ALPHA 0x44 = (Cs - Cd) As + Cd, the others 0x48 = Cs As + Cd
const HALF := 0.5
## The ported classes (array update FUN_0020d8d8): the class table's fields; `fixed` = +0x44's entry of FIXED (0 when absent),
## which only FUN_0020c140's groups use.
const CLASSES := {
	31: {spawn = 0x43da20, emit = 0x43ddc0, rate = 4.0, size = [0.16, 1.0999999, 0.24, 0.0], life = [0.08, 0.13999999],
		channels = 0x43d0a8, force = 0x4394c0, desc = 0x43df40, flags = 0x1001049},
	32: {spawn = 0x43da20, emit = 0x43ddc0, rate = 4.0, size = [0.12, 1.0999999, 0.24, 0.0], life = [0.08, 0.13999999],
		channels = 0x43d0a8, force = 0x4394c0, desc = 0x43e160, flags = 0x1001049},
	33: {spawn = 0x43da20, emit = 0x43ddc0, rate = 4.0, size = [0.16, 1.0999999, 0.32, 0.0], life = [0.08, 0.12],
		channels = 0x43d0a8, force = 0x4394c0, desc = 0x43e100, flags = 0x1001049},
	34: {spawn = 0x43da20, emit = 0x43ddc0, rate = 4.0, size = [0.16, 1.0999999, 0.16, 0.0], life = [0.08, 0.13999999],
		channels = 0x43d130, force = 0x4394c0, desc = 0x43e120, flags = 0x1001049},
	35: {spawn = 0x43da20, emit = 0x43ddc0, rate = 4.0, size = [0.12, 1.0999999, 0.24, 0.0], life = [0.08, 0.13999999],
		channels = 0x43d0a8, force = 0x4394c0, desc = 0x43def0, flags = 0x1001049},
	39: {spawn = 0x43da20, emit = 0x43ddc0, rate = 4.0, size = [0.12, 1.0999999, 0.12, 0.0], life = [0.08, 0.13999999],
		channels = 0x43d0a8, force = 0x4394c0, desc = 0x43df40, flags = 0x1001049},
	40: {spawn = 0x43da20, emit = 0x43ddc0, rate = 4.0, size = [0.08, 1.0999999, 0.12, 0.0], life = [0.08, 0.13999999],
		channels = 0x43d0a8, force = 0x4394c0, desc = 0x43e160, flags = 0x1001049},
	41: {spawn = 0x43da20, emit = 0x43ddc0, rate = 4.0, size = [0.12, 1.0999999, 0.12, 0.0], life = [0.08, 0.13999999],
		channels = 0x43d0a8, force = 0x4394c0, desc = 0x43e100, flags = 0x1001049},
	42: {spawn = 0x43da20, emit = 0x43ddc0, rate = 4.0, size = [0.12, 1.0999999, 0.12, 0.0], life = [0.08, 0.13999999],
		channels = 0x43d130, force = 0x4394c0, desc = 0x43e120, flags = 0x1001049},
	43: {spawn = 0x43da20, emit = 0x43ddc0, rate = 4.0, size = [0.12, 1.0999999, 0.12, 0.0], life = [0.08, 0.13999999],
		channels = 0x43d130, force = 0x4394c0, desc = 0x43def0, flags = 0x1001049},
	44: {spawn = 0x43dce0, emit = 0x43ddb0, rate = 4.0, size = [0.063999996, 1.0, 0.031999998, 0.0], life = [0.08, 0.08],
		channels = 0x43d130, force = 0x4395a0, desc = 0x43e120, flags = 0x1001249},
	45: {spawn = 0x43da20, emit = 0x43ddc0, rate = 4.0, size = [0.12, 1.0999999, 0.24, 0.0], life = [0.06, 0.099999994],
		channels = 0x43d5f8, force = 0x4394c0, desc = 0x43e1a0, flags = 0x3001049},
	46: {spawn = 0x43da20, emit = 0x43ddc0, rate = 4.0, size = [0.099999994, 1.0999999, 0.099999994, 0.0],
		life = [0.06, 0.099999994], channels = 0x43d5f8, force = 0x4394c0, desc = 0x43e1a0, flags = 0x3001049},
	47: {spawn = 0x43da20, emit = 0x43ddc0, rate = 4.0, size = [0.099999994, 1.0999999, 0.099999994, 0.0], life = [0.08, 0.16],
		channels = 0x43d5f8, force = 0x4395c0, desc = 0x43e1a0, flags = 0x3001049},
	0x12: {spawn = 0x43d8e0, emit = 0x43ddc0, rate = 1.0, size = [0.5, 1.0, 0.02, 0.0], life = [0.16, 0.16],
		channels = 0x43d5f8, force = 0x4393e0, desc = 0x43e070, flags = 0x3001025},
	0x13: {spawn = 0x43d8e0, emit = 0x43ddc0, rate = 1.0, size = [0.5, 1.0, 0.02, 0.0], life = [0.32, 0.16],
		channels = 0x43d5f8, force = 0x4393e0, desc = 0x43e080, flags = 0x3001025},
	0x30: {spawn = 0x43d8e0, emit = 0x43ddc0, rate = 1.0, size = [0.5, 1.0, 0.02, 0.0], life = [0.16, 0.16],
		channels = 0x43d680, force = 0x4393e0, desc = 0x43e070, flags = 0x3001025},
	0x31: {spawn = 0x43d8e0, emit = 0x43ddc0, rate = 1.0, size = [0.5, 1.0, 0.02, 0.0], life = [0.32, 0.16],
		channels = 0x43d680, force = 0x4393e0, desc = 0x43e080, flags = 0x3001025},
	0x32: {spawn = 0x43d8e0, emit = 0x43ddc0, rate = 1.0, size = [0.5, 1.0, 0.02, 0.0], life = [0.32, 0.16],
		channels = 0x43d680, force = 0x4393e0, desc = 0x43e090, flags = 0x3001025},
	57: {spawn = 0x43dd60, emit = 0x43ddc0, rate = 4.0, size = [0.02, 1.05, 0.02, 0.0], life = [0.08, 0.08],
		channels = 0x43d5f8, force = 0x439600, desc = 0x43df40, flags = 0x3001049},
	9: {spawn = 0x43d9e0, emit = 0x43ddc0, rate = 3.0, size = [0.079999998, 1.0, 0.079999998, 0.0], life = [0.06, 0.04],
		channels = 0x43d460, force = 0x439400, desc = 0x43dfe0, flags = 0x100c009},
	0x19: {spawn = 0x43dc60, emit = 0x43ddc0, rate = 3.0, size = [0.12, 1.0, 0.12, 0.0], life = [0.12, 0.12],
		channels = 0x43d460, force = 0x439400, desc = 0x43dfe0, flags = 0x100c009},
	0x1a: {spawn = 0x43dc60, emit = 0x43ddc0, rate = 3.0, size = [0.02, 1.0, 0.02, 0.0], life = [0.24, 0.24],
		channels = 0x43d460, force = 0x439400, desc = 0x43dfa0, flags = 0x100c009, fixed = 4},
	0x1b: {spawn = 0x43dca0, emit = 0x43ddc0, rate = 2.0, size = [0.12, 1.0, 0.12, 0.0], life = [0.079999998, 0.31999999],
		channels = 0x43d4e8, force = 0x439400, desc = 0x43dfe0, flags = 0x100c009},
	0x1c: {spawn = 0x43dca0, emit = 0x43ddc0, rate = 3.0, size = [0.04, 1.0, 0.04, 0.0], life = [0.12, 0.12],
		channels = 0x43d460, force = 0x439400, desc = 0x43dfe0, flags = 0x1018009},
	0x3a: {spawn = 0x43dae0, emit = 0x43ddb0, rate = 8.0, size = [0.12, 1.0, 0.12, 0.0], life = [0.24, 0.16],
		channels = 0x43d130, force = 0x4394e0, desc = 0x43dfe0, flags = 0x1008005},
	0x3b: {spawn = 0x43d920, emit = 0x43ddc0, rate = 3.0, size = [0.06, 1.0, 0.06, 0.0], life = [0.079999998, 0.079999998],
		channels = 0x43d460, force = 0x439400, desc = 0x43dfe0, flags = 0x1004049},
	0x18: {spawn = 0x43dc60, emit = 0x43ddc0, rate = 3.0, size = [0.12, 1.0, 0.12, 0.0], life = [0.12, 0.079999998],
		channels = 0x43d460, force = 0x439400, desc = 0x43e0c0, flags = 0x100c009, fixed = 8},
	0x1d: {spawn = 0x43dca0, emit = 0x43ddc0, rate = 3.0, size = [0.04, 1.0, 0.04, 0.0], life = [0.079999998, 0.079999998],
		channels = 0x43d460, force = 0x439400, desc = 0x43e0c0, flags = 0x100c009, fixed = 8},
	23: {spawn = 0x43da20, emit = 0x43ddc0, rate = 1.0, size = [2.5599999, 1.1999999, 0.31999999, 0.0], life = [0.079999998, 0.02],
		channels = 0x43d1b8, force = 0x439480, desc = 0x43e0d0, flags = 0x1001005},
	0x37: {spawn = 0x43da60, emit = 0x43ddc0, rate = 2.0, size = [0.63999999, 1.1999999, 4.7999997, 0.0],
		life = [0.04, 0.31999999], channels = 0x43d708, force = 0x4394a0, desc = 0x43df30, flags = 0x1003009},
	0x38: {spawn = 0x43dd20, emit = 0x43ddc0, rate = 8.0, size = [0.63999999, 1.0, 1.28, 0.0], life = [0.31999999, 0.63999999],
		channels = 0x43d708, force = 0x4395e0, desc = 0x43e160, flags = 0x1001009},
	0x33: {spawn = 0x43da20, emit = 0x43ddc0, rate = 1.0, size = [2.5599999, 1.1999999, 0.31999999, 0.0], life = [0.079999998, 0.02],
		channels = 0x43d1b8, force = 0x439480, desc = 0x43e1c0, flags = 0x1001005},
	0x8: {spawn = 0x43d9a0, emit = 0x43ddb0, rate = 2.0, size = [0.12, 1.0, 0.08, 0.0], life = [0.12, 0.08],
		channels = 0x43d0a8, force = 0x439440, desc = 0x43def0, flags = 0x1001005},
	# the hit sparks' classes (HitSparks through FUN_0020c140) and the stun aura's 0x3d
	0x2: {spawn = 0x43da20, emit = 0x43ddc0, rate = 1.0, size = [0.5, 1.1999999, 0.08, 0.0], life = [0.06999999, 0.03],
		channels = 0x43d0a8, force = 0x439480, desc = 0x43ddf0, flags = 0x1001005},
	0x5: {spawn = 0x43d920, emit = 0x43ddc0, rate = 2.0, size = [0.01, 1.0, 0.03, 0.0], life = [0.16, 0.32],
		channels = 0x43d0a8, force = 0x439400, desc = 0x43de50, flags = 0x1020005},
	0x6: {spawn = 0x43da20, emit = 0x43ddc0, rate = 1.0, size = [2.56, 1.1999999, 0.32, 0.0], life = [0.06, 0.02],
		channels = 0x43d1b8, force = 0x439480, desc = 0x43de60, flags = 0x1001005},
	0x7: {spawn = 0x43d960, emit = 0x43ddb0, rate = 4.0, size = [0.063999996, 1.0, 0.031999998, 0.0],
		life = [0.099999994, 0.099999994], channels = 0x43d130, force = 0x439420, desc = 0x43de70, flags = 0x1001005, fixed = 7},
	0xb: {spawn = 0x43da60, emit = 0x43ddc0, rate = 1.0, size = [1.28, 1.1999999, 0.32, 0.0], life = [0.04, 0.04],
		channels = 0x43d1b8, force = 0x4394a0, desc = 0x43df30, flags = 0x1003005, fixed = 2},
	0xd: {spawn = 0x43dae0, emit = 0x43ddb0, rate = 8.0, size = [0.16, 1.0, 0.04, 0.0], life = [0.24, 0.16],
		channels = 0x43d130, force = 0x4394e0, desc = 0x43dfe0, flags = 0x1400005},
	0x15: {spawn = 0x43dc20, emit = 0x43ddb0, rate = 4.0, size = [0.32, 1.1999999, 0.24, 0.0], life = [0.12, 0.02],
		channels = 0x43d3d8, force = 0x439580, desc = 0x43e0b0, flags = 0x1001005},
	0x16: {spawn = 0x43dc20, emit = 0x43ddb0, rate = 4.0, size = [0.32, 1.1999999, 0.24, 0.0], life = [0.12, 0.02],
		channels = 0x43d3d8, force = 0x439580, desc = 0x43e0a0, flags = 0x1001005},
	0x25: {spawn = 0x43daa0, emit = 0x43ddc0, rate = 1.0, size = [2.8799999, 1.1999999, 0.0, 0.0], life = [0.04, 0.04],
		channels = 0x43d1b8, force = 0x4394a0, desc = 0x43df30, flags = 0x1001005},
	0x26: {spawn = 0x43da60, emit = 0x43ddc0, rate = 1.0, size = [2.8799999, 1.1999999, 0.0, 0.0], life = [0.04, 0.04],
		channels = 0x43d1b8, force = 0x4394a0, desc = 0x43df30, flags = 0x1003005},
	0x34: {spawn = 0x43da20, emit = 0x43ddc0, rate = 1.0, size = [1.92, 1.1999999, 0.32, 0.0], life = [0.06, 0.02],
		channels = 0x43d1b8, force = 0x439480, desc = 0x43e1d0, flags = 0x1001005},
	0x35: {spawn = 0x43d960, emit = 0x43ddb0, rate = 4.0, size = [0.063999996, 1.0, 0.031999998, 0.0], life = [0.099999994, 0.06],
		channels = 0x43d130, force = 0x439420, desc = 0x43e1e0, flags = 0x1001005},
	0x3d: {spawn = 0x43da20, emit = 0x43ddc0, rate = 1.0, size = [0.79999995, 1.1999999, 0.32, 0.0], life = [0.08, 0.02],
		channels = 0x43d790, force = 0x439480, desc = 0x43e260, flags = 0x1001045},
}
## Channel blocks (0x88 bytes): 8 x {bound 0, rate, bound 1} and the wrap (+0x80) / bounce (+0x84) bit masks.
const CHANNELS := {
	0x43d0a8: {wrap = 0x0, bounce = 0x0, ch = [[100.0, -1.0, 0.0], [1.0, 0.0, 0.0], [1.0, 0.0, 0.0], [1.0, 0.0, 0.0],
		[0.0, 0.0, 0.0], [0.0, 0.01, 0.9999], [1.0, 0.0, 0.0], [0.0, 0.0, 0.0]]},
	0x43d130: {wrap = 0x0, bounce = 0x0, ch = [[100.0, -1.0, 0.0], [1.0, 0.0, 0.0], [1.0, 0.0, 0.0], [1.0, 0.0, 0.0],
		[0.0, 0.0, 0.0], [0.0, 0.01, 0.9999], [1.0, -0.01, 0.0], [0.0, 0.0, 0.0]]},
	0x43d5f8: {wrap = 0x20, bounce = 0x0, ch = [[100.0, -1.0, 0.0], [1.0, 0.0, 0.0], [1.0, 0.0, 0.0], [1.0, 0.0, 0.0],
		[0.0, 0.0, 0.0], [0.0, 0.035714284, 0.9999], [4.0, -0.04, 0.0], [0.0, 0.0, 0.0]]},
	0x43d680: {wrap = 0x20, bounce = 0x0, ch = [[100.0, -1.0, 0.0], [1.0, 0.0, 0.0], [1.0, 0.0, 0.0], [1.0, 0.0, 0.0],
		[0.0, 0.0, 0.0], [0.0, 0.035714284, 0.9999], [1.0, -0.01, 0.0], [0.0, 0.0, 0.0]]},
	0x43d460: {wrap = 0x0, bounce = 0x0, ch = [[100.0, -1.0, 0.0], [1.0, 0.0, 0.0], [0.0, 0.01, 1.0], [0.0, 0.01, 1.0],
		[0.0, 0.0, 0.0], [0.0, 0.01, 0.9999], [1.0, 0.0, 0.0], [0.0, 0.0, 0.0]]},
	0x43d4e8: {wrap = 0x0, bounce = 0x0, ch = [[100.0, -1.0, 0.0], [1.0, 0.0, 0.0], [1.0, 0.0, 0.0], [0.0, 0.01, 1.0],
		[0.0, 0.0, 0.0], [0.0, 0.01, 0.9999], [1.0, 0.0, 0.0], [0.0, 0.0, 0.0]]},
	0x43d1b8: {wrap = 0x0, bounce = 0x0, ch = [[100.0, -1.0, 0.0], [0.0, 0.01, 1.0], [0.0, 0.01, 1.0], [0.0, 0.01, 1.0],
		[0.0, 0.0, 0.0], [0.0, 0.01, 0.9999], [1.0, -0.0069999998, 0.29999998], [0.0, 0.0, 0.0]]},
	0x43d708: {wrap = 0x0, bounce = 0x0, ch = [[100.0, -1.0, 0.0], [0.0, 0.01, 1.0], [0.0, 0.01, 1.0], [0.0, 0.0, 1.0],
		[0.0, 0.0, 0.0], [0.0, 0.01, 0.9999], [1.0, -0.01, 0.0], [0.0, 0.0, 0.0]]},
	0x43d3d8: {wrap = 0x0, bounce = 0x0, ch = [[100.0, -1.0, 0.0], [1.0, 0.0029999998, 1.3], [1.0, 0.0029999998, 1.3],
		[1.0, 0.0029999998, 1.3], [0.0, 0.0, 0.0], [0.0, 0.01, 0.9999], [1.0, 0.0, 0.0], [0.0, 0.0, 0.0]]},
	0x43d790: {wrap = 0x0, bounce = 0x40, ch = [[100.0, -1.0, 0.0], [1.0, -0.01, 0.0], [1.0, -0.01, 0.0], [1.0, -0.01, 0.0],
		[0.0, 0.0, 0.0], [0.0, 0.01, 0.9999], [0.0, 0.02, 1.0], [0.0, 0.0, 0.0]]},
}
## Force blocks: [vector (x 0.6 .. 1 a frame), drag (^dt), scale of the zero vector 0x439620].
const FORCES := {
	0x4393e0: [Vector3.ZERO, 1.0, 0.0],
	0x4394c0: [Vector3(0.0, 0.02, 0.0), 0.978, 0.0],
	0x4395a0: [Vector3(0.0, 0.01, 0.0), 0.79999995, 0.0],
	0x4395c0: [Vector3(0.0, 0.01, 0.0), 1.0, 0.0],
	0x439600: [Vector3(0.0, 0.0039999997, 0.0), 1.0, 0.0],
	0x439400: [Vector3(0.0, -0.14999999, 0.0), 0.98499995, 0.0],
	0x4394e0: [Vector3(0.0, -0.099999994, 0.0), 0.94999999, 0.0],
	0x439480: [Vector3.ZERO, 1.0, 0.0],
	0x4394a0: [Vector3.ZERO, 1.0, 0.0],
	0x4395e0: [Vector3(0.0, 0.015, 0.0), 0.97799999, 0.0],
	0x439420: [Vector3(0.0, -0.02, 0.0), 0.9, 0.0],
	0x439440: [Vector3(0.0, 0.01, 0.0), 0.94, 0.0],
	0x439580: [Vector3.ZERO, 1.0, 0.0],
}
## Spawn templates (FUN_0020b308 / FUN_0020b200): [offset r0, r1, cube, cube offset, speed v0, v1].
const SPAWNS := {
	0x43d8e0: [0.0, 0.0, Vector3.ZERO, Vector3.ZERO, 0.0, 0.0],
	0x43da20: [0.063999996, 0.015999999, Vector3(2.0, 2.0, 2.0), Vector3(1.0, 1.0, 1.0), 0.0, 0.0],
	0x43dce0: [0.0, 0.0, Vector3(2.0, 2.0, 2.0), Vector3(1.0, 1.0, 1.0), 0.031999998, 0.031999998],
	0x43dd60: [0.007999999, 0.0039999997, Vector3(2.0, 2.0, 2.0), Vector3(1.0, 1.0, 1.0), 0.0, 0.0],
	0x43d9e0: [2.5599999, 2.5599999, Vector3(0.0079999994, 1.0, 0.0079999994), Vector3(0.0039999997, 0.0, 0.0039999997),
		0.0029999998, 0.0029999998],
	0x43dc60: [2.5599999, 2.5599999, Vector3(2.0, 2.0, 2.0), Vector3(1.0, 1.0, 1.0), 0.0029999998, 0.0029999998],
	0x43dca0: [0.16, 0.079999998, Vector3(2.0, 2.0, 2.0), Vector3(1.0, 1.0, 1.0), 0.0029999998, 0.0029999998],
	0x43dae0: [0.095999993, 0.047999997, Vector3(0.19999999, 0.19999999, 0.19999999), Vector3(0.099999994, 0.099999994,
		0.099999994), 0.19999999, 0.099999994],
	0x43d920: [0.095999993, 0.047999997, Vector3(1.1999999, 1.1999999, 1.1999999), Vector3(0.59999996, 0.59999996,
		0.59999996), 0.047999997, 0.095999993],
	0x43da60: [0.0, 0.0, Vector3(2.0, 2.0, 2.0), Vector3(1.0, 1.0, 1.0), 1.0, 0.0],
	0x43dd20: [0.031999998, 0.015999999, Vector3(2.0, 2.0, 2.0), Vector3(1.0, 1.0, 1.0), 0.031999998, 0.015999999],
	0x43d960: [0.031999998, 0.015999999, Vector3(2.0, 2.0, 2.0), Vector3(1.0, 1.0, 1.0), 0.12799999, 0.063999996],
	0x43d9a0: [0.16, 0.079999998, Vector3(0.12, 0.12, 0.12), Vector3(0.059999999, 0.059999999, 0.059999999), 0.023999998, 0.031999998],
	0x43daa0: [0.0, 0.0, Vector3.ZERO, Vector3.ZERO, -0.14999999, 0.0],
	0x43dc20: [0.063999996, 0.015999999, Vector3(2.0, 2.0, 2.0), Vector3(1.0, 1.0, 1.0), 0.0029999998, 0.0029999998],
}
## Emission channels (+0x04, copied to group +0x40, init 0x20e7a0): [value, rate, bound 1].
const EMITS := {
	0x43ddb0: [1.0, -0.19999999, 0.39999998],
	0x43ddc0: [1.0, 0.0, 1.0],
}
## Sprite descriptors (0x43ddd0 + 16 i): sprite id of a2/0000, the UV table's grid (0x43ab20 8 x 8, 0x43a720 4 x 4,
## 0x43a620 2 x 2, 0x43c820 8 x 4, 0x43bc20 4 x 2), flags +0xe, variants (+6 of them, 16 bytes each: +0xa first cell, +0xc cells).
const DESCS := {
	0x43def0: {sprite = 36, grid = Vector2(8, 4), flips = 0x0, variants = [[0, 32]]},
	0x43e070: {sprite = 33, grid = Vector2(4, 4), flips = 0x0, variants = [[0, 16]]},
	0x43e080: {sprite = 34, grid = Vector2(4, 4), flips = 0x0, variants = [[0, 16]]},
	0x43e090: {sprite = 35, grid = Vector2(4, 4), flips = 0x0, variants = [[0, 16]]},
	0x43df40: {sprite = 26, grid = Vector2(8, 8), flips = 0x8003, variants = [[0, 8], [8, 8], [16, 8], [24, 16], [40, 16],
		[56, 8]]},
	0x43e100: {sprite = 26, grid = Vector2(4, 4), flips = 0x0, variants = [[0, 8], [8, 8]]},
	0x43e120: {sprite = 27, grid = Vector2(2, 2), flips = 0x0, variants = [[0, 1], [1, 1], [2, 1], [3, 1]]},
	0x43e160: {sprite = 27, grid = Vector2(4, 4), flips = 0x0, variants = [[0, 4], [4, 4], [8, 4], [12, 4]]},
	0x43e1a0: {sprite = 28, grid = Vector2(4, 4), flips = 0x0, variants = [[0, 16]]},
	0x43dfe0: {sprite = 30, grid = Vector2(1, 1), flips = 0x0, variants = [[0, 1]]},   # 0x43a560: the whole texture
	0x43dfa0: {sprite = 0, grid = Vector2(1, 1), flips = 0x0, variants = [[0, 1]]},    # id 0: no sprite of the pack
	0x43e0c0: {sprite = 29, grid = Vector2(2, 1), flips = 0x0, variants = [[0, 1]]},   # 0x43a5a0: the left half
	0x43e0d0: {sprite = 31, grid = Vector2(1, 1), flips = 0x4000, variants = [[0, 1]]},  # flags 0x4000: draw type 22
	0x43df30: {sprite = 7, grid = Vector2(1, 1), flips = 0x0, variants = [[0, 1]]},
	# the hit sparks' (0x43bc20: a 4 x 2 sheet)
	0x43ddf0: {sprite = 2, grid = Vector2(4, 2), flips = 0x0, variants = [[0, 8]]},
	0x43de50: {sprite = 8, grid = Vector2(1, 1), flips = 0x0, variants = [[0, 1]]},
	0x43de60: {sprite = 9, grid = Vector2(1, 1), flips = 0x4000, variants = [[0, 1]]},
	0x43de70: {sprite = 10, grid = Vector2(4, 2), flips = 0x8003, variants = [[0, 1], [1, 1], [2, 1], [3, 1], [4, 1], [5, 1],
		[6, 1], [7, 1]]},
	0x43e0a0: {sprite = 5, grid = Vector2(4, 2), flips = 0x0, variants = [[0, 8]]},
	0x43e0b0: {sprite = 4, grid = Vector2(4, 2), flips = 0x0, variants = [[0, 8]]},
	0x43e1c0: {sprite = 11, grid = Vector2(1, 1), flips = 0x4000, variants = [[0, 1]]},
	0x43e1d0: {sprite = 12, grid = Vector2(1, 1), flips = 0x4000, variants = [[0, 1]]},
	0x43e1e0: {sprite = 13, grid = Vector2(4, 2), flips = 0x8003, variants = [[0, 1], [1, 1], [2, 1], [3, 1], [4, 1], [5, 1],
		[6, 1], [7, 1]]},
	0x43e260: {sprite = 32, grid = Vector2(1, 1), flips = 0x0, variants = [[0, 1]]},
}
## 0x4433a0 per body slot 0..22 (FUN_0020d368): the vector pair the particles spawn between.
const BODY_VECTORS := [
	[Vector3(0.009999999, 0.0, 0.0), Vector3(-0.009999999, 0.0, 0.0)],
	[Vector3(0.009999999, 0.0, 0.0), Vector3(-0.009999999, 0.0, 0.0)],
	[Vector3(0.43999997, 0.0, 0.0), Vector3(0.0, 0.0, 0.0)],
	[Vector3(0.29999995, 0.0, 0.0), Vector3(-0.23999998, 0.0, 0.0)],
	[Vector3(0.19999997, 0.0, 0.0), Vector3(0.0, 0.0, 0.0)],
	[Vector3(0.0, 0.0, 0.21999998), Vector3(0.0, 0.0, -0.039999995)],
	[Vector3(0.25599998, 0.0, 0.0), Vector3(0.0, 0.0, 0.0)],
	[Vector3(-0.12799999, 0.0, 0.0), Vector3(0.35999995, 0.0, 0.0)],
	[Vector3(-0.063999996, 0.0, 0.0), Vector3(0.25599998, 0.0, 0.0)],
	[Vector3(-0.063999996, 0.0, 0.0), Vector3(0.15999998, 0.0, 0.0)],
	[Vector3(0.25599998, 0.0, 0.0), Vector3(0.0, 0.0, 0.0)],
	[Vector3(-0.12799999, 0.0, 0.0), Vector3(0.35999995, 0.0, 0.0)],
	[Vector3(-0.063999996, 0.0, 0.0), Vector3(0.25599998, 0.0, 0.0)],
	[Vector3(-0.063999996, 0.0, 0.0), Vector3(0.15999998, 0.0, 0.0)],
	[Vector3(0.0, 0.0, 0.0), Vector3(0.29999995, 0.0, 0.0)],
	[Vector3(-0.15999998, 0.0, 0.0), Vector3(0.6399999, 0.0, 0.0)],
	[Vector3(-0.15999998, 0.0, 0.0), Vector3(0.51199996, 0.0, 0.0)],
	[Vector3(0.019999998, 0.15999998, 0.0), Vector3(0.039999995, -0.31999996, 0.0)],
	[Vector3(0.12799999, 0.0, 0.0), Vector3(-0.12799999, 0.0, 0.0)],
	[Vector3(-0.15999998, 0.0, 0.0), Vector3(0.6399999, 0.0, 0.0)],
	[Vector3(-0.15999998, 0.0, 0.0), Vector3(0.51199996, 0.0, 0.0)],
	[Vector3(0.019999998, 0.15999998, 0.0), Vector3(0.039999995, -0.31999996, 0.0)],
	[Vector3(0.12799999, 0.0, 0.0), Vector3(-0.12799999, 0.0, 0.0)],
]

var groups: Array = []                    # live Group, in creation order
var last_point := LastPoint.new()         # DAT_0043f7f4: one for both sides (`join`)
var follow: Follow:                       # .. its last 1010 point (FUN_0020fe60)
	get:
		return last_point.follow
	set(f):
		last_point.follow = f
var points: Array[WeakRef] = []           # this side's 1010 tasks: each runs while something holds its point (start_follow)
var rng: GameRng                          # taus88: every draw of the sprite system (A10 0x205130 .. 0x214bd0) [C call sites]
## FUN_001bfda8 (old head, new head) -> StagePush.bounce's [-1] / [0] / [1, hit point, reflected step]; unset: [-1].
var floor_hit := Callable()
static var _disc_points := PackedVector3Array()   # 0x528a48 (FUN_0020ca90): the disc emitter's 16 points, made once


## One particle (0x1a0 bytes): the head of its position ring, velocity +0x160, channels +0x14 (value, rate) x 8.
class Particle:
	extends RefCounted
	var pos := Vector3.ZERO
	var ring := PackedVector3Array()        # +0x60: the last 16 positions (ribbons; the others keep only the head)
	var vel := Vector3.ZERO
	var ch := PackedFloat32Array()
	var slot := 0                           # +0x12
	var half := 0.0                         # +0x180 / +0x184
	var depth := 1.0                        # +0x18c
	var born := true                        # +0x10: the emitter has not set its sprite up yet
	var variant := 0                        # +0x198
	var flip := 0                           # sprite +0x4d
	var spikes := PackedVector3Array()      # bursts: the 16 directions (w in `spike_w`)
	var spike_w := PackedFloat32Array()
	var a := Vector3.ZERO                   # streaks: P1 = M v1, P0 = M v0 this frame, the half width (FUN_002080f8)
	var b := Vector3.ZERO
	var width := 0.0
	var bounces := 0.0                      # +0x194: floor bounces left (1 with array flags 0x20000)


## The three tasks of one FUN_0020c588 call.
class Group:
	extends RefCounted
	var cls := 0
	var flags := 0
	var slots: Array = []                   # the bone set's iterator (+0x9c)
	var next := 0
	var time := 1.0                         # +0xf8
	var emit := Vector2(1.0, 0.0)           # +0xf0 / +0xf4
	var emitted := 0                        # +0xfc
	var limit := 0                          # +0x100: the pool's size
	var colour := Color(1, 1, 1, 1)         # the emitter's colour block (+0x80)
	var particles: Array = []               # newest first
	var emitting := true
	var streak := false                     # emitter FUN_00207da0
	var streak_scale := 1.0                 # its +0xfc (x 1.4 with its flags bit 0)
	var streak_bias := STREAK_BIAS          # the record's +0x28 (-STREAK_BIAS with the emitter's flags bit 0)
	var ribbon := false                     # emitter FUN_00208c50
	var quad := false                       # emitter FUN_0020f648
	var burst := false                      # emitter FUN_00208650
	var disc := false                       # emitter FUN_0020cab8 (FUN_0020c140's class 0xb)
	var annulus := false                    # emitter FUN_00207840 (FUN_0020c140's class 0x25)
	var ringed := false                     # a ringed emitter: the particles keep their ring
	var mirror := false                     # descriptor flags 0x4000: draw type 22
	var source: Follow                      # the group's point source (+0xb0, FUN_002095b0), frozen
	var weights := 0                        # its +0xa8: the B-spline table
	var head := 0                           # the array's ring head (+0x14)
	var target: Follow                      # the array's target (+0x24)
	var dir := Vector3.ZERO                 # +0xe0: the spawn direction's bias (FUN_0020c140)
	var angles := Vector3.ZERO              # the annulus emitter's +0xa0: the direction's pitch / yaw (FUN_002148e8)
	var size_scale := 1.0                   # FUN_0020af00's scale of the size callback's terms
	var mesh: MultiMeshInstance3D
	var quads: MeshInstance3D               # the streaks' and ribbons' draw type 9 triangles


## A 1010 task (FUN_0020fce0, 0x380 bytes): its point (+0x50) = the slot's origin or M v0, followed every frame (+0xb4) or
## taken on the command's frame.
class Follow:
	extends RefCounted
	var slot := 0
	var vec: Variant = null                 # null: the matrix's translation (callback 0x20a3f0), else M vec (FUN_0020a430)
	var live := false
	var point := Vector3.ZERO
	var ready := false


## DAT_0043f7f4 [B03 0x43f1f4]: the last 1010 point of either fighter.
class LastPoint:
	extends RefCounted
	var follow: Follow


func _init(seed_value := 0) -> void:
	rng = GameRng.seeded(seed_value)


## Take the last 1010 point of `other` for one's own from now on: the game keeps one for both fighters.
func join(other: FighterSprites) -> void:
	last_point = other.last_point


## The host's generator from now on (the game's one state of each generator).
func share(shared: GameRng) -> void:
	rng = shared


## The disc list of the boot (a global made once, on a generator of its own seeded with DISC_SEED: the boot's seed is the
## machine's counters, so no draw of a bout depends on it).
static func disc_points() -> PackedVector3Array:
	if _disc_points.is_empty():
		_disc_points = make_disc_points(GameRng.seeded(DISC_SEED & 0xfff))
	return _disc_points


## FUN_0020ca90 (B03 FUN_0020c5a8, at the boot) -> FUN_0020be10: (0, 1, 0) turned about z by k / 16 turn (FUN_00214338),
## x (0.3 + 0.7 r), r taus88's.
static func make_disc_points(r: GameRng) -> PackedVector3Array:
	var out := PackedVector3Array()
	for k in DISC_POINTS:
		var q := StageAnim.euler(0.0, 0.0, float(k) / DISC_POINTS) * Vector3.UP
		out.append(q * (float(DISC_RADIUS[0]) + float(DISC_RADIUS[1]) * r.taus_float()))
	return out


## FUN_002076b8 for the codes 0..0xff with the defaults 0x43f5d0, then FUN_0011aed0 (rgb clamped to 0..1, alpha 0..2).
static func colour_of(code: int, fighter_id: int) -> Color:
	var h: float = HSV_DEFAULT[0]
	var s: float = HSV_DEFAULT[1]
	if code >= WHITE_FIRST and code <= COLOUR_KIND:
		s = 0.0
	elif code == HUE_OWN:
		h = WeaponTrail.HUES[fighter_id] if fighter_id >= 0 and fighter_id < WeaponTrail.HUES.size() else 0.0
	elif code < WHITE_FIRST:
		h = code * HUE_STEP
	var c := WeaponTrail.hsv(h, s, HSV_DEFAULT[2], HSV_DEFAULT[3])
	return Color(minf(c.r, 1.0), minf(c.g, 1.0), minf(c.b, 1.0), c.a)


## FUN_0020b388: one step of a channel (value, rate) in [min, max] of the bounds; returns (value, rate).
static func channel_step(v: float, r: float, b0: float, b1: float, wrap: bool, bounce: bool, dt: float) -> Vector2:
	var d := r * dt
	if d == 0.0:
		return Vector2(v, r)
	var lo := minf(b0, b1)
	var hi := maxf(b0, b1)
	var x := v + d
	if bounce:
		if x <= lo:
			x = lo + (lo - x)
			r = -r
		if x >= hi:
			x = hi - (x - hi)
			r = -r
	elif wrap:
		if x <= lo:
			x = hi - (lo - x)
		if x >= hi:
			x = lo + (x - hi)
	else:
		if x <= lo:
			x = lo
			r = 0.0
		if x >= hi:
			x = hi
			r = 0.0
	return Vector2(x, r)


## Whether 1020 kind `kind` runs here (a ported class).
static func ported(kind: int) -> bool:
	return kind >= 0 and kind < KINDS and CLASSES.has(int(KIND_CLASS[kind]))


## FUN_002139e8 + FUN_0020c588: a group of `kind` on the bone slots `slots` (FighterFx.set_slots), `time` frames (< 0: to
## the motion's end, `times` = (frame, length, -) of the running channel), particle count scale `scale`, colour code
## `colour`, extra flags.  Returns the group or null (not ported).
func start(kind: int, scale: float, time: int, slots: Array, colour: int, flags: int, times: Vector3,
		fighter_id: int) -> Group:
	if not ported(kind):
		return null
	var t := times.y - times.x if time < 0 else float(time)
	if colour == COLOUR_KIND:
		colour = KIND_COLOUR[kind]
	return start_class(int(KIND_CLASS[kind]), t if t > 0.0 else 1.0, KIND_SIZE[kind],
			maxi(COUNT_MIN, int(KIND_COUNT[kind] * scale)), slots, colour, flags, fighter_id)


## FUN_00213868 (1006): one streak a bone of the set, `time` frames, `style` 0 / 1 / 2 (classes 0x12 / 0x13 / 0x32), colour
## code (0xc1 = the style's), the emitter's flags (bit 0: x 1.4) and width scale.  Returns the group or null.
func start_streaks(style: int, time: int, slots: Array, colour: int, flags: int, scale: float, fighter_id: int) -> Group:
	if style < 0 or style >= STREAK_STYLES.size() or time <= 0:   # time <= 0: the life scale would be 0 (not in the game)
		return null
	var st: Array = STREAK_STYLES[style]
	if colour == COLOUR_KIND:
		colour = st[2]
	var g := start_class(st[0], float(time), st[1], 1, slots, colour, 0, fighter_id)
	if g:
		g.streak_scale = scale * (STREAK_WIDE if flags & STREAK_FLAG_WIDE else 1.0)
		g.streak_bias = -STREAK_BIAS if flags & STREAK_FLAG_WIDE else STREAK_BIAS
	return g


## FUN_0020c588: a group of class `cls` (duration `time`, colour alpha x `alpha`, `count` particles a bone) on the bone slots
## `slots`, colour code `colour`, extra flags.  Null when the class or a flag is not ported.
func start_class(cls: int, time: float, alpha: float, count: int, slots: Array, colour: int, flags: int,
		fighter_id: int) -> Group:
	if not CLASSES.has(cls) or slots.is_empty():
		return null
	var cl: Dictionary = CLASSES[cls]
	var g := Group.new()
	g.cls = cls
	g.flags = flags | int(cl.flags)
	g.ribbon = cls in RIBBON_CLASSES
	g.quad = cls in QUAD_CLASSES
	g.burst = cls in BURST_CLASSES
	g.ringed = g.ribbon or g.quad or g.burst
	g.mirror = int(DESCS[int(cl.desc)].flips) & DESC_MIRROR != 0
	if g.flags & ~(PORTED_FLAGS | (RIBBON_FLAGS if g.ringed else 0)):
		return null
	g.weights = RIBBON_WEIGHTS.get(cls, 0)
	g.time = time
	g.limit = count * slots.size()
	g.slots = slots.duplicate()
	var em: Array = EMITS[int(cl.emit)]
	g.emit = Vector2(em[0], em[1])
	g.colour = colour_of(colour, fighter_id)
	g.colour.a *= alpha
	g.streak = cls in STREAK_CLASSES
	groups.append(g)
	return g


## FUN_00210530 (B03; the stun aura's handles): the group let go: its array's hold (0x80000 on the task's +0x70) and the
## group's endless bit (0x100 of +0x98) cleared, so it runs out its count or time and its particles their lives.
static func release(g: Group) -> void:
	if g:
		g.flags &= ~(F_ETERNAL | F_ENDLESS)


## FUN_0020c588 on set 0x5a (1005, 1018): one empty bone (count 1) whose array follows the last 1010 point (FUN_0020fe70), this
## one also after the next 1010 (without a point the game reads past its vector table: no group here).  Returns the group or null.
func start_following(cls: int, time: float, alpha: float, count: int, colour: int, flags: int, fighter_id: int) -> Group:
	if follow == null:
		return null
	var g := start_class(cls, time, alpha, count, [-1], colour, flags, fighter_id)
	if g:
		g.target = follow
	return g


## 1018 (case 0x3fa): FUN_0020c588 of class 9 on the bone slots `slots`, or with `slots` empty on set 0x5a (`start_following`).
## Returns the group or null.
func start_ribbons(slots: Array, fighter_id: int) -> Group:
	if slots.is_empty():
		return start_following(RIBBON_CMD[0], RIBBON_CMD[1], RIBBON_CMD[2], RIBBON_CMD[3], RIBBON_CMD[4], 0, fighter_id)
	return start_class(RIBBON_CMD[0], RIBBON_CMD[1], RIBBON_CMD[2], RIBBON_CMD[3], slots, RIBBON_CMD[4], 0, fighter_id)


## FUN_00212088 (1016's and 1018's flash): FUN_0020c140 of FLASH_CLASSES[kind] (one particle, time 1, the class's fixed white) at
## the 1010 point for set 0x5a (only when there is one), else at the origin of slot `set` (FUN_00215988, sets 1 .. 0x57) taken on
## the command's frame.  Returns the group or null.
func start_flash(set: int, kind := 0) -> Group:
	if kind < 0 or kind >= FLASH_CLASSES.size():
		return null
	if set == FOLLOW_SET and follow == null:
		return null
	if set != FOLLOW_SET and (set <= 0 or set >= SET_SLOTS):
		return null                              # FUN_00215988's floor point (0) and the table sets: not ported
	return start_burst(FLASH_CLASSES[kind], 1.0, 1.0, 1, -1, Vector3.ZERO, null if set == FOLLOW_SET else _frozen(set))


## FUN_0020c140 (B03 FUN_0020bc58): `count` particles of class `cls` without a bone set (time `time`, the size callback's four
## terms x `scale`), colour the fixed entry `colour` (< 0: the class's +0x44; no HSV, no alpha scale), the spawn direction's
## bias `dir`, at `point`: a Vector3, a point source (Follow) or null (the array's target is the 1010 point; none without one),
## extra flags.  The emitter by class (BURST_EMITTERS; the annulus keeps the direction's pitch / yaw, FUN_002148e8).  The
## fighter argument only picks the parent effect group (every hit spark: 0, the shared group 2).  Returns the group or null
## (the class or a flag not ported, the streak emitter without bones).
func start_burst(cls: int, time: float, scale: float, count: int, colour: int, dir: Vector3, point: Variant,
		flags := 0) -> Group:
	if not CLASSES.has(cls) or count <= 0 or colour >= FIXED.size():
		return null
	var cl: Dictionary = CLASSES[cls]
	var em: int = BURST_EMITTERS.get(cls, Emitter.DEFAULT)
	if em == Emitter.STREAK or (point == null and follow == null):
		return null
	var g := Group.new()
	g.cls = cls
	g.flags = flags | int(cl.flags)
	g.ribbon = em == Emitter.RIBBON
	g.quad = em == Emitter.QUAD
	g.burst = em == Emitter.BURST
	g.disc = em == Emitter.DISC
	g.annulus = em == Emitter.ANNULUS
	g.ringed = em != Emitter.DEFAULT
	g.mirror = int(DESCS[int(cl.desc)].flips) & DESC_MIRROR != 0
	if g.flags & ~(PORTED_FLAGS | (RIBBON_FLAGS if g.ringed else 0)):
		return null
	g.weights = BURST_RIBBON_WEIGHTS if g.ribbon else 0
	g.time = time
	g.limit = count
	g.slots = [-1]
	var em_ch: Array = EMITS[int(cl.emit)]
	g.emit = Vector2(em_ch[0], em_ch[1])
	g.colour = FIXED[colour if colour >= 0 else int(cl.get("fixed", 0))]
	g.size_scale = scale
	g.dir = dir
	if g.annulus:
		g.angles = Vector3(-VuTrig.atan_t(dir.y, sqrt(dir.x * dir.x + dir.z * dir.z)), VuTrig.atan_t(dir.x, dir.z), 0.0)
	if point == null:
		g.target = follow
	elif point is Follow:
		g.source = point
	else:
		g.source = Follow.new()
		g.source.point = point
		g.source.ready = true
	groups.append(g)
	return g


## FUN_00213c80 (1029): the bursts of class 0x37 at slot 2's origin and the default-emitter class 0x38 at slot 14's (taken on
## the command's frame), 64 frames, colour 8, set 0.  Returns the groups.
func start_bursts(fighter_id: int) -> Array:
	var out: Array = []
	for b: Array in BURST_CMD:
		var g := start_class(b[0], BURST_TIME, 1.0, b[1], [0], BURST_COLOUR, 0, fighter_id)
		if g:
			g.source = _frozen(b[2])
			out.append(g)
	return out


## A point source on a slot's origin, taken once (FUN_00215988 into FUN_002095b0, callback 0x2097e0: the point as is).
static func _frozen(slot: int) -> Follow:
	var f := Follow.new()
	f.slot = slot
	return f


## FUN_0020fce0 (1010): the follow point on matrix slot `slot` (`vec` null: its origin, else M vec), every frame when `live`.
## Its task runs on as long as an array or an effect light uses the point (its count +0x60 [B03 FUN_0020f988]), also after
## the next 1010, and ends once nothing does and it is not the last one (FUN_0020ff10 [B03 FUN_0020fa28]): `points` holds it
## weakly.  Regression: only the last point and the arrays' ran, and an effect light stood still from the next 1010 on.
func start_follow(slot: int, vec: Variant, live: bool) -> Follow:
	var f := Follow.new()
	f.slot = slot
	f.vec = vec
	f.live = live
	follow = f
	points.append(weakref(f))
	return f


## FUN_0020fe98 (by FUN_0020ff10 every frame when live; once at the start otherwise, on the matrices of the command's frame).
static func follow_step(f: Follow, now: Callable, last: Callable) -> void:
	if f.ready and not f.live:
		return
	var m: Transform3D = now.call(f.slot) if f.live else last.call(f.slot)
	f.point = m.origin if f.vec == null else m * (f.vec as Vector3)
	f.ready = true


## 0x439720[fighter id]: the body slots' streak width factor.
static func fighter_width(fighter_id: int) -> float:
	if fighter_id >= 0 and fighter_id < FIGHTER_WIDTH.size():
		return FIGHTER_WIDTH[fighter_id]
	return FIGHTER_WIDTH_REST if fighter_id >= 0 and fighter_id < FIGHTER_WIDTH_IDS else 0.0


## One frame of this side's points: the 1010 tasks and the arrays' own (`_frozen`), which run before the sprite tasks [L].  A
## host with two sides runs it for both before their `step` (which runs it too): a side's array may use the other's point.
func step_points(now: Callable, last: Callable) -> void:
	points = points.filter(func(w: WeakRef) -> bool: return w.get_ref() != null)
	for w in points:
		follow_step(w.get_ref(), now, last)
	for g: Group in groups:
		if g.source:
			follow_step(g.source, now, last)


## One frame of every group, the ones made since the last step too: a new task runs in the pass that makes it (the captures show a
## group that has not run only when read in the middle of a frame [C capture]).  Its array moves the particles (FUN_0020d8d8), the
## group spawns (FUN_0020e7d8), the emitter sets the new ones' sprites up (FUN_0020f1e8; streaks FUN_002080f8 also place the older
## ones), in this order: a newborn particle's channels stand at their start [C capture].  `now(slot)` / `last(slot)` = this and
## last frame's world matrix of a matrix-array slot, `ground(x, z) -> Vector2(height (< 0: none), class)`, `vectors(slot) ->
## [matrix slot, v0, v1, half width]` the bone's vector pair.
func step(now: Callable, last: Callable, ground: Callable, vectors: Callable) -> void:
	step_points(now, last)
	var keep: Array = []
	for g: Group in groups:
		_move(g, now, vectors)
		if g.emitting:
			_emit(g, now, last, ground, vectors)
		for p: Particle in g.particles:
			if p.born:
				_sprite_init(g, p)
			elif g.streak:
				_streak(g, p, now, vectors)
		if g.emitting or not g.particles.is_empty():
			keep.append(g)
		else:
			if g.mesh:
				g.mesh.queue_free()
				g.mesh = null
			if g.quads:
				g.quads.queue_free()
				g.quads = null
	groups = keep


## FUN_0020d8d8: the ring's head steps down, then the channels, the position and velocity of each particle.
func _move(g: Group, now: Callable, vectors: Callable) -> void:
	var cl: Dictionary = CLASSES[g.cls]
	var fo: Array = FORCES[int(cl.force)]
	var force: Vector3 = (fo[0] as Vector3) * (rng.taus_float() * FORCE_SPAN + FORCE_LO)
	var drag := pow(float(fo[1]), TICK)
	var old := g.head
	var new := (old - 1) & (RING - 1)
	if g.flags & F_HOLD and new == 0:
		g.flags |= F_STILL
	else:
		g.head = new
	var keep: Array = []
	var hold := ETERNAL_HOLD if g.flags & F_ETERNAL else 0
	for p: Particle in g.particles:
		p.born = false
		if not _channels(p, CHANNELS[int(cl.channels)], hold):
			continue
		if g.ringed:
			if not _ring_step(g, p, old, new, force, drag, now, vectors):
				continue
		else:
			p.pos += (p.vel + force) * TICK
			p.vel *= drag
		keep.append(p)
	g.particles = keep


## FUN_0020d8d8 for a ringed particle: ring[new] from ring[old], the jitter of ring[old], and with flags 0x20000 the floor
## bounce of the step old -> new (FUN_001bfda8 = `floor_hit`): a hit puts the new head at the hit point + the reflected step,
## which becomes the velocity (no drag that frame); a hit, or no collision table, costs a bounce, and with none left the
## particle dies.  Returns false for a dead particle.
func _ring_step(g: Group, p: Particle, old: int, new: int, force: Vector3, drag: float, now: Callable,
		vectors: Callable) -> bool:
	var prev := p.ring[old]
	if g.flags & F_FOLLOW:
		var pt := prev
		if g.target:
			pt = g.target.point
		else:
			var vv: Array = vectors.call(p.slot)
			if not vv.is_empty():
				var m: Transform3D = now.call(int(vv[0]))
				pt = (m * (vv[2] as Vector3)).lerp(m * (vv[1] as Vector3), p.ch[2 * CH_ALONG])
		p.ring[new] = prev.lerp(pt, p.ch[2 * CH_FOLLOW])
		if g.flags & F_JITTER:
			_jitter(p, old, JITTER)
		elif g.flags & F_JITTER_FINE:
			_jitter(p, old, JITTER_FINE)
	else:
		var v := Vector3.ZERO if g.flags & F_STILL else p.vel
		p.ring[new] = prev + (v + force) * TICK
		if g.flags & F_JITTER:
			_jitter(p, old, JITTER)
		var hit: Array = [0]
		if g.flags & F_BOUNCE:
			hit = floor_hit.call(p.ring[old], p.ring[new]) if floor_hit.is_valid() else [-1]
		if int(hit[0]) == 0:
			p.vel *= drag
		else:
			if int(hit[0]) == 1:
				p.vel = hit[2]
				p.ring[new] = (hit[1] as Vector3) + p.vel
			if p.bounces <= 0.0:
				return false
			p.bounces -= 1.0
	p.pos = p.ring[new]
	return true


## The jitter of ring[old]: r x span - half per axis.
func _jitter(p: Particle, old: int, jit: Array) -> void:
	var q := p.ring[old]
	for k in 3:
		q[k] += rng.taus_float() * float(jit[0]) - float(jit[1])
	p.ring[old] = q


## FUN_002094c8 / FUN_00208fe0 [B03]: the 8 channels but those of the bits of `hold`; false once channel 0 (the life) is down
## to 0 (never while it is held).
func _channels(p: Particle, blk: Dictionary, hold := 0) -> bool:
	var alive := true
	for k in CHANNELS_N:
		if (hold >> k) & 1:
			continue
		var b: Array = blk.ch[k]
		var r := channel_step(p.ch[2 * k], p.ch[2 * k + 1], b[0], b[2], (int(blk.wrap) >> k) & 1 != 0,
				(int(blk.bounce) >> k) & 1 != 0, TICK)
		p.ch[2 * k] = r.x
		p.ch[2 * k + 1] = r.y
		if k == CH_LIFE and r.x <= 0.0:
			alive = false
	return alive


## FUN_0020e7d8: spawning, the emission channel, the time.
func _emit(g: Group, now: Callable, last: Callable, ground: Callable, vectors: Callable) -> void:
	var cl: Dictionary = CLASSES[g.cls]
	if g.flags & F_EMIT:
		_spawn(g, int(float(cl.rate) * g.emit.x), now, last, ground, vectors)
	var em: Array = EMITS[int(cl.emit)]
	var e := channel_step(g.emit.x, g.emit.y, em[0], em[2], false, false, 1.0 / TICK)
	g.emit = e
	if g.flags & F_ENDLESS:                        # the limits off: the time stays (FUN_00210530 releases it)
		pass
	elif g.flags & F_COUNTED:
		if g.emitted >= g.limit:
			g.time = 0.0
	elif g.flags & F_TIMED:
		g.time -= 1.0
	if g.time <= 0.0:
		g.emitting = false


## FUN_0020e978: up to n particles along the bones' movement since last frame.
func _spawn(g: Group, n: int, now: Callable, last: Callable, ground: Callable, vectors: Callable) -> void:
	var cl: Dictionary = CLASSES[g.cls]
	var blk: Dictionary = CHANNELS[int(cl.channels)]
	var sp: Array = SPAWNS[int(cl.spawn)]
	var size: Array = cl.size
	n = maxi(n, 1)
	var inv := 1.0 / n
	var along := inv * HALF
	var made := 0
	for i in n:
		var s: float = g.time * LIFE_TIME if g.flags & F_LIFE_TIME else float(cl.life[0]) + float(cl.life[1]) * rng.taus_float()
		if g.particles.size() >= g.limit:
			break
		var p := Particle.new()
		p.ch.resize(2 * CHANNELS_N)
		for k in CHANNELS_N:                       # FUN_00209438
			var b: Array = blk.ch[k]
			p.ch[2 * k] = b[0]
			var keep_rate := k == CH_FRAME and ((int(blk.wrap) | int(blk.bounce)) >> k) & 1 != 0
			p.ch[2 * k + 1] = float(b[1]) if keep_rate else float(b[1]) / s
		if g.flags & F_PHASE:
			p.ch[2 * CH_TURN] += rng.taus_float()
		p.slot = int(g.slots[g.next % g.slots.size()])
		g.next = (g.next + 1) % g.slots.size()
		var slow := false
		if g.target:
			p.pos = g.target.point if g.flags & (F_BONES | F_FOLLOW) or not g.target.live else Vector3.ZERO
		elif g.source and not g.flags & (F_BONES | F_FOLLOW):
			p.pos = g.source.point
		elif g.flags & (F_BONES | F_FOLLOW):
			var vv: Array = vectors.call(p.slot)
			if vv.is_empty():
				break
			var t := (rng.taus_float() * ALONG_SPAN + ALONG_LO) - ALONG_OFF
			var m_now: Transform3D = now.call(int(vv[0]))
			var m_last: Transform3D = last.call(int(vv[0]))
			var a: Vector3 = (m_now * (vv[1] as Vector3)).lerp(m_now * (vv[2] as Vector3), t)
			var b: Vector3 = (m_last * (vv[1] as Vector3)).lerp(m_last * (vv[2] as Vector3), t)
			p.pos = a.lerp(b, along)
			if g.flags & F_FLOOR:
				var fl: float = (ground.call(p.pos.x, p.pos.z) as Vector2).x
				if fl >= 0.0 and fl < p.pos.y:
					p.pos.y = fl
			along += inv
			slow = g.flags & F_EVERY == 0 and a.distance_squared_to(b) < SLOW
		var cube: Vector3 = sp[2]                  # FUN_0020b200: (cube r - offset + the direction)^
		var d := Vector3(cube.x * rng.taus_float(), cube.y * rng.taus_float(), cube.z * rng.taus_float()) - (sp[3] as Vector3) + g.dir
		if d.length() >= STREAK_MIN:
			d = d.normalized()
		if g.flags & F_FLIP and rng.taus_int() & 3 == 0:
			d = -d
		p.vel = d * (float(sp[4]) + float(sp[5]) * rng.taus_float())
		p.pos += d * (float(sp[0]) + float(sp[1]) * rng.taus_float())
		if g.flags & F_COPY_VELOCITY:
			p.vel = g.dir
		p.bounces = 1.0 if g.flags & F_BOUNCE else 0.0
		if g.ringed:
			p.ring.resize(RING)
			p.ring.fill(p.pos)
		if g.burst:
			_burst_spikes(p)
		p.half = (float(size[0]) + float(size[2]) * rng.taus_float()) * g.size_scale   # callback 0x20b088
		p.depth = (float(size[1]) + float(size[3]) * rng.taus_float()) * g.size_scale
		g.particles.push_front(p)
		made += 1
		if slow:
			break
	g.emitted += made


## FUN_00214488 (0.4, 0.6): 16 directions (1, 0, 0) turned by three random angles (turns; FUN_00101638 = StageAnim.euler),
## w = 0.4 + 0.6 r.  The game draws them once per pool slot at the emitter's init (FUN_00208898); here per particle.
func _burst_spikes(p: Particle) -> void:
	p.spikes.resize(BURST_SPIKES)
	p.spike_w.resize(BURST_SPIKES)
	for k in BURST_SPIKES:
		p.spikes[k] = StageAnim.euler(rng.taus_float(), rng.taus_float(), rng.taus_float()) * Vector3.RIGHT
		p.spike_w[k] = float(BURST_W[0]) + float(BURST_W[1]) * rng.taus_float()


## FUN_0020f580 and the variant draw of FUN_0020f1e8: a new particle's flip and cell row.
func _sprite_init(g: Group, p: Particle) -> void:
	var ds: Dictionary = DESCS[int(CLASSES[g.cls].desc)]
	var fl: int = ds.flips
	if fl & FLIP_RANDOM:
		var f := 0
		if fl & 1 and rng.taus_float() > HALF:
			f = 1
		if fl & 2 and rng.taus_float() > HALF:
			f |= 2
		p.flip = f
	else:
		p.flip = fl & 3
	var nv: int = (ds.variants as Array).size()
	p.variant = rng.taus_int() % nv if nv >= 2 else 0


## FUN_002080f8 for a particle after its first frame: its bone's vector pair through this frame's matrix and the half width.
func _streak(g: Group, p: Particle, now: Callable, vectors: Callable) -> void:
	var vv: Array = vectors.call(p.slot)
	if vv.size() < 4:
		p.width = 0.0
		return
	var m: Transform3D = now.call(int(vv[0]))
	p.a = m * (vv[2] as Vector3)
	p.b = m * (vv[1] as Vector3)
	p.width = float(vv[3]) * g.streak_scale


## The sprite of a particle: [half width, half height, turn, cell, alpha].
func sprite(g: Group, p: Particle) -> Array:
	var ds: Dictionary = DESCS[int(CLASSES[g.cls].desc)]
	var v: Array = ds.variants[p.variant]
	var cell := int(v[0]) + int(float(v[1]) * maxf(p.ch[2 * CH_FRAME], 0.0))
	var a := p.ch[2 * CH_ALPHA]
	if g.flags & F_ALPHA_CLAMP:
		a = minf(a, 1.0)
	return [p.half * p.ch[2 * CH_SCALE_X], p.half * p.ch[2 * CH_SCALE_Y], p.ch[2 * CH_TURN], cell, a * g.colour.a]


## FUN_0010d868 (the record's +0xa = 1 picks it from FUN_00110d30's table 0x392490): the order the ordering table draws
## sorted sprites in, from their keys in emission order (the depth scale x 1 / w of the centre, FUN_00110d30): by bucket
## upward (the buckets are walked from the first, so the farther draw first), within a bucket the last emitted first (each
## packet is linked in front of the bucket's list); a key outside 0 .. 12.5 draws nothing [C code: A10 FUN_0010d868,
## FUN_0010e498; C state: the layer count].
static func sort_order(keys: PackedFloat32Array) -> PackedInt32Array:
	var tagged: Array[int] = []
	var n := keys.size()
	for i in n:
		var k := keys[i]
		if k < 0.0 or k > SORT_KEY_MAX:
			continue
		tagged.append(int(minf(k * SORT_KEY_SCALE, 1.0) * SORT_BUCKETS) * (n + 1) + (n - i))
	tagged.sort()
	var out := PackedInt32Array()
	for v in tagged:
		out.append(n - v % (n + 1))
	return out


## Whether a descriptor's sprites mix rather than add (FUN_0020f0a0).
static func mixes(desc: Dictionary) -> bool:
	return int(desc.sprite) in MIX_SPRITES


## The billboards (draw type 5) under `parent` with the effect set's `sprites` (null host: no drawing).
func draw(host: StageFx, parent: Node, sprites: Dictionary) -> void:
	if host == null or parent == null:
		return
	for g: Group in groups:
		var ds: Dictionary = DESCS[int(CLASSES[g.cls].desc)]
		var tex: Texture2D = sprites.get(int(ds.sprite))
		if tex == null:
			continue
		if g.streak:
			_draw_streaks(g, parent, tex, ds.grid)
			continue
		if g.ribbon:
			_draw_ribbons(g, parent, tex, ds.grid)
			continue
		if g.quad:
			_draw_quads(g, parent, tex, ds.grid)
			continue
		if g.burst:
			_draw_bursts(g, parent, tex, ds.grid)
			continue
		if g.disc:
			_draw_discs(g, parent, tex, ds.grid)
			continue
		if g.annulus:
			_draw_annuli(g, parent, tex, ds.grid)
			continue
		if g.mesh == null:
			g.mesh = host.billboards(parent, tex, g.limit, mixes(ds), ds.grid, g.mirror)
		if not g.particles.is_empty():   # one depth scale a group: the classes' random term is 0
			(g.mesh.material_override as ShaderMaterial).set_shader_parameter("z_scale", (g.particles[0] as Particle).depth)
		var mm := g.mesh.multimesh
		var i := 0
		# FUN_0020f1e8: a live target without flags 0x8040 spawned at 0, its point is added here
		var off := g.target.point if g.target and g.target.live and not g.flags & (F_BONES | F_FOLLOW) else Vector3.ZERO
		var order := _draw_order(g, parent, off)
		for j in order:
			var p: Particle = g.particles[j]
			var s := sprite(g, p)
			mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, p.pos + off))
			mm.set_instance_color(i, Color(g.colour.r, g.colour.g, g.colour.b, maxf(float(s[4]), 0.0)))
			mm.set_instance_custom_data(i, Color(s[0], s[1], s[2], int(s[3]) + 256 * p.flip))
			i += 1
		for k in range(i, g.limit):
			mm.set_instance_color(k, Color(1, 1, 1, 0))


## The billboards' draw order of group `g`: the sorted ones (F_SORT) by `sort_order` on the viewport camera's depths, the
## others in their order.
func _draw_order(g: Group, parent: Node, off: Vector3) -> PackedInt32Array:
	var camera := parent.get_viewport().get_camera_3d() if parent.is_inside_tree() else null
	if not g.flags & F_SORT or camera == null:
		return PackedInt32Array(range(g.particles.size()))
	var view := camera.global_transform.affine_inverse()
	var keys := PackedFloat32Array()
	for p: Particle in g.particles:
		var w := -(view * (p.pos + off)).z
		keys.append(p.depth / w if w > GsDepth.NEAR else -1.0)   # FUN_00110d30 draws nothing at w <= 0.08
	return sort_order(keys)


## FUN_00208428: the four corners of a streak from P0 to P1 of half width `w` seen by a camera at `cam` (its global
## transform): in the camera frame both ends move out by 0.4 w; when the screen part of P0 - P1 is shorter than 2 w both take
## the middle's depth, P1 / P0 move down / up by w and the axis is vertical; n = (axis x z)^ w; corners P1 - n, P1 + n,
## P0 - n, P0 + n (UV corners 0 .. 3), in the world.  Empty when a vector is too short to normalise.
static func streak_quad(cam: Transform3D, p0: Vector3, p1: Vector3, w: float) -> PackedVector3Array:
	var view := cam.affine_inverse()
	var a := view * p1
	var b := view * p0
	var d := b - a
	if d.length() < STREAK_MIN:
		return PackedVector3Array()
	d = d.normalized() * (w * STREAK_GROW)
	a -= d
	b += d
	d = b - a
	if Vector2(d.x, d.y).length_squared() < (w + w) * (w + w):
		var mid := (a.z + b.z) * HALF
		a = Vector3(a.x, a.y - w, mid)
		b = Vector3(b.x, b.y + w, mid)
		d = STREAK_UP * w
	if d.length() < STREAK_MIN:
		return PackedVector3Array()
	var n := d.normalized().cross(CAMERA_AXIS)
	if n.length() < STREAK_MIN:
		return PackedVector3Array()
	n = n.normalized() * w
	return PackedVector3Array([cam * (a - n), cam * (a + n), cam * (b - n), cam * (b + n)])


## FUN_002080f8's quads (draw type 9, ALPHA 0x48 additive, STREAK_SHADER) for the particles after their first frame, through the camera of
## `parent`'s viewport.
func _draw_streaks(g: Group, parent: Node, tex: Texture2D, grid: Vector2) -> void:
	var camera := _tri_mesh(g, parent, tex)
	if camera == null:
		return
	var cam := camera.global_transform
	var gx := int(grid.x)
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for p: Particle in g.particles:
		if p.born or p.width <= 0.0:
			continue
		var q := streak_quad(cam, p.b, p.a, p.width)
		if q.is_empty():
			continue
		var s := sprite(g, p)
		var cell := int(s[3])
		var c := _vcol(g, float(s[4]))
		var o := verts.size()
		for k in 4:
			verts.append(q[k])
			uvs.append((Vector2(cell % gx, floorf(float(cell) / gx)) + Vector2(k & 1, k >> 1)) / grid)
			cols.append(c)
		idx.append_array([o, o + 1, o + 2, o + 1, o + 3, o + 2])
	_commit(g, verts, uvs, cols, idx)


## The draw type 9 mesh of a group (STREAK_SHADER, created on its first draw); returns the viewport's camera or null.
func _tri_mesh(g: Group, parent: Node, tex: Texture2D) -> Camera3D:
	var camera := parent.get_viewport().get_camera_3d() if parent.is_inside_tree() else null
	if camera == null:
		return null
	_quads_mesh(g, parent, tex)
	return camera


## The group's mesh of draw type 9 triangles under `parent`, made once; it draws after the stage's blended layers.
func _quads_mesh(g: Group, parent: Node, tex: Texture2D) -> void:
	if g.quads != null:
		return
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = GsDepth.with_funcs(STREAK_SHADER)
	mat.shader = sh
	mat.render_priority = StageFx.EFFECT_PRIORITY
	mat.set_shader_parameter("tex", tex)
	mat.set_shader_parameter("bias", g.streak_bias if g.streak else 0.0)
	g.quads = MeshInstance3D.new()
	g.quads.mesh = ArrayMesh.new()
	g.quads.material_override = mat
	g.quads.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
	parent.add_child(g.quads)


## A draw type 9 vertex colour of the group with alpha `a`, as the mesh stores it.
static func _vcol(g: Group, a: float) -> Color:
	return GsDepth.stored(Color(g.colour, a))


## The UV of the cell's circle at the angle `a` (turns) in the cell at `c0` of size `du` (FUN_00100ae0's sine / cosine):
## ((sin a + 1) / 2, (1 - cos a) / 2) of the cell.
static func circle_uv(c0: Vector2, du: Vector2, a: float) -> Vector2:
	return c0 + du * Vector2((sin(a * TAU) + 1.0) * HALF, (1.0 - cos(a * TAU)) * HALF)


func _commit(g: Group, verts: PackedVector3Array, uvs: PackedVector2Array, cols: PackedColorArray,
		idx: PackedInt32Array) -> void:
	var am := g.quads.mesh as ArrayMesh
	am.clear_surfaces()
	if idx.is_empty():
		return
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)


## FUN_00214c20 + FUN_00215cc0: a ribbon particle's smoothed path, newest first: the B-spline (table `weights`) of
## [h, h, h + 1 .. h + 15, h + 15] of its ring from the head `head`.
static func ribbon_path(ring: PackedVector3Array, head: int, weights: int) -> PackedVector3Array:
	var ctrl := PackedVector3Array([ring[head]])
	for i in RING:
		ctrl.append(ring[(head + i) & (RING - 1)])
	ctrl.append(ring[(head + RING - 1) & (RING - 1)])
	return WeaponTrail.bspline(ctrl, RIBBON_SEGS, weights)


## FUN_00214cb8 + FUN_00214ef0 for a camera at `cam` (its global transform): the path's points in the camera frame, each
## step turned a quarter turn about z (FUN_001013e8; the engine's camera frame x left / z forward is Godot's -x / -z, so
## (x, y) -> (y, -x) here [L]), normalised (unless shorter than 1e-7) and scaled by the half size `half`; the - / + sides of
## each point, the inner joints averaged.  Returns [+ side, - side] in the world and the - side's arc length 0 .. 1.
static func ribbon_strip(cam: Transform3D, path: PackedVector3Array, half: float) -> Array:
	var view := cam.affine_inverse()
	var n := path.size()
	var c := PackedVector3Array()
	for q in path:
		c.append(view * q)
	var lo := c.duplicate()
	var hi := c.duplicate()
	for i in n - 1:
		var d := quarter(c[i + 1] - c[i], half)
		if i == 0:
			lo[0] = c[0] - d
			hi[0] = c[0] + d
		else:
			lo[i] = lo[i].lerp(c[i] - d, HALF)
			hi[i] = hi[i].lerp(c[i] + d, HALF)
		lo[i + 1] = c[i + 1] - d
		hi[i + 1] = c[i + 1] + d
	var s := WeaponTrail.arc_length(lo)
	for i in n:
		lo[i] = cam * lo[i]
		hi[i] = cam * hi[i]
	return [hi, lo, s]


## FUN_00214cb8 / FUN_0020fbc0 / FUN_00214fc0: a camera-frame step turned a quarter turn about z (FUN_001013e8 (0.25):
## (x, y) -> (-y, x) in the engine's camera frame, x left / y up / z forward (the captured view matrices are rotations with
## z toward the fighters and y up, light_attract6.json), i.e. (x, y) -> (y, -x) in Godot's, z kept), normalised unless
## shorter than 1e-7 (FUN_00214228) and scaled by `w`.
static func quarter(d: Vector3, w: float) -> Vector3:
	d = Vector3(d.y, -d.x, d.z)
	if d.length() >= STREAK_MIN:
		d = d.normalized()
	return d * w


## FUN_0020f948 / FUN_0020fbc0: one quad a particle after its first frame, from its position 3 frames ago (ring[head + 3]) to
## its head, widened by the half size: corners old -+ d, head -+ d with UV corners 0 .. 3 of the cell, alpha channel 6 x the
## colour's alpha (draw type 9, ALPHA 0x48).  [old - d, old + d, head - d, head + d] in the world.
static func quad_corners(cam: Transform3D, old: Vector3, head: Vector3, half: float) -> PackedVector3Array:
	var view := cam.affine_inverse()
	var a := view * old
	var b := view * head
	var d := quarter(b - a, half)
	return PackedVector3Array([cam * (a - d), cam * (a + d), cam * (b - d), cam * (b + d)])


func _draw_quads(g: Group, parent: Node, tex: Texture2D, grid: Vector2) -> void:
	var camera := _tri_mesh(g, parent, tex)
	if camera == null:
		return
	var cam := camera.global_transform
	var gx := int(grid.x)
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for p: Particle in g.particles:
		if p.born:
			continue
		var q := quad_corners(cam, p.ring[(g.head + QUAD_BACK) & (RING - 1)], p.ring[g.head], p.half)
		var s := sprite(g, p)
		var cell := int(s[3])
		var c := _vcol(g, p.ch[2 * CH_ALPHA] * g.colour.a)
		var o := verts.size()
		for k in 4:
			verts.append(q[k])
			uvs.append((Vector2(cell % gx, floorf(float(cell) / gx)) + Vector2(k & 1, k >> 1)) / grid)
			cols.append(c)
		idx.append_array([o, o + 1, o + 2, o + 1, o + 3, o + 2])
	_commit(g, verts, uvs, cols, idx)


## FUN_00208980 / FUN_00214688 / FUN_00214fc0: the 16 spikes of a burst particle (drawn from its first frame): tip k = head +
## s (dir_k turned by the velocity read as three angles in turns, FUN_00101638), s = half size (+0x184) x
## channel 2; a triangle (head, UV the cell's centre; tip - d, UV the circle at 0; tip + d, UV the circle at 0.1 turn) with
## d = quarter(head - tip, w_k x channel 2 x 0.2), alpha channel 6 x the colour's alpha.  Returns the 3 x 16 world points.
static func burst_triangles(cam: Transform3D, p: Particle, head: Vector3) -> PackedVector3Array:
	var view := cam.affine_inverse()
	var turn := StageAnim.euler(p.vel.x, p.vel.y, p.vel.z)
	var s := p.half * p.ch[2 * CH_FOLLOW]
	var c := view * head
	var out := PackedVector3Array()
	for k in p.spikes.size():
		var e := view * (head + turn * p.spikes[k] * s)
		var d := quarter(c - e, p.spike_w[k] * p.ch[2 * CH_FOLLOW] * BURST_WIDTH)
		out.append_array([cam * c, cam * (e - d), cam * (e + d)])
	return out


## A spike's UVs in cell `cell` of `grid`: the head's, tip - d's, tip + d's (burst_triangles).
static func burst_uvs(cell: int, grid: Vector2) -> PackedVector2Array:
	var gx := int(grid.x)
	var du := Vector2.ONE / grid
	var c0 := Vector2(cell % gx, floorf(float(cell) / gx)) / grid
	var t := BURST_TIP * TAU
	return PackedVector2Array([c0 + du * HALF, c0 + du * Vector2(HALF, 0.0),
			c0 + du * Vector2((sin(t) + 1.0) * HALF, (1.0 - cos(t)) * HALF)])


func _draw_bursts(g: Group, parent: Node, tex: Texture2D, grid: Vector2) -> void:
	var camera := _tri_mesh(g, parent, tex)
	if camera == null:
		return
	var cam := camera.global_transform
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for p: Particle in g.particles:
		var uv := burst_uvs(int(sprite(g, p)[3]), grid)
		var c := _vcol(g, p.ch[2 * CH_ALPHA] * g.colour.a)
		var tri := burst_triangles(cam, p, p.ring[g.head])
		for k in tri.size():
			idx.append(verts.size())
			verts.append(tri[k])
			uvs.append(uv[k % 3])
			cols.append(c)
	_commit(g, verts, uvs, cols, idx)


## FUN_0020cd70 (B03 FUN_0020c888) for one particle: the 16 points of the disc list (`points`) x (half size x channel 2),
## turned about z by channel 4 (FUN_001013e8) and then by the velocity read as three angles (FUN_0020bf70 with FUN_00101638;
## the axis scale 0x43f600 is 1), around `head`.  Returns the 16 world points.
static func disc_rim(points: PackedVector3Array, p: Particle, head: Vector3) -> PackedVector3Array:
	var b := StageAnim.euler(p.vel.x, p.vel.y, p.vel.z) * Basis(Vector3.BACK, p.ch[2 * CH_TURN] * TAU)
	var s := p.half * p.ch[2 * CH_FOLLOW]
	var out := PackedVector3Array()
	for q in points:
		out.append(head + b * (q * s))
	return out


## The rim UV angle of disc point k: the list's NEXT entry's angle (FUN_0020bf70 copies +0x1c), (k + 1) / 16, the last one
## the word after the list (DISC_LAST_ANGLE).
static func disc_angle(k: int) -> float:
	return float(k + 1) / DISC_POINTS if k + 1 < DISC_POINTS else DISC_LAST_ANGLE


## The discs (draw type 9, ALPHA 0x48): a strip (centre, rim k) for k = 0 .. 15 and rim 0 again, i.e. the 16 triangles (rim
## k, centre, rim k + 1); the centre's UV the cell's centre, rim k's the cell's circle at disc_angle(k) (the closing rim 0
## keeps its own), alpha channel 6 x the colour's alpha.
func _draw_discs(g: Group, parent: Node, tex: Texture2D, grid: Vector2) -> void:
	if _tri_mesh(g, parent, tex) == null:
		return
	var gx := int(grid.x)
	var du := Vector2.ONE / grid
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for p: Particle in g.particles:
		var cell := int(sprite(g, p)[3])
		var c0 := Vector2(cell % gx, floorf(float(cell) / gx)) / grid
		var c := _vcol(g, p.ch[2 * CH_ALPHA] * g.colour.a)
		var head := p.ring[g.head]
		var rim := disc_rim(disc_points(), p, head)
		var o := verts.size()
		verts.append(head)
		uvs.append(c0 + du * HALF)
		cols.append(c)
		for k in DISC_POINTS:
			verts.append(rim[k])
			uvs.append(circle_uv(c0, du, disc_angle(k)))
			cols.append(c)
		for k in DISC_POINTS:
			idx.append_array([o + 1 + k, o, o + 1 + (k + 1) % DISC_POINTS])
	_commit(g, verts, uvs, cols, idx)


## FUN_00207ac0 (B03 FUN_002075d8) for one particle: two rings of 32 points (FUN_00214558: (0, 0, 1) turned about x by the
## polar angles 0.1 ch2 and 0.1 ch2 + 0.025 turn, then about z by k / 32 turn), moved by (0, 0, -1) and scaled by the half
## size (+0x184), turned by the burst direction's angles `angles` at `head` (FUN_00214688).  Returns [inner, outer].
static func annulus_rings(p: Particle, angles: Vector3, head: Vector3) -> Array:
	var c2 := p.ch[2 * CH_FOLLOW]
	var r := StageAnim.euler(angles.x, angles.y, angles.z)
	var out: Array = []
	for a: float in [c2 * float(ANNULUS_BAND[0]), c2 * float(ANNULUS_BAND[0]) + float(ANNULUS_BAND[1])]:
		var ring := PackedVector3Array()
		var v := StageAnim.euler(a, 0.0, 0.0) * Vector3.BACK
		for k in ANNULUS_SEGS:
			var q := StageAnim.euler(0.0, 0.0, float(k) / ANNULUS_SEGS) * v
			ring.append(head + r * ((q + ANNULUS_OFFSET) * p.half))
		out.append(ring)
	return out


## The annuli (FUN_00215030, draw type 9, ALPHA 0x48): a strip of 33 pairs (inner k, outer k), k = 0 .. 32 wrapping; inner UV
## the cell's centre (radius 0), outer UV the cell's circle at k / 32 (radius 1), alpha channel 6 x the colour's alpha.
func _draw_annuli(g: Group, parent: Node, tex: Texture2D, grid: Vector2) -> void:
	if _tri_mesh(g, parent, tex) == null:
		return
	var gx := int(grid.x)
	var du := Vector2.ONE / grid
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for p: Particle in g.particles:
		var cell := int(sprite(g, p)[3])
		var c0 := Vector2(cell % gx, floorf(float(cell) / gx)) / grid
		var c := _vcol(g, p.ch[2 * CH_ALPHA] * g.colour.a)
		var rings := annulus_rings(p, g.angles, p.ring[g.head])
		var inner: PackedVector3Array = rings[0]
		var outer: PackedVector3Array = rings[1]
		var o := verts.size()
		for k in ANNULUS_SEGS + 1:
			var i := k % ANNULUS_SEGS
			verts.append(inner[i])
			uvs.append(c0 + du * HALF)
			cols.append(c)
			verts.append(outer[i])
			uvs.append(circle_uv(c0, du, float(i) / ANNULUS_SEGS))
			cols.append(c)
		for k in ANNULUS_SEGS:
			var a := o + 2 * k
			idx.append_array([a, a + 1, a + 2, a + 1, a + 3, a + 2])
	_commit(g, verts, uvs, cols, idx)


## FUN_00208ef8 / FUN_00215788: one strip a particle after its first frame (draw type 9, ALPHA 0x48, STREAK_SHADER): pairs
## (+ side, the cell's centre; - side, the cell's circle at the arc length s: ((sin s + 1) / 2, (1 - cos s) / 2) in turns),
## alpha A (1 - i / n) with A = channel 6 x the colour's alpha.
func _draw_ribbons(g: Group, parent: Node, tex: Texture2D, grid: Vector2) -> void:
	var camera := _tri_mesh(g, parent, tex)
	if camera == null:
		return
	var cam := camera.global_transform
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for p: Particle in g.particles:
		if p.born:
			continue
		var st := ribbon_strip(cam, ribbon_path(p.ring, g.head, g.weights), p.half)
		var o := verts.size()
		var n := ribbon_vertices(st, int(sprite(g, p)[3]), grid, p.ch[2 * CH_ALPHA] * g.colour.a, g.colour, verts,
				uvs, cols)
		for i in n - 1:
			var k := o + 2 * i
			idx.append_array([k, k + 1, k + 2, k + 1, k + 3, k + 2])
	_commit(g, verts, uvs, cols, idx)


## FUN_00215788: the pairs of a strip `st` (ribbon_strip) with cell `cell` of the grid, alpha `a` falling by a / n a pair
## (as the mesh stores them); appends them and returns the pair count.
static func ribbon_vertices(st: Array, cell: int, grid: Vector2, a: float, colour: Color, verts: PackedVector3Array,
		uvs: PackedVector2Array, cols: PackedColorArray) -> int:
	var hi: PackedVector3Array = st[0]
	var lo: PackedVector3Array = st[1]
	var arc: PackedFloat32Array = st[2]
	var n := hi.size()
	var gx := int(grid.x)
	var c0 := Vector2(cell % gx, floorf(float(cell) / gx)) / grid
	var du := Vector2.ONE / grid
	for i in n:
		var c := GsDepth.stored(Color(colour, a * (1.0 - float(i) / n)))
		var t := arc[i] * TAU
		verts.append(hi[i])
		uvs.append(c0 + du * HALF)
		cols.append(c)
		verts.append(lo[i])
		uvs.append(c0 + du * Vector2((sin(t) + 1.0) * HALF, (1.0 - cos(t)) * HALF))
		cols.append(c)
	return n


## FUN_00210280 on the side's effect group 2 side + 4 (`second` false: 1019) or 2 side + 5 (`second`: the groups of flags
## 0x100000): their particle groups end at once.
func clear_group(second: bool) -> void:
	var keep: Array = []
	for g: Group in groups:
		if (g.flags & F_GROUP_B != 0) == second:
			if g.mesh:
				g.mesh.queue_free()
			if g.quads:
				g.quads.queue_free()
		else:
			keep.append(g)
	groups = keep


func clear() -> void:
	for g: Group in groups:
		if g.mesh:
			g.mesh.queue_free()
		if g.quads:
			g.quads.queue_free()
	groups.clear()
	follow = null                         # FUN_0020fcd0
