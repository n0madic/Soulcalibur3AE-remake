class_name StageFx
extends RefCounted
## Stage effect objects (docs/formats/stage-geometry.md 3.1 / 3.3; A10 addresses, identical in B03), fed by `extras.sc3_stage_fx`
## of the stage glb (tools/sc3_gltf.py stage_fx_extras).  Ported types:
## * 4, lens flare `LFCtrl` (FUN_0015a7b8 / update FUN_0015ac70): the sun is point 0 of the record (x M^-1 of the instance
##   motion when the scene has one).  Every frame the engine projects it and reads the 8 x 8 z-buffer block around it after
##   drawing (FUN_00164db0 / FUN_00164d08): visibility = the share of texels that are not nearer than the sun (z_buf - z_sun <
##   z_sun x 1.01), 0 when the point is behind the camera or off screen; the controller smooths it (`v += (raw - v) x rate`,
##   rate = 1 / max(1, b x 60), 0 below 0.005 when raw is 0).  Sprites in screen space (640 x 448, additive `Cs As + Cd`):
##   the sun (FUN_0015a340 / 0015a4e0, texture 0, half size 1.1 s x 448 by s x 448 with s = the length of row 0 of the record
##   matrix (FUN_00102488), default 0.1116; alpha v and scale 1 above v = 0.5, else scale 0.25 + 0.75 sin(v / 2) and alpha
##   0.5 + 0.5 sin(v / 2 + 3/4) (turns); turned by 0.3 x the angle the sun moved about the screen centre (at most dt / 4 per
##   frame) plus 1/5400 turn a frame) and one ghost per further point {texture, k, size; second vector} (FUN_00159f80 /
##   0015a128) at `sun + k (centre - sun)`, half size (1.1 x 224 size, 224 size), alpha v x (1 - f2 (d - 50) / 350) and
##   scale 1 - (1 - s(d)) x f1 by the distance d of the sun from the centre (0 beyond 400 px; s = 1 below 50, 0.3 above 300,
##   linear between), f1 / f2 = 1 - 360 x the second vector's x / y.
## * 19, falling particles `SnowM` / `Snow` (FUN_002e6ed0, init FUN_002e7028, update FUN_002e73c8; snow, ash, embers): `a`
##   particles (texture 0, half size 1/32, additive, world billboards turned by `+0x3c`) live in the camera's frame (engine
##   view axes: x left, y up, z forward).  A particle that is new, under the stage floor or outside the box `z <= 15`,
##   `|x| <= z tx + 0.1`, `|y| <= z ty + 0.1` (tested every 4th frame, tx / ty = the view's half extents per unit depth) is
##   respawned on one of five faces of that box in turn (top, right half, bottom, left, the far plane z = 15) at two
##   low-discrepancy random numbers, with the velocity `(0, -b/60, 0) + (+-b/60, +-b/120, +-b/60)` per frame; every 4th frame a
##   particle with r < 0.5 also takes `wind x 0.2 r` (FUN_001efee0).  Alpha = min(1, floor fade (y - 0.1 - floor) x 2.5 below
##   y = 0.5, (15 - z) / 3 beyond z = 12, z below 1); stage 23 multiplies a shimmer, stage 3 turns the sprites 0.01 a frame.
##   The engine's random generator is replaced by the port's own [L].
## * 27, rain `Rain` (FUN_002ec440, init FUN_002ec4a0 / FUN_002ec638, update FUN_002ec960): `a` drops, each a ribbon of
##   4 vertices (draw type 9, texture 0, additive): `p`, `p + D len`, and both moved sideways by `(camera forward x D) w`; D =
##   row 3 of the record matrix normalised, len / w = the lengths of rows 1 / 0, speed b / 60 along D a frame.  Culled and
##   respawned like the particles (faces and box of type 19, every 4th frame); a drop whose lower end falls below 0.5 and
##   under the floor respawns and leaves a splash (FUN_002ed638: one of `2a` quads on the floor, texture 1, half size and
##   growth `0.1 x` point 0's x (0.01 without points) a frame, alpha 1 - frame / 5, FUN_002ed728).  Alpha (F - z) / 3 beyond
##   z = 12, z / 3 below 3.
## * 13, will-o'-wisps `Hitodama` (FUN_002e7ca0, init FUN_002e7d28, update FUN_002e8208; draw type 3, texture 0 = 8 x 4 cells
##   (UV table 0x43be20)): one wisp per point (half size 0.18 x 0.25), offset from the point by
##   `x = (0.75 S(x) + 0.25 S(w)) A.x`, `y = (0.5 S(y) + 0.5 S(w)) A.y`, `z = (0.75 S(z) + 0.25 S(w)) A.z` with S(k) = sin(phase_k /
##   period_k) (turns), A = 180 x the point's second vector (x, y, x), periods (600..650, 420..450, 750..800) x A and
##   (A.x + A.y + A.z) x 123.2 (re-drawn as (370..970) x the same when it wraps); phases advance a frame each.  It fades in /
##   out by 0.025 a frame while it is on the far / near side of the fighters' midpoint seen from the camera (DAT_0041a640),
##   alpha fade / 1.05; the cells of row 0 cycle every 2 frames.  Every 11 frames each visible wisp leaves a tail sprite
##   (FUN_002e8cb0 / update FUN_002e8a68: 6 per wisp, half size 0.25 x 0.8, a random row 1..3; one cell per 4 frames, after 8
##   cells another random row at half size and alpha with random flips; dead at 64 frames).
## * 21, falling rocks `FallCtrl` (FUN_0015be08 / FUN_0015be68, update FUN_0015c008; children `rocks` FUN_0015c118 / update
##   FUN_0015c408, draw type 5 billboards with `Cs - Cd) As + Cd` blending): the box = the record matrix's translation and row
##   lengths.  After a random wait of a..b seconds, once the box centre is within a random 10..30 degree cone ahead of the camera
##   (view space, y dropped), every point starts a fall of `n (0.8 + 0.2 r)` pieces (n = point x, at most 20; its texture): at
##   random places in the box, falling `point y (0.9 + 0.2 r)` m/s, half size 180 x the second vector's (x, y) x (0.9 + 0.2 r),
##   mirrored at random when the flags `~(int)(point z + 0.5)` allow, spinning `s.z (0.8 + 0.2 r)` turns/s either way when s.z
##   > 0 (else turned s.z).  A piece fades in (4 / s) below the box and out at the floor (y <= 0); the next wait starts when all
##   pieces of all points are gone.
## * 25, leaf vortex `VrtxCtrl` / `VrtxPtcl` (FUN_0015d6f0 / FUN_0015d750, update FUN_0015dca8; particles FUN_0015de90 / update
##   FUN_0015e248, draw type 9 triangles, `(Cs - Cd) As + Cd`): the vortex centre starts at the record translation and runs to a
##   target (FUN_0015d988: one of 7 points 10 / 6 m ahead of the camera at -22.5..22.5 degrees, within 8 m of the origin, a new
##   one every 5 s) with `v += -|v| k v^ + 0.4 a k (target - p)^`, k = 0.006, `p += v dt`.  Its axis is the record rotation's
##   y; sx / sy / sz = the row lengths.  Each point spawns `x` leaves (texture i) at height `sy (0.75 + 0.25 r)`, radius
##   `sz + (3.5 sz / 0.75 - sz) r / 2`, which circle the axis at `point z (0.9 + 0.2 r)` m/s, sink at `point y (0.9 + 0.2 r)` m/s
##   (not below b / 2), are pulled in towards `rin = sx + h (sz - sx)`, `rout = 7.5 sx + h (4.67 sz - 7.5 sx)` (h = height / sy;
##   0.1 m/s outside, up to 0.3 m/s inside), tumble by 180 x the second vector x (0.5..1) turns/s, fade in (0.5 / s), and fade
##   out (1 / s) after landing when within the inner radius, slow, or 3 s down; they face their smoothed velocity and fade
##   from 2.5 m to 1 m before the camera.  Half size of the triangle template (-0.3..0.63) x `b (0.7 + 0.5 r)`.
## * 28, wave sheets (FUN_00287ec0, init FUN_002873a0, update FUN_002879c0, draw test FUN_00287db8; draw type 9, `(Cs - Cd) As
##   + Cd`, 0344): a half disc of 7 vertices in the x-z plane of the record frame (rows normalised): rim (0, 0, -h), (0.707 w, 0,
##   -0.707 h), (w, 0, 0), (0.707 w, 0, 0.707 h), (0, 0, h) around the centre (alpha only there).  Every b seconds it restarts
##   with growth rates (row 0 / row 2 length) / point0.x x (0.75..1.5); w and h grow until t = point0.x, then h at half speed
##   while the sheet drops `4.9 (t - t0)^2` and fades by 1 / point0.y a second; the UVs repeat point2 (x, y) times and scroll at
##   point1 (x, y) x that a second, damped 5 % a frame after t0.  Drawn while dot(camera forward, the sheet position^) >= 0.1.
## * 0, cherry blossoms `Kuroko` / `Sakura` (FUN_00164ba0, init FUN_00164220, update FUN_001647f8; petals FUN_00162fa0 /
##   FUN_00163260, update FUN_00163478; shadows FUN_00163be8 / FUN_00163d18; draw type 9 triangles, `(Cs - Cd) As + Cd`):
##   while fewer than `a` petals live, with p = 0.33 a frame a petal starts at a random point of a random (centre, extents)
##   point pair ahead of the camera (FUN_00163fd0: view z of the centre^ > 0.8, 4 tries).  A petal (6..9 cm triangle, texture 0)
##   is carried by the stage wind (FUN_001efee0) x 1.5 (up x 2.25): `v = lerp(v, w (2 |n . w^| + 0.1), k)` (n = its normal, k =
##   0.5 r, / 4 where z < 0.75), falls by `e = clamp(e - g (0.765 - |n.y|), -0.0317, 0)` (g 0.0523 rising, 0.1275 falling) and
##   tumbles by its Euler rates x (64 |v| + 0.125) x (0.5 + 0.5 |n.y|).  It lands on the floor (0.0225 inside |x| < 11.7, |z| <
##   8.6, else -8) and lies there (slides in the wind / 4) until it fades (after 4.5 s, within 7 m of the camera, 120 frames);
##   in the air it fades in, and out below y = -1 or after 100 s.  Within 1 m of the floor it casts a shadow triangle on the
##   floor along the light (the port: straight down, intensity 0.35 [L]).  The port skips the box push-out (FUN_00163058) and
##   starts from `b` frames of simulation (the game's warm-up runs the spawner b times) [L].
## * 26, flip-book strips of 0116 (flipbook_step): per group `a` every `b` seconds the group's textured strips play their cells
##   once (stage-geometry.md 3.3 "Flip-book strips").
## * 2 / 23, lightning (`LgtSuper` / `LgtCtrl` / `Lghtning` / `LgtCloud` / `Spark` / `bit`; lightning_step, before
##   StageAnim.step): the controller's first strike on frame 182 hits the first near record (matrix translation x = 1), then it
##   rolls every 3..4 s: a strike of a record that did not strike last time after 0..4 s, distant thunder, or a pause.  A strike
##   picks a target point, starts a bolt 40..70 % of the way from it to point 0 at point 0's height (type 23: the target is taken
##   relative to point 1 into the world matrix the model table +0x40 names by point 1's second x), grows it from both ends in
##   steps of `a` turned 1/8 turn at most, forks at sharp bends while the budget `b` lasts, lights 3..6 cloud quads around
##   point 0, and once every bolt is built flashes (10 frames of 0.5..2, then 2 decaying x 0.85 with random doublings);
##   width = row 0 length, cloud size = rows 2 / 1.  Type 23 writes the flash (or 1 - flash / 2) into the weight words point 1's
##   second (y, z) x 360 index (model table +0x44).  The thunder `LgtSE` (lgt_se_step) queues its stage sounds in `sounds`; the
##   light-list colours (`LgtLight`) run in StageLights (`lights`).
## The port measures the visibility with an 8 x 8 SubViewport through the same block of the view, its far plane at the sun's
## view depth / 2.01 (the z test above for z proportional to 1 / depth [L]); nothing drawn there = visible.  The screen tint
## the controller computes for a > 0 (0088, 0164: B03 DAT_00393bb0 + 0xd0 .. 0xdc) is `tint`: command 5015's rings take it back
## out of the picture they read (FrameWarp), and no code that puts it into the picture was found.

const TYPE_LENS_FLARE := 4
const TYPE_SNOW := 19
const SNOW_FAR := 15.0                  # +0xfc: the box depth
const SNOW_FADE := 3.0
const SNOW_HALF := 0.03125              # +0x30 / +0x34
const SNOW_WIND := 0.19999999           # +0xf8
const SNOW_EDGE := 0.099999994
const SNOW_GAP := 0.049999997           # respawn just outside the side faces
const SNOW_FLOOR_Y := 0.5               # floor fade only below this height
const SNOW_SPIN_STAGE := 3              # DAT_00419c8c == 3: +0x100 = 0.01 turn a frame
const SNOW_SPIN := 0.01
const SNOW_SHIMMER_STAGE := 0x17
const TYPE_RAIN := 27
const TYPE_WISP := 13
const TYPE_FALL := 21
const TYPE_VORTEX := 25
const TYPE_SHEET := 28
const TYPE_FIREFLY := 7                # Grand Labyrinth's fireflies (0284 / 0291 / 0298)
const TYPE_SPLASH := 15                 # 0102's cannon shots (the controller runs in StageAnim; the sprites here)
const TYPE_PETALS := 0
const TYPE_SMOKE := 32                  # 32..43: the fighters' smoke textures per surface (`BGEFSStH` .. `BGEFSSaH`, FighterFx)
const SMOKE_CLASSES := 12
const TYPE_METEOR := 22                 # 0324 / 0331's meteor strike: no drawing; MeteoSun re-colours the lights (StageLights)
const TYPE_BREATH := 24                 # 0054 / 0061: the fighters' breath vapour (StageBreath)
const TYPE_WATER := 29                  # SplashM: the water splashes of the fighters (StageSplash), first record only
const TYPE_CASCADE := 14                # SplashMng: falling-water streaks from point pairs (StageCascade)
const TYPE_GRASS := 65                  # 0522: the drifting grass blades (StageGrass)
## FUN_0016b4c8: the meteor's six points without a record's (thresholds in degrees, the targets and swings of MeteoSun)
const METEOR_POINTS := [Vector4(285, 250, 215, 0), Vector4(0.106, 0.858, 2.2789998, 0), Vector4(4, 0.5, 1, 0),
		Vector4(0.267, 0.95, 4.8519998, 0), Vector4(18, 1, 1, 0), Vector4(4, 0.049999997, 0, 0)]
const METEOR_SOUND := 0xce              # FUN_0016b710 at the strike, through FUN_0027c460
const METEOR_SOUND_POINT := Vector3(-12.0, -0.5, -14.0)   # DAT_004c02a0
const PETAL := [Vector3(-0.029999997, 0, -0.029999997), Vector3(0.06299999, 0, -0.029999997),
		Vector3(-0.029999997, 0, 0.06299999)]  # 0x3dcfc0
const PETAL_SHADOW := [Vector3(-0.041999996, 0, -0.041999996), Vector3(0.07499999, 0, -0.041999996),
		Vector3(-0.041999996, 0, 0.07499999)]  # 0x3dd080
const PETAL_LIGHT := 0.35               # Kuroko +200 = clamp(light intensity x 0.7) without the light objects (0.5 x 0.7)
const PETAL_FLOOR := 0.022499999
const PETAL_OUT := -8.0
const PETAL_BOX := Vector2(11.7, 8.599999)  # +0x94 / +0xa4
## The petals' Z scales (draw record +0x28, GsDepth) [C code: A10 FUN_00163260 / FUN_00163478 / FUN_00163be8]: 0.98 from the
## start, then every airborne frame 1.02 within 1 m of the floor, 0.9 above y 5, else 1.0 (a petal lying on the floor keeps
## its last); the shadows 1.02.
const PETAL_Z_START := 0.97999996
const PETAL_Z_LOW := 1.02
const PETAL_Z_HIGH := 0.9
const PETAL_Z_HIGH_Y := 5.0
const PETAL_Z_LOW_H := 1.0
const SHEET_GRAVITY := 4.8999996
const SHEET_FACING := 0.099999994
const VORTEX_K := 0.00599999959       # 0x3bc49ba5
const VORTEX_PULL := 0.39999998         # +0x68 = a x 0.4
const VORTEX_RETARGET := 5.0
const VORTEX_REACH := 8.0
const VORTEX_FAN: Array[Vector2] = [Vector2(0.75, 10), Vector2(0.5, 6), Vector2(0.25, 10), Vector2(0, 6), Vector2(-0.25, 10),
		Vector2(-0.5, 6), Vector2(-0.75, 10)]   # 0x4c0040: (angle / 12 turns, distance)
const LEAF := [Vector3(-0.29999998, 0, -0.29999998), Vector3(0.62999994, 0, -0.29999998), Vector3(-0.29999998, 0, 0.62999994)]  # 0x3dcd30
const LEAF_UV := [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1)]
const FALL_MAX := 20
const FALL_FADE := 4.0                  # alpha per second
const WISP_HALF := Vector2(0.17999999, 0.25)  # 0x3e3851eb, 0x3e800000
const WISP_GRID := Vector2(8, 4)
const WISP_FADE := 0.024999999
const WISP_TAIL_EVERY := 11.0
const WISP_TAILS := 6                   # tail sprites per wisp
const WISP_TAIL_HALF := 0.25 * 0.79999995  # 0.25 x scale 0.8
const WISP_TAIL_LIFE := 64
const RAIN_NEAR := 3.0                  # alpha z / 3 below z = 3
const RAIN_SPLASH := 0.099999994        # point 0's x x 0.1: splash half size and growth
const RAIN_SPLASH_NONE := 0.01
const RAIN_SPLASH_LIFE := 5.0           # frames
## Material priority of the fighters' effects (weapon trails, the sprite system, the inhale, the floor dust, the weapon glare).
## Godot sorts the transparent pass by priority first and then by depth plus the instance's sorting offset; the viewer gives the
## stage's blended nodes an offset of a node index each (BoutViewer.DRAW_ORDER_STEP), so an effect on priority 0 and offset 0 was
## drawn before all of them and the sky planes, water and glow layers painted over it.  The game draws its effects after the
## stage and after the fighters' blended layers (buffer set 1, FighterLight.LATE_PRIORITY .., docs/formats/model.md 2.2 "Draw
## sections") and tests them against its depth only; select_smoke.gd's table takes the same value.
const EFFECT_PRIORITY := FighterLight.TABLE_PRIORITY
## The triangle draws (type 9): UV2.x = the record's Z scale less 1 (0 without UV2; GsDepth, the petals' PETAL_Z_*).
const RAIN_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
uniform sampler2D tex : filter_linear;
varying float lost;
varying vec4 tint_w;                      // the vertex colour x its w, and that w (GsDepth.funcs)
varying float over_w;
GS_DEPTH_FUNCS
void vertex() {
	vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	over_w = gs_clip_w(PROJECTION_MATRIX, view);
	tint_w = gs_colour(COLOR) * over_w;
	POSITION = gs_at_depth(PROJECTION_MATRIX, view, gs_scaled_w(-view.z, 1.0 + UV2.x));
	lost = gs_lost(PROJECTION_MATRIX, view.xyz, vec2(0.0)) ? 1.0 : 0.0;
}
void fragment() {
	if (lost > 0.0) {
		discard;                                  // a triangle with a vertex off the GS's coordinates
	}
	vec4 o = gs_added(texture(tex, UV), tint_w / over_w);
	ALBEDO = o.rgb;
	ALPHA = o.a;
}
"""
## World billboards (draw types 3 / 5): INSTANCE_CUSTOM = (half width, half height, turn, cell + 256 x flips) over a
## `grid` of UV cells (the UV tables: 0x43be20 = 8 x 4); flips bit 0 mirrors u, bit 1 v (sprite +0x4d).  `mirror` = draw
## type 22 (FUN_001167e0): 9 vertices, the corners at the cell's UV corner 0, the edge midpoints at corners 1 / 2 and the
## centre at corner 3, so a quarter sheet shows as the whole picture (local uv -> 1 - |2 uv - 1| per axis).  `z_scale`: the
## sprites' +0x38 (GsDepth; the sprite system's depth scale), the centre's depth for every corner as FUN_00110d30's.
## `near_fade`: FUN_00110d30's / FUN_001167e0's alpha x w below w = GsDepth.NEAR_FADE (their float colours).
const BILLBOARD_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
uniform sampler2D tex : filter_linear;
uniform vec2 grid = vec2(1.0);
uniform bool mirror = false;
uniform float z_scale = 1.0;
uniform bool near_fade = false;
varying vec2 local_uv;
varying float fade;
varying vec2 cell0;
varying flat int flips;
GS_DEPTH_FUNCS
void vertex() {
	vec3 c = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float a = INSTANCE_CUSTOM.z * TAU;
	vec2 q = VERTEX.xy * 2.0 * INSTANCE_CUSTOM.xy;
	q = vec2(q.x * cos(a) - q.y * sin(a), q.x * sin(a) + q.y * cos(a));
	vec2 h = mat2(vec2(abs(cos(a)), abs(sin(a))), vec2(abs(sin(a)), abs(cos(a)))) * abs(INSTANCE_CUSTOM.xy);
	POSITION = gs_lost(PROJECTION_MATRIX, c, h) ? GS_NOWHERE
			: gs_at_depth(PROJECTION_MATRIX, vec4(c + vec3(q, 0.0), 1.0), gs_scaled_w(-c.z, z_scale));
	fade = near_fade ? min(-c.z / NEAR_FADE_W, 1.0) : 1.0;
	int code = int(INSTANCE_CUSTOM.w + 0.5);
	int cell = code % 256;
	local_uv = UV;
	cell0 = vec2(float(cell % int(grid.x)), float(cell / int(grid.x)));
	flips = code / 256;
}
void fragment() {
	vec2 uv = mirror ? vec2(1.0) - abs(local_uv * 2.0 - vec2(1.0)) : local_uv;
	if ((flips & 1) != 0) { uv.x = 1.0 - uv.x; }
	if ((flips & 2) != 0) { uv.y = 1.0 - uv.y; }
	vec4 o = gs_added(texture(tex, (cell0 + uv) / grid), vec4(COLOR.rgb, COLOR.a * fade));
	ALBEDO = o.rgb;
	ALPHA = o.a;
}
"""
const TINT := Color(0.13333333, 0.099999994, 0.06666666, 0.065)   # FUN_0015ac70: the flare's screen tint per visibility x a
const TINT_RISE := 0.22                 # 0x3e6147ae
const TINT_FALL := Color(0.03, 0.049999997, 0.06999999, 0.099999994)
const SCREEN := Vector2(640.0, 448.0)   # the PS2 frame the sprite coordinates refer to
const CENTRE := Vector2(320.0, 224.0)
const PROBE := 8                        # z-buffer block read around the sun (pixels)
const PROBE_BOUNDS := Rect2(-8.0, -8.0, 656.0, 464.0)  # FUN_00164db0: the block's corner in (-8, 648) x (-8, 456)
const Z_TOLERANCE := 1.01               # DAT_003dd294
const NEAR_W := 0.08                    # FUN_00120cc0: w <= 0.08 is behind the camera
const SUN_SIZE := 0.11160714            # 50 / 448: sun size without a record matrix scale
const LINES := 448.0
const GHOST_LINES := 224.0
const WIDE := 1.1                       # 0x3f8ccccd (FUN_00159f80, FUN_0015a340): half width = 1.1 x half height (pixel aspect)
const SPIN := 0.00018518518             # 1 / 5400 turn per frame
const TURN_FACTOR := 0.29999998
const FPS := 60
const VIS_FLOOR := 0.005
const RATE_DEFAULT := 0.049999997       # b = 0: b x fps -> fps x 0.05
const GHOST_NEAR := 50.0
const GHOST_FAR := 400.0
const GHOST_SCALE_FAR := 300.0
const GHOST_SCALE_MIN := 0.29999998
const DEG := 360.0

var snows: Array = []                   # [{count, b, tex, p: [Vector3 camera space], v: [Vector3], on: [bool], fade: [float], turn: [float], r1, r2, mm}]
var rains: Array = []                   # [{count, d: Vector3, len, w, speed, p: [Vector3], a: [float], r1, r2, splash, grow, splashes: [{c: Vector3, h, a}], mesh, splash_mesh}]
var wisps: Array = []                   # [{w: [{base, amp, per: Vector4, ph: Vector4, fade, p}], cell, t_cell, t_tail, tails: [...], mm, tail_mm}]
var falls: Array = []                   # [{c, size, wait, cos, a, b, state, pts: [{n, speed, half, flip, spin, tex, k, pieces, mm}]}]
var vortices: Array = []                # [{p, v, target, timer, axis, sx, sy, sz, rin_top, rout_top, b, a, kinds: [...]}]
var sheets: Array = []
var petals: Array = []
var fireflies: Array = []               # [{half, speed, life, emit: [Vector3], cls: [int], attract: [Vector3], parts, mm}]
var fighters: Array = []                # the host's fighters: root positions (+0x4420), P1 first
var breath: StageBreath                 # type 24, null without
var water: StageSplash                  # type 29, null without
var cascades: Array = []                # type 14 (StageCascade)
var grass: Array = []                   # type 65 (StageGrass), one per record
var splash := {}                        # 0102: {shot_tex, spray_tex, shot, sprays: [{column, parts}], mm_mix, mm_add, spray_mm}
var centre := Vector3.ZERO              # DAT_0041a640: the fighters' midpoint
var stage_id := -1
## The game's generators (stage-geometry.md 3.1 "Random numbers"): every object draws in its function's order and form from
## the generator that function calls, TT800 (the lightning, falls, vortex, breath, fireflies, petal spawn points), libc `rand`
## (snow, rain, wisps, sheets, flip-books, the water splash, grass), Park-Miller (the cascades) or the petals' and sprays' mix;
## the libc state is the one the haze grid, the AI and the effects draw from too.  `share` hands over the host's generator.
var rng: GameRng
var frame := 0
var tint := Color(0, 0, 0, 0)           # the render context's +0xd0 .. +0xdc: the lens flares' screen tint (0088, 0164)
var flares: Array = []                  # [{sun: Vector3, rate, vis, sun_px: Vector2, prev_px, turn, spin, sun_sprite, ghosts}]
var textures := {}                      # descriptor index -> Texture2D
var smoke := {}                         # surface class 0..11 -> [Texture2D]: the records of types 32..43 (FighterFx)
var layer: CanvasLayer
var probe: SubViewport
var probe_cam: Camera3D
var _probe_far := 0.0
var _probe_on := false


func _init(extras: Dictionary, stage := -1, seed_value := 0) -> void:
	stage_id = stage
	rng = GameRng.seeded(seed_value)
	for k in extras.get("textures", {}):
		var img := Image.new()
		if img.load_png_from_buffer(Marshalls.base64_to_raw(extras.textures[k])) == OK:
			textures[int(k)] = ImageTexture.create_from_image(img)
	for o in extras.get("objects", []):
		if int(o.type) >= TYPE_SMOKE and int(o.type) < TYPE_SMOKE + SMOKE_CLASSES:
			# FUN_0029e078 + 0x68 k: the record's task publishes it as DAT_0046963c + 4 k while it lives (FUN_0037eb90)
			smoke[int(o.type) - TYPE_SMOKE] = range(o.textures.size()).map(func(i): return _tex(o, i)).filter(func(t): return t != null)
		elif int(o.type) == TYPE_LENS_FLARE:
			flares.append(_lens_flare(o))
		elif int(o.type) == TYPE_SNOW:
			snows.append(_snow(o))
		elif int(o.type) == TYPE_RAIN:
			rains.append(_rain(o))
		elif int(o.type) == TYPE_WISP and not o.points.is_empty():
			wisps.append(_wisps(o))
		elif int(o.type) == TYPE_FALL:
			falls.append(_fall(o))
		elif int(o.type) == TYPE_VORTEX:
			vortices.append(_vortex(o))
		elif int(o.type) == TYPE_SHEET and o.points.size() > 1:
			sheets.append(_sheet(o))
		elif int(o.type) == TYPE_PETALS and o.points.size() >= 2:
			petals.append(_petals(o))
		elif int(o.type) == TYPE_FIREFLY:
			fireflies.append(_fireflies(o))
		elif int(o.type) == TYPE_METEOR:
			meteors.append(_meteor(o))
		elif int(o.type) == TYPE_GRASS:
			grass.append(StageGrass.new(_tex(o, 0), rng))
		elif int(o.type) == TYPE_CASCADE and o.points.size() >= 2:
			cascades.append(StageCascade.new(o, [_tex(o, 0), _tex(o, 1)], rng))
		elif int(o.type) == TYPE_WATER and water == null:            # FUN_002ed8d8: one singleton (DAT_00540f6c)
			water = StageSplash.new([_tex(o, 0), _tex(o, 1), _tex(o, 2)], rng)
		elif int(o.type) == TYPE_BREATH and breath == null:          # FUN_0015c8b0: one singleton (DAT_003dcd20)
			breath = StageBreath.new(o, _tex(o, 0), rng)
		elif int(o.type) == TYPE_SPLASH:
			splash = {shot_tex = _tex(o, 1), spray_tex = _tex(o, 0), shot = {}, sprays = [], mm_mix = null, mm_add = null,
					spray_mm = null}
		elif (int(o.type) == TYPE_BOLTS or int(o.type) == TYPE_BOLTS_CTL) and lightning.size() < LGT_MAX:
			var c := _lightning(o, 1 if int(o.type) == TYPE_BOLTS_CTL else 0)
			if int(c.cnt) >= 1:
				lightning.append(c)
	for o in extras.get("objects", []):
		if int(o.type) == TYPE_FLIPBOOK:
			var fb := _flipbook(o)
			if not fb.is_empty():
				flipbooks.append(fb)
	_flipbook_groups(extras.get("objects", []).filter(func(o): return int(o.type) == TYPE_FLIPBOOK and not _flipbook(o).is_empty()))
	var mt: Dictionary = extras.get("model_tables", {})
	model_words = mt.get("words", [])
	model_mats = mt.get("mats", [])
	if not lightning.is_empty():
		lgt = {state = 0, f = 0, wait = 0, active = 0, hits = 0, round = 0, budget = 0, frame = 0, delays = [], rounds = []}
		for c in lightning:
			lgt.delays.append(0)
			lgt.rounds.append(0)


func _petals(o: Dictionary) -> Dictionary:
	var pts: Array = o.points
	var pairs := []
	var n := maxi(pts.size() - 2, 2)
	for i in range(0, n, 2):
		if i + 1 < pts.size():
			pairs.append([Vector3(pts[i][0], pts[i][1], pts[i][2]), Vector3(pts[i + 1][0], pts[i + 1][1], pts[i + 1][2])])
	return {limit = int(o.a) if o.a > 0.0 else 32, warm = int(o.b) if o.b > 0.0 else 150, pairs = pairs, live = [],
			tex = _tex(o, 0), mesh = null, shadow_mesh = null, warmed = false}


func _sheet(o: Dictionary) -> Dictionary:
	var m: Array = o.matrix
	var pts: Array = o.points
	var p0: Array = pts[0]
	var rep := Vector2(1, 1) if pts.size() < 3 else Vector2(pts[2][0], pts[2][1])
	var basis := Basis(Vector3(m[0], m[1], m[2]).normalized(), Vector3(m[4], m[5], m[6]).normalized(),
			Vector3(m[8], m[9], m[10]).normalized())
	return {frame = Transform3D(basis, Vector3(m[12], m[13], m[14])), base_y = float(m[13]), period = float(o.b),
			rise = float(p0[0]), fade = 1.0 / float(p0[1]), alpha0 = float(p0[2]), gw = Vector3(m[0], m[1], m[2]).length() / float(p0[0]),
			gh = Vector3(m[8], m[9], m[10]).length() / float(p0[0]), scroll0 = Vector2(pts[1][0], pts[1][1]) * rep, rep = rep,
			t = float(o.a), w = 0.0, h = 0.0, rw = 0.0, rh = 0.0, a = 0.0, y = float(m[13]), uv = Vector2.ZERO,
			scroll = Vector2.ZERO, tex = _tex(o, 0), mesh = null}


func _vortex(o: Dictionary) -> Dictionary:
	var m: Array = o.matrix
	var r0 := Vector3(m[0], m[1], m[2])
	var r1 := Vector3(m[4], m[5], m[6])
	var r2 := Vector3(m[8], m[9], m[10])
	var vx := {p = Vector3(m[12], m[13], m[14]), v = Vector3.ZERO, target = Vector3(m[12], m[13], m[14]), timer = 0.0,
			axis = r1.normalized(), sx = r0.length(), sy = r1.length(), sz = r2.length(), a = float(o.a), b = float(o.b), kinds = []}
	vx.rin_top = vx.sz * 3.5 / 0.75
	vx.rout_top = vx.sx * 1.5 / 0.19999999
	var i := 0
	for pt in o.points:
		var n := int(pt[0]) if pt[0] > 0.0 else 200
		var leaves := []
		for k in n:
			leaves.append({state = 0, p = Vector3.ZERO, sv = Vector3.ZERO, rot = Basis.IDENTITY, spin = Vector3.ZERO,
					speed = 0.0, sink = 0.0, size = 0.0, a = 0.0, t = 0.0})
		vx.kinds.append({sink = float(pt[1]), speed = float(pt[2]), spin = Vector3(pt[4], pt[5], pt[6]) * DEG, tex = _tex(o, i),
				leaves = leaves, mesh = null})
		i += 1
	return vx


func _fall(o: Dictionary) -> Dictionary:
	var m: Array = o.matrix
	var f := {c = Vector3(m[12], m[13], m[14]), size = Vector3(Vector3(m[0], m[1], m[2]).length(),
			Vector3(m[4], m[5], m[6]).length(), Vector3(m[8], m[9], m[10]).length()), a = float(o.a), b = float(o.b),
			armed = true, pts = []}
	_fall_arm(f)
	var i := 0
	for pt in o.points:
		var n := mini(int(pt[0]), FALL_MAX)
		var pieces := []
		for k in n:
			pieces.append({on = false, p = Vector3.ZERO, v = 0.0, half = Vector2.ZERO, turn = 0.0, spin = 0.0, a = 0.0, flip = 0})
		f.pts.append({speed = float(pt[1]), flip = ~int(float(pt[2]) + 0.5), half = Vector2(pt[4], pt[5]) * DEG * 0.5,
				spin = float(pt[6]), tex = _tex(o, i), live = 0, pieces = pieces, mm = null})
		i += 1
	return f


## FUN_0015be68 / FUN_0015c008: a new random wait and view cone.
func _fall_arm(f: Dictionary) -> void:
	f.wait = (f.b - f.a) * rng.tt_float() + f.a
	f.cos = cos((rng.tt_float() * 20.0 + 10.0) / 360.0 * TAU)


func _wisps(o: Dictionary) -> Dictionary:
	var ws := []
	for pt in o.points:
		var a := Vector3(pt[4], pt[5], pt[4]) * DEG * 0.5
		var per := Vector4((rng.libc_float() * 50.0 + 600.0) * a.x, (rng.libc_float() * 30.0 + 420.0) * a.y,
				(rng.libc_float() * 50.0 + 750.0) * a.z, (a.x + a.y + a.z) * 370.0 * 0.33299997)
		ws.append({base = Vector3(pt[0], pt[1], pt[2]), amp = a, per = per,
				ph = Vector4(rng.libc_float() * per.x, rng.libc_float() * per.y, rng.libc_float() * per.z, rng.libc_float() * per.w),
				fade = 1.0, p = Vector3(pt[0], pt[1], pt[2])})
	var tails := []
	for i in WISP_TAILS * ws.size():
		tails.append({on = false, p = Vector3.ZERO, cell = 0, half = WISP_TAIL_HALF, a = 0.0, age = 0, flip = 0})
	return {w = ws, cell = 0, t_cell = 0.0, t_tail = 0.0, t_age = 0.0, tails = tails, tex = _tex(o, 0), mm = null, tail_mm = null}


func _rain(o: Dictionary) -> Dictionary:
	var m: Array = o.matrix
	var n := int(o.a)
	var pts: Array = o.points
	var sp := RAIN_SPLASH_NONE if pts.is_empty() else float(pts[0][0]) * RAIN_SPLASH
	var rn := {count = n, d = Vector3(m[12], m[13], m[14]).normalized(), len = Vector3(m[4], m[5], m[6]).length(),
			w = Vector3(m[0], m[1], m[2]).length(), speed = float(o.b) / 60.0, p = [], a = [], r1 = 0.0, r2 = 0.0, splash = sp,
			grow = sp, splashes = [], tex = _tex(o, 0), splash_tex = _tex(o, 1),
			mesh = null, splash_mesh = null}
	for i in n:          # FUN_002ec638: x, z in [-2, 2), y in [0, 10)
		rn.p.append(Vector3(rng.libc_float() * 4.0 - 2.0, rng.libc_float() * 10.0, rng.libc_float() * 4.0 - 2.0))
		rn.a.append(1.0)
	for i in 2 * n:
		rn.splashes.append({c = Vector3.ZERO, h = 0.0, a = 0.0, on = false})
	return rn


func _snow(o: Dictionary) -> Dictionary:
	var n := int(o.a)
	var sn := {count = n, b = float(o.b), tex = _tex(o, 0), p = [], v = [], on = [], fade = [], turn = [],
			r1 = 0.0, r2 = 0.0, mm = null}
	for i in n:
		sn.p.append(Vector3.ZERO)
		sn.v.append(Vector3.ZERO)
		sn.on.append(false)
		sn.fade.append(1.0)
		sn.turn.append(0.0)
	return sn


func _lens_flare(o: Dictionary) -> Dictionary:
	var m: Array = o.matrix
	var s := Vector3(m[0], m[1], m[2]).length()
	if s == 0.0:
		s = SUN_SIZE
	var pts: Array = o.points
	var sun := Vector3(0, 100, 0) if pts.is_empty() else Vector3(pts[0][0], pts[0][1], pts[0][2])
	var r := float(o.b) * FPS if o.b != 0.0 else FPS * RATE_DEFAULT
	var fl := {sun = sun, rate = 1.0 / maxf(r, 1.0), vis = 0.0, raw = 0.0, sun_px = CENTRE, prev_px = CENTRE, turn = 0.0,
			spin = 0.0, half = Vector2(s * LINES * WIDE, s * LINES), tex = _tex(o, 0), ghosts = [],
			tint_scale = float(o.a), tint = Color(0, 0, 0, 0), tint_last = 0.0}
	for i in range(1, pts.size()):
		var p: Array = pts[i]
		var size: float = p[2] * GHOST_LINES
		fl.ghosts.append({tex = _tex(o, int(p[0])), k = float(p[1]), half = Vector2(size * WIDE, size),
				f1 = 1.0 - p[4] * DEG, f2 = 1.0 - p[5] * DEG})
	return fl


func _tex(o: Dictionary, i: int) -> Texture2D:
	var t: Array = o.textures
	return textures.get(int(t[i]), null) if i >= 0 and i < t.size() else null


## Create the sprites (a CanvasLayer over the 3D view) and the visibility probe under `parent`.
func bind(parent: Node) -> void:
	for sn in snows:
		sn.mm = _snow_mesh(parent, sn)
	for f in falls:
		for pt in f.pts:
			pt.mm = _snow_mesh(parent, {count = pt.pieces.size(), tex = pt.tex, mix = true})
	for vx in vortices:
		for kd in vx.kinds:
			kd.mesh = _quad_mesh(parent, kd.tex, true)
	for sh in sheets:
		sh.mesh = _quad_mesh(parent, sh.tex, true)
	for pe in petals:
		pe.mesh = _quad_mesh(parent, pe.tex, true)
		pe.shadow_mesh = _quad_mesh(parent, pe.tex, true)
	for wp in wisps:
		wp.mm = _snow_mesh(parent, {count = wp.w.size(), tex = wp.tex, grid = WISP_GRID})
		wp.tail_mm = _snow_mesh(parent, {count = wp.tails.size(), tex = wp.tex, grid = WISP_GRID})
	for ff in fireflies:
		ff.mm = _snow_mesh(parent, {count = ff.parts.size(), tex = ff.tex})
	if breath:
		breath.mm = _snow_mesh(parent, {count = StageBreath.PUFFS, tex = breath.tex, mix = true})
	for gr in grass:
		gr.mesh = _quad_mesh(parent, gr.tex, true)
	for cs in cascades:
		cs.streak_mesh = _quad_mesh(parent, cs.tex[1])
		cs.ring_mm = _snow_mesh(parent, {count = cs.rings.size(), tex = cs.tex[0], grid = StageCascade.GRID})
	if water:
		water.wave_mesh = _quad_mesh(parent, water.tex[0])
		water.ripple_mesh = _quad_mesh(parent, water.tex[2])
		water.drop_mm = _snow_mesh(parent, {count = StageSplash.SPRITE_CAP, tex = water.tex[1]})
	if not splash.is_empty():
		splash.mm_mix = _snow_mesh(parent, {count = SHOT_SPRITES, tex = splash.shot_tex, mix = true})
		splash.mm_add = _snow_mesh(parent, {count = SHOT_SPRITES, tex = splash.shot_tex})
		splash.spray_mm = _snow_mesh(parent, {count = SPRAY_CAP, tex = splash.spray_tex})
	for rn in rains:
		rn.mesh = _quad_mesh(parent, rn.tex)
		rn.splash_mesh = _quad_mesh(parent, rn.splash_tex)
	for f in flipbooks:
		f.mesh = _quad_mesh(parent, f.tex, true)
	for c in lightning:
		c.mesh = _quad_mesh(parent, c.tex[0], false, LGT_SHADER)
		c.cloud_mesh = _quad_mesh(parent, c.tex[1], false, LGT_SHADER)
		c.spark_mm = _snow_mesh(parent, {count = 1, tex = c.tex[2]})
		c.bit_mm = _snow_mesh(parent, {count = LGT_BITS, tex = c.tex[2]})
	if flares.is_empty():
		return
	layer = CanvasLayer.new()
	parent.add_child(layer)
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	for fl in flares:
		fl.sun_sprite = _sprite(fl.tex, add)
		for g in fl.ghosts:
			g.sprite = _sprite(g.tex, add)
	probe = SubViewport.new()
	probe.size = Vector2i(PROBE, PROBE)
	probe.mesh_lod_threshold = 0.0                  # every model whole, as the root viewport (project.godot)
	probe.transparent_bg = true
	probe.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	probe_cam = Camera3D.new()
	probe_cam.projection = Camera3D.PROJECTION_FRUSTUM
	probe.add_child(probe_cam)
	parent.add_child(probe)


## `count` world billboards of `tex` (draw type 5) for another system (FighterFx, FighterSprites); `mix` = (Cs - Cd) As + Cd,
## else additive; `grid` = the UV table's cells (columns, rows); `mirror` = draw type 22; `near_fade` = their float colours' fade
## (draw types 5 / 22; draw type 3 has none).  They draw after the stage's layers (EFFECT_PRIORITY), unlike the stage's own
## snow, rain and sparks, which are part of it.
func billboards(parent: Node, tex: Texture2D, count: int, mix: bool, grid := Vector2.ONE,
		mirror := false, near_fade := true) -> MultiMeshInstance3D:
	var mi := _snow_mesh(parent, {count = count, tex = tex, mix = mix, grid = grid, mirror = mirror})
	var mat := mi.material_override as ShaderMaterial
	mat.render_priority = EFFECT_PRIORITY
	mat.set_shader_parameter("near_fade", near_fade)
	return mi


func _snow_mesh(parent: Node, sn: Dictionary) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = QuadMesh.new()
	mm.instance_count = sn.count
	for i in sn.count:
		mm.set_instance_color(i, Color(1, 1, 1, 0))
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = _blended(BILLBOARD_SHADER.replace("NEAR_FADE_W", "%.1f" % GsDepth.NEAR_FADE), sn.get("mix", false))
	mat.shader = sh
	mat.set_shader_parameter("tex", sn.tex)
	mat.set_shader_parameter("grid", sn.get("grid", Vector2.ONE))
	mat.set_shader_parameter("mirror", sn.get("mirror", false))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	mi.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
	parent.add_child(mi)
	return mi


## An additive shader's code, `mix`: with the blend (Cs - Cd) As + Cd instead.
static func _blended(code: String, mix: bool) -> String:
	return GsDepth.with_funcs(code.replace("blend_add", "blend_mix").replace("gs_added(", "gs_mixed(") if mix else code)


func _quad_mesh(parent: Node, tex: Texture2D, mix := false, code := RAIN_SHADER) -> MeshInstance3D:
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = _blended(code, mix)
	mat.shader = sh
	mat.set_shader_parameter("tex", tex)
	var mi := MeshInstance3D.new()
	mi.mesh = ArrayMesh.new()
	mi.material_override = mat
	mi.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
	parent.add_child(mi)
	return mi


func _sprite(tex: Texture2D, mat: Material) -> Sprite2D:
	var sp := Sprite2D.new()
	sp.texture = tex
	sp.material = mat
	sp.visible = false
	layer.add_child(sp)
	return sp


## One frame: the controllers read last frame's visibility, then the sprites follow; finally the probe is aimed for this frame.
## `inverse` = the instance motion's M^-1 (identity without one).
func step(dt: float, camera: Camera3D, inverse := Transform3D.IDENTITY, wind: StageWind = null,
		floor_at := Callable(), mid := Vector3.ZERO) -> void:
	centre = mid
	for sn in snows:
		snow_step(sn, camera, wind, floor_at)
	for rn in rains:
		rain_step(rn, camera, floor_at)
	for wp in wisps:
		wisp_step(wp, camera.global_position)
	for f in falls:
		fall_step(f, camera.global_transform, dt)
	for vx in vortices:
		vortex_step(vx, camera.global_transform, dt)
	for ff in fireflies:
		firefly_step(ff, camera.global_transform, wind)
	for sh in sheets:
		sheet_step(sh, camera.global_transform, dt, inverse)
	flipbook_step(camera.global_transform, dt)
	for pe in petals:
		if not pe.warmed:
			pe.warmed = true
			for i in pe.warm:
				petal_step(pe, camera.global_transform, dt, wind, false)
		petal_step(pe, camera.global_transform, dt, wind, true)
	frame += 1
	if flares.is_empty():
		return
	var view := camera.get_viewport().get_visible_rect().size
	for fl in flares:
		fl.raw = _read_probe() if _probe_on else 0.0
		if fl.raw == 0.0 and fl.vis < VIS_FLOOR:
			fl.vis = 0.0
		else:
			fl.vis += (fl.raw - fl.vis) * fl.rate
		fl.tint = flare_tint(fl.tint, fl.raw * fl.tint_scale, fl.tint_last)
		fl.tint_last = fl.raw * fl.tint_scale
		tint = fl.tint
		var world: Vector3 = inverse * fl.sun
		var px := _project(camera, world, view)
		fl.prev_px = fl.sun_px
		if px.x == px.x:
			fl.sun_px = Vector2(px.x, px.y)
		_sun_sprite(fl, dt, view)
		for g in fl.ghosts:
			_ghost(fl, g, view)
		_aim_probe(camera, world, px, view)


## FUN_0015ac70: the flare's screen tint after a frame, towards TINT x `v` (the raw visibility x the record's `a`): fast while v
## rises above the frame before's `last`, else by TINT_FALL a channel.
static func flare_tint(now: Color, v: float, last: float) -> Color:
	var to := TINT * v
	if v > last:
		return now.lerp(to, TINT_RISE)
	return now + (to - now) * TINT_FALL


## Screen position (640 x 448 pixels) and view depth of a world point; NAN when it is behind the camera.
func _project(camera: Camera3D, p: Vector3, view: Vector2) -> Vector3:
	var depth := -(camera.global_transform.affine_inverse() * p).z
	if depth <= NEAR_W:
		return Vector3(NAN, NAN, NAN)
	var s := BoutCamera.gs_screen(camera, p, view)
	return Vector3(s.x, s.y, depth)


func _sun_sprite(fl: Dictionary, dt: float, view: Vector2) -> void:
	var sp: Sprite2D = fl.sun_sprite
	sp.visible = fl.vis != 0.0
	if not sp.visible:
		return
	var a_s := sun_alpha_scale(fl.vis)
	fl.turn = sun_turn(fl.turn, fl.prev_px - CENTRE, fl.sun_px - CENTRE, dt)
	fl.spin = fposmod(fl.spin + SPIN, 1.0)
	_place(sp, fl.sun_px, fl.half * a_s.y, fl.turn + fl.spin, a_s.x, view)


func _ghost(fl: Dictionary, g: Dictionary, view: Vector2) -> void:
	var sp: Sprite2D = g.sprite
	sp.visible = fl.vis != 0.0
	if not sp.visible:
		return
	var to_centre: Vector2 = CENTRE - fl.sun_px
	var a_s := ghost_alpha_scale(fl.vis, to_centre.length(), g.f1, g.f2)
	_place(sp, fl.sun_px + to_centre * g.k, g.half * a_s.y, 0.0, a_s.x, view)


## FUN_0015a4e0: (alpha, scale) of the sun sprite for the smoothed visibility v (sines in turns).
static func sun_alpha_scale(v: float) -> Vector2:
	if v > 0.5:
		return Vector2(v, 1.0)
	return Vector2(sin((v * 0.5 + 0.75) * TAU) * 0.5 + 0.5, sin(v * 0.5 * TAU) * 0.75 + 0.25)


## FUN_0015a4e0: the sun sprite's turn follows 0.3 x the signed angle (turns) the sun moved about the screen centre, at most
## dt / 4 a frame; `a` / `b` = last / this frame's sun relative to the centre.
static func sun_turn(turn: float, a: Vector2, b: Vector2, dt: float) -> float:
	var u := a.normalized()
	var w := b.normalized()
	var c := u.dot(w)
	if c <= -0.999999 or c >= 0.999999:
		return turn
	var ang := acos(c) / TAU
	if u.cross(w) > 0.0:
		ang = -ang
	var lim := dt * 0.25
	return wrapf(turn - clampf(ang * TURN_FACTOR, -lim, lim), 0.0, 1.0)


## FUN_0015a128: (alpha, scale) of a ghost, d = the sun's distance from the screen centre (pixels).
static func ghost_alpha_scale(v: float, d: float, f1: float, f2: float) -> Vector2:
	var a := 0.0
	if d < GHOST_NEAR:
		a = v
	elif d <= GHOST_FAR:
		a = v * (1.0 - f2 * (d - GHOST_NEAR) / (GHOST_FAR - GHOST_NEAR))
	var s := GHOST_SCALE_MIN
	if d < GHOST_NEAR:
		s = 1.0
	elif d <= GHOST_SCALE_FAR:
		s = (1.0 - (d - GHOST_NEAR) / (GHOST_SCALE_FAR - GHOST_NEAR)) * (1.0 - GHOST_SCALE_MIN) + GHOST_SCALE_MIN
	return Vector2(a, 1.0 - (1.0 - s) * f1)


## A sprite of half size `half` (640 x 448 units) centred at `at`, turned by `turns`, alpha `a` (colour 1, additive), both x the
## context's brightness as every sprite's (GsDepth.brightness).
func _place(sp: Sprite2D, at: Vector2, half: Vector2, turns: float, a: float, view: Vector2) -> void:
	var k := view / SCREEN
	sp.position = at * k
	sp.rotation = turns * TAU
	if sp.texture:
		sp.scale = half * 2.0 * k / sp.texture.get_size()
	var b := GsDepth.brightness
	sp.modulate = Color(b, b, b, clampf(a, 0.0, 1.0) * b)


## Aim the probe camera at the 8 x 8 pixel block (of the 640 x 448 frame) around the sun; off when the block leaves the frame.
func _aim_probe(camera: Camera3D, sun: Vector3, px: Vector3, view: Vector2) -> void:
	_probe_on = DisplayServer.get_name() != "headless" and px.x == px.x and PROBE_BOUNDS.has_point(Vector2(px.x, px.y) - Vector2(PROBE, PROBE) * 0.5)   # a headless run draws nothing to read back
	probe.render_target_update_mode = SubViewport.UPDATE_ALWAYS if _probe_on else SubViewport.UPDATE_DISABLED
	if not _probe_on:
		return
	var near := camera.near
	var half_h := near * tan(deg_to_rad(camera.fov) * 0.5)
	var half_w := half_h * view.x / view.y
	var ndc := Vector2(px.x / SCREEN.x * 2.0 - 1.0, 1.0 - px.y / SCREEN.y * 2.0)
	probe_cam.global_transform = camera.global_transform
	probe_cam.set_frustum(2.0 * half_h * PROBE / SCREEN.y, Vector2(ndc.x * half_w, ndc.y * half_h), near, maxf(px.z / (1.0 + Z_TOLERANCE), near * 2.0))


## Share of the probe's texels where nothing nearer than the threshold was drawn (last rendered frame).
func _read_probe() -> float:
	var img := probe.get_texture().get_image()
	if img == null:
		return 0.0
	var free := 0
	for y in img.get_height():
		for x in img.get_width():
			free += int(img.get_pixel(x, y).a == 0.0)
	return float(free) / float(img.get_width() * img.get_height())


## FUN_002e73c8 on one particle system (one frame).  Positions are kept in the world; the tests use the camera frame
## (engine axes: x left, y up, z forward), `cam_of(p)`.
func snow_step(sn: Dictionary, camera: Camera3D, wind: StageWind, floor_at: Callable) -> void:
	var cam := camera.global_transform
	var inv := cam.affine_inverse()
	var ty := tan(deg_to_rad(camera.fov) * 0.5)
	var vp := camera.get_viewport().get_visible_rect().size
	var tx := ty * vp.x / vp.y
	var n: int = sn.count
	var b: float = sn.b
	sn.r1 = rng.libc_float()                                     # the frame's two numbers, stepped 1 / n a flake
	sn.r2 = rng.libc_float()
	for i in n:
		if stage_id == SNOW_SPIN_STAGE:
			sn.turn[i] = fmod(sn.turn[i] + SNOW_SPIN, 1.0)
		var respawn := false
		if not sn.on[i]:
			sn.on[i] = true
			respawn = true
		sn.r1 = fmod(sn.r1 + 1.0 / n, 1.0)
		sn.r2 = fmod(sn.r2 + 1.0 / n, 1.0)
		sn.p[i] += sn.v[i]
		var m := 1.0
		if stage_id == SNOW_SHIMMER_STAGE:
			var p: Vector3 = sn.p[i]
			m = sin((p.y - floorf(p.y)) * TAU) * 0.25 + sin(fmod(p.x * 2.6999998, 1.0) * TAU) * 0.25 + 0.5
		var c := _cam_of(inv, sn.p[i])
		if (frame + i) & 3 == 0:
			var p: Vector3 = sn.p[i]
			if p.y < SNOW_FLOOR_Y and floor_at.is_valid():
				var f: float = floor_at.call(p.x, p.z)
				sn.fade[i] = clampf((p.y - SNOW_EDGE - f) * 2.5, 0.0, 1.0)
				if p.y <= f:
					respawn = true
			if sn.r1 < 0.5 and wind:
				sn.v[i] += wind.sample(p) * (sn.r1 * SNOW_WIND)
			if c.z > SNOW_FAR or absf(c.x) > c.z * tx + SNOW_EDGE or absf(c.y) > c.z * ty + SNOW_EDGE:
				respawn = true
		if respawn:
			c = snow_spawn((frame + i) % 5, sn.r1, sn.r2, tx, ty)
			sn.p[i] = cam * Vector3(-c.x, c.y, -c.z)
			var r := [rng.libc_float(), rng.libc_float(), rng.libc_float()]   # (r + r - 1) x the spread, x, y, z in turn
			sn.v[i] = Vector3((r[0] + r[0] - 1.0) * -b / 60.0, -b / 60.0 + (r[1] + r[1] - 1.0) * -b / 120.0,
					(r[2] + r[2] - 1.0) * -b / 60.0)
			sn.fade[i] = 1.0
		var a := minf(m, sn.fade[i])
		if SNOW_FAR - SNOW_FADE < c.z:
			a = minf(a, (SNOW_FAR - c.z) / SNOW_FADE)
		elif c.z < 1.0:
			a = minf(a, c.z)
		var mm: MultiMesh = (sn.mm as MultiMeshInstance3D).multimesh if sn.mm else null
		if mm:
			mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, sn.p[i]))
			mm.set_instance_color(i, Color(1, 1, 1, clampf(a, 0.0, 1.0)))
			mm.set_instance_custom_data(i, Color(SNOW_HALF, SNOW_HALF, sn.turn[i], 0))


static func _cam_of(inv: Transform3D, p: Vector3) -> Vector3:
	var g := inv * p
	return Vector3(-g.x, g.y, -g.z)


## FUN_002e73c8: the respawn point in the camera frame on face `k` (0 top, 1 right, 2 bottom, 3 left, 4 the far plane).
static func snow_spawn(k: int, r1: float, r2: float, tx: float, ty: float) -> Vector3:
	var z := r1 * SNOW_FAR
	match k:
		0:
			return Vector3((r2 - 0.5) * SNOW_FAR, z * ty + SNOW_GAP, z)
		1:
			return Vector3(z * tx + SNOW_GAP, r2 * -0.5 * SNOW_FAR, z)
		2:
			return Vector3((r2 - 0.5) * SNOW_FAR, -z * ty - SNOW_GAP, z)
		3:
			return Vector3(-z * tx - SNOW_GAP, (r2 - 0.5) * SNOW_FAR, z)
	return Vector3(2.0 * (r1 - 0.5) * SNOW_FAR * tx, 2.0 * (r2 - 0.5) * SNOW_FAR * ty, SNOW_FAR)


## FUN_002ec960 + FUN_002ed728 on one rain object (one frame).
func rain_step(rn: Dictionary, camera: Camera3D, floor_at: Callable) -> void:
	var cam := camera.global_transform
	var inv := cam.affine_inverse()
	var ty := tan(deg_to_rad(camera.fov) * 0.5)
	var vp := camera.get_viewport().get_visible_rect().size
	var tx := ty * vp.x / vp.y
	var d: Vector3 = rn.d
	var e1: Vector3 = d * rn.len
	var side: Vector3 = (-cam.basis.z).cross(d) * rn.w
	var n: int = rn.count
	rn.r1 = rng.libc_float()                                     # the frame's two numbers, stepped 1 / n a drop
	rn.r2 = rng.libc_float()
	for s in rn.splashes:                                        # FUN_002ed728
		if s.on:
			s.h += rn.grow
			s.a -= 1.0 / RAIN_SPLASH_LIFE
			s.on = s.a > 0.0
	for i in n:
		rn.r1 = fmod(rn.r1 + 1.0 / n, 1.0)
		rn.r2 = fmod(rn.r2 + 1.0 / n, 1.0)
		rn.p[i] += d * rn.speed
		var p: Vector3 = rn.p[i]
		var c := _cam_of(inv, p)
		var respawn := false
		if (frame + i) & 3 == 0:
			if c.z > SNOW_FAR or absf(c.x) > c.z * tx + SNOW_EDGE or absf(c.y) > c.z * ty + SNOW_EDGE:
				respawn = true
			else:
				var low := p + e1
				if low.y < SNOW_FLOOR_Y and floor_at.is_valid():
					var f: float = floor_at.call(low.x, low.z)
					if low.y <= f:
						respawn = true
						_splash(rn, Vector3(low.x, f, low.z))
		if respawn:
			c = snow_spawn((frame + i) % 5, rn.r1, rn.r2, tx, ty)
			rn.p[i] = cam * Vector3(-c.x, c.y, -c.z)
		var a := 1.0
		if SNOW_FAR - SNOW_FADE < c.z:
			a = minf(1.0, (SNOW_FAR - c.z) / SNOW_FADE)
		elif c.z < RAIN_NEAR:
			a = minf(1.0, c.z / RAIN_NEAR)
		rn.a[i] = a
	if rn.mesh:
		var quads := []
		for i in n:
			var p: Vector3 = rn.p[i]
			quads.append([p, p + e1, p + side, p + e1 + side, rn.a[i]])
		_fill(rn.mesh, quads)
		quads = []
		for s in rn.splashes:
			if s.on:
				var c: Vector3 = s.c
				var h: float = s.h
				quads.append([c + Vector3(-h, 0, -h), c + Vector3(h, 0, -h), c + Vector3(-h, 0, h), c + Vector3(h, 0, h), s.a])
		_fill(rn.splash_mesh, quads)


## FUN_002ed638: the first free splash starts at `at`.
func _splash(rn: Dictionary, at: Vector3) -> void:
	for s in rn.splashes:
		if not s.on:
			s.on = true
			s.c = at
			s.h = rn.splash
			s.a = 1.0
			return


## Quads {v0, v1, v2, v3 (UV (0,0) (0,1) (1,0) (1,1)), alpha} -> the mesh's one surface.
static func _fill(mi: MeshInstance3D, quads: Array) -> void:
	var am := mi.mesh as ArrayMesh
	am.clear_surfaces()
	if quads.is_empty():
		return
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var col := PackedColorArray()
	var idx := PackedInt32Array()
	for q in quads:
		var b := v.size()
		var c := GsDepth.stored(Color(1, 1, 1, clampf(q[4], 0.0, 1.0)))
		for k in 4:
			v.append(q[k])
			col.append(c)
		uv.append_array([Vector2(0, 0), Vector2(0, 1), Vector2(1, 0), Vector2(1, 1)])
		idx.append_array([b, b + 1, b + 2, b + 2, b + 1, b + 3])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_COLOR] = col
	arr[Mesh.ARRAY_INDEX] = idx
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)


## FUN_002e8208 (one frame of the wisps, frame step 1) and FUN_002e8a68 (their tails); `cam` = the camera position.
func wisp_step(wp: Dictionary, cam: Vector3) -> void:
	var ws: Array = wp.w
	for i in ws.size():
		var w: Dictionary = ws[i]
		var ph: Vector4 = w.ph
		var per: Vector4 = w.per
		var sw := _sin_t(ph.w / per.w)
		var off := Vector3((_sin_t(ph.x / per.x) * 0.75 + sw * 0.25) * w.amp.x, (_sin_t(ph.y / per.y) * 0.5 + sw * 0.5) * w.amp.y,
				(_sin_t(ph.z / per.z) * 0.75 + sw * 0.25) * w.amp.z)
		w.p = w.base + off
		if (w.p - centre).dot(cam - centre) > 0.0:
			w.fade = maxf(w.fade - WISP_FADE, 0.0)
		else:
			w.fade = minf(w.fade + WISP_FADE, 1.0)
		ph = Vector4(fmod(ph.x + 1.0, per.x), fmod(ph.y + 1.0, per.y), fmod(ph.z + 1.0, per.z), ph.w + 1.0)
		if ph.w > per.w:
			ph.w -= per.w
			per.w = (rng.libc_float() * 600.0 + 370.0) * (w.amp.x + w.amp.y + w.amp.z) * 0.33299997
			w.per = per
		w.ph = ph
	if int(wp.t_cell) > 2:
		wp.t_cell -= 2.0
		wp.cell = (wp.cell + 1) % 8
	if wp.t_tail > WISP_TAIL_EVERY:
		wp.t_tail -= WISP_TAIL_EVERY
		for w in ws:
			if w.fade > 0.0:
				_tail(wp, w.p, w.fade / 1.05)
	wp.t_tail += 1.0
	wp.t_cell += 1.0
	for t in wp.tails:                                   # FUN_002e8a68
		if not t.on:
			continue
		t.age += 1
		if t.age >= WISP_TAIL_LIFE:
			t.on = false
		elif t.cell & 7 != (t.age >> 2) & 7:
			t.cell += 1
			if t.cell & 7 == 0:
				t.cell = (rng.rand() % 3) * 8 + 8
				t.half = 0.125 * 0.79999995
				t.a *= 0.5
				t.flip = (rng.rand() & 1) | (2 if rng.rand() & 1 else 0)
	var mm: MultiMesh = (wp.mm as MultiMeshInstance3D).multimesh if wp.mm else null
	if mm:
		for i in ws.size():
			mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, ws[i].p))
			mm.set_instance_color(i, Color(1, 1, 1, ws[i].fade / 1.05))
			mm.set_instance_custom_data(i, Color(WISP_HALF.x, WISP_HALF.y, 0, wp.cell))
		mm = (wp.tail_mm as MultiMeshInstance3D).multimesh
		for i in wp.tails.size():
			var t: Dictionary = wp.tails[i]
			mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, t.p))
			mm.set_instance_color(i, Color(1, 1, 1, t.a if t.on else 0.0))
			mm.set_instance_custom_data(i, Color(t.half, t.half, 0, t.cell + 256 * t.flip))


## FUN_002e8cb0: the first free tail sprite starts at `p` with alpha `a`.
func _tail(wp: Dictionary, p: Vector3, a: float) -> void:
	for t in wp.tails:
		if not t.on:
			t.on = true
			t.p = p
			t.age = 0
			t.cell = (rng.rand() % 3) * 8 + 8
			t.half = WISP_TAIL_HALF
			t.a = a
			t.flip = rng.rand() & 1
			return


static func _sin_t(x: float) -> float:
	return sin(x * TAU)


## FUN_0015c008 (the controller) and FUN_0015c408 (its points) for one frame of `dt` seconds.
func fall_step(f: Dictionary, cam: Transform3D, dt: float) -> void:
	var idle: bool = f.pts.all(func(pt: Dictionary) -> bool: return pt.live == 0)
	if idle:
		f.wait -= dt
		if f.wait < 0.0:
			var v := cam.affine_inverse() * (f.c as Vector3)
			var d := Vector3(-v.x, 0.0, -v.z).normalized()          # engine view axes, y dropped
			if f.cos <= d.z:
				_fall_arm(f)
				for pt in f.pts:
					_fall_start(f, pt)
	var bottom: float = f.c.y - f.size.y * 0.5
	for pt in f.pts:
		for q in pt.pieces:
			if not q.on and q.a == 0.0:
				continue
			q.p.y += q.v
			q.turn += q.spin
			if q.p.y <= 0.0 or bottom <= q.p.y:
				if q.a > 0.0:
					q.a -= dt * FALL_FADE
					if q.a < 0.0:
						q.a = 0.0
						q.on = false
						pt.live -= 1
			elif q.a < 1.0:
				q.a = minf(q.a + dt * FALL_FADE, 1.0)
		var mm: MultiMesh = (pt.mm as MultiMeshInstance3D).multimesh if pt.mm else null
		if mm:
			for i in pt.pieces.size():
				var q: Dictionary = pt.pieces[i]
				mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, q.p))
				mm.set_instance_color(i, Color(1, 1, 1, q.a if q.on else 0.0))
				mm.set_instance_custom_data(i, Color(q.half.x, q.half.y, q.turn, 256 * q.flip))


## FUN_0015c408, state 0: start `n (0.8 + 0.2 r)` pieces of one point (frame steps use dt = 1 / 60).
func _fall_start(f: Dictionary, pt: Dictionary) -> void:
	var dt := 1.0 / FPS
	var k := int(pt.pieces.size() * (rng.tt_float() * 0.19999999 + 0.79999995))
	pt.live = k
	for i in pt.pieces.size():
		var q: Dictionary = pt.pieces[i]
		q.on = i < k
		q.a = 0.0
		if not q.on:
			continue
		q.p = f.c + f.size * Vector3(rng.tt_float() - 0.5, rng.tt_float() - 0.5, rng.tt_float() - 0.5)
		q.v = -pt.speed * (rng.tt_float() * 0.19999999 + 0.9) * dt
		q.half = pt.half * (rng.tt_float() * 0.19999999 + 0.9)
		q.flip = 0
		if pt.flip & 1 and rng.tt_int() & 0x800:
			q.flip |= 1
		if pt.flip & 2 and rng.tt_int() & 0x200:
			q.flip |= 2
		if pt.spin > 0.0:
			q.turn = rng.tt_float()
			q.spin = pt.spin * dt * (rng.tt_float() * 0.19999999 + 0.79999995) * (1.0 if rng.tt_int() & 0x100 else -1.0)
		else:
			q.turn = pt.spin
			q.spin = 0.0


## FUN_0015dca8 (the vortex centre) and FUN_0015e248 (its leaves), one frame of `dt` seconds.
func vortex_step(vx: Dictionary, cam: Transform3D, dt: float) -> void:
	vx.timer -= dt
	if vx.timer < 0.0:
		vx.timer = VORTEX_RETARGET
		var t: Variant = vortex_target(cam, vx.p.y, rng)
		if t != null:
			vx.target = t
	var v: Vector3 = vx.v
	v += -v.length() * VORTEX_K * v.normalized() + (vx.target - vx.p).normalized() * (vx.a * VORTEX_PULL * VORTEX_K)
	vx.v = v
	vx.p += v * dt
	vortex_target(cam, vx.p.y, rng)                     # FUN_0015dca8 picks once more every frame into a local it drops
	var c: Vector3 = vx.p
	var axis: Vector3 = vx.axis
	var inv := cam.affine_inverse()
	for kd in vx.kinds:
		var tris := []
		for q in kd.leaves:
			if q.state == 0:                                          # spawn (the limit is 200 a point)
				var h: float = vx.sy * 0.75 + vx.sy * 0.25 * rng.tt_float()
				var ang := rng.tt_float() * TAU
				var rad: float = vx.sz + (vx.rin_top - vx.sz) * rng.tt_float() * 0.5
				q.p = c + axis * h + Vector3(cos(ang) * rad, 0.0, sin(ang) * rad)
				q.p.y = c.y + h
				q.speed = kd.speed * (rng.tt_float() * 0.19999999 + 0.9)
				q.sink = kd.sink * (rng.tt_float() * 0.19999999 + 0.9)
				var sp := Vector3(kd.spin.x * (rng.tt_float() + 1.0) * 0.5, kd.spin.y * (rng.tt_float() + 1.0) * 0.5,
						kd.spin.z * (rng.tt_float() + 1.0) * 0.5)
				var bits := rng.tt_int()
				if bits & 1:
					sp.x = -sp.x
				if bits & 2:
					sp.y = -sp.y
				if bits & 3:
					sp.z = -sp.z
				q.spin = sp * dt
				q.rot = Basis.IDENTITY
				q.size = (rng.tt_float() * 0.5 + 0.7) * vx.b
				q.state = 1
				q.a = 0.0
				q.t = 0.0
			var rel: Vector3 = q.p - c
			var h2 := rel.y
			var flat := rel - axis * h2
			var r := flat.length()
			flat = flat.rotated(axis, -(q.speed * dt) / (r * TAU) * TAU) if r > 0.0 else flat
			var hf: float = h2 / vx.sy
			var rout: float = hf * (vx.rin_top - vx.rout_top) + vx.rout_top
			var rin: float = hf * (vx.sz - vx.sx) + vx.sx
			var r2 := r
			if rout < r:
				r2 = r - 0.099999994 * dt
			elif rin < r:
				r2 = r - (0.099999994 * dt + (0.29999998 * dt - 0.099999994 * dt) * (r - rout) / (rin - rout))
			if r > 0.0:
				flat *= r2 / r
			var hn := maxf(h2 - q.sink * dt, vx.b * 0.5)
			var np2: Vector3 = c + flat + axis * hn
			var vel: Vector3 = np2 - q.p
			q.p = np2
			match q.state:
				1:
					q.a = minf(q.a + dt * 0.5, 1.0)
					if q.a >= 1.0:
						q.state = 2
				2:
					if q.p.y < c.y + vx.b * 0.5 + 0.005:
						q.state = 3
				3:
					q.t += dt
					if r2 <= vx.sx or vel.length() < dt * 0.049999997 or q.t >= 3.0:
						q.a -= dt
						if q.a <= 0.0:
							q.state = 0
							continue
			q.rot = Basis.from_euler(q.spin * TAU) * q.rot
			q.sv = q.sv.lerp(vel, 0.19999999)
			var depth: float = -(inv * (q.p as Vector3)).z
			if depth < 1.0:
				continue
			var a: float = q.a if depth >= 2.5 else q.a * (depth - 1.0) / 1.5
			var sv: Vector3 = q.sv
			var f: Vector3 = sv.normalized() if sv.length() > 1e-9 else Vector3.FORWARD
			var xa: Vector3 = Vector3.UP.cross(f).normalized() if absf(f.y) < 0.99899995 else Vector3.RIGHT
			var ya: Vector3 = f.cross(xa)
			var frame3: Basis = Basis(xa, ya, f) * (q.rot as Basis)
			var tri := []
			for k in 3:
				tri.append(q.p + frame3 * (LEAF[k] * q.size))
			tri.append(a)
			tris.append(tri)
		_fill_tris(kd.mesh, tris)


## FUN_0015d988: a random one of the fan points ahead of the camera that lie within 8 m of the origin (height y): a TT800
## word's unsigned remainder (`divu`) over the n such points.  With no point within reach the game divides by 0 and its walk
## over the fan finds none: the word is drawn, the target stays (null) [C disassembly 0x15dbd0 .. 0x15dc68].
static func vortex_target(cam: Transform3D, y: float, r: GameRng) -> Variant:
	var fwd := -cam.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var ok := []
	for e in VORTEX_FAN:
		var d := fwd.rotated(Vector3.UP, e.x / 12.0 * TAU) * e.y
		var p := Vector3(cam.origin.x + d.x, y, cam.origin.z + d.z)
		if Vector2(p.x, p.z).length() < VORTEX_REACH:
			ok.append(p)
	var word := r.tt_int()
	return ok[word % ok.size()] if not ok.is_empty() else null


## Triangles {v0, v1, v2 (UV (0,0) (1,0) (0,1)), alpha} -> the mesh's one surface.
static func _fill_tris(mi: MeshInstance3D, tris: Array) -> void:
	if mi == null:
		return
	var am := mi.mesh as ArrayMesh
	am.clear_surfaces()
	if tris.is_empty():
		return
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var col := PackedColorArray()
	for t in tris:
		var c := GsDepth.stored(Color(1, 1, 1, clampf(t[3], 0.0, 1.0)))
		for k in 3:
			v.append(t[k])
			uv.append(LEAF_UV[k])
			col.append(c)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_COLOR] = col
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)


## FUN_002879c0 + FUN_00287db8: one frame of a wave sheet; `inverse` = the scene's instance motion M^-1.
func sheet_step(sh: Dictionary, cam: Transform3D, dt: float, inverse := Transform3D.IDENTITY) -> void:
	sh.t += dt
	if sh.t > sh.period:
		sh.t = 0.0
		var k := rng.libc_float() * 0.75 + 0.75
		sh.rh = sh.gh * k
		sh.rw = sh.gw * k
		sh.w = 0.0
		sh.h = 0.0
		sh.a = sh.alpha0
		sh.y = sh.base_y
		sh.scroll = sh.scroll0
	if sh.rise < sh.t:
		if sh.a > 0.0:
			sh.a -= sh.fade * dt
			var u: float = sh.t - sh.rise
			sh.y = sh.base_y - u * SHEET_GRAVITY * u
			sh.h += sh.rh * 0.5 * dt
			sh.scroll -= sh.scroll * 0.049999997
	else:
		sh.h += sh.rh * dt
		sh.w += sh.rw * dt
	if sh.a > 0.0:
		sh.uv = Vector2(fmod(sh.uv.x + sh.scroll.x * dt, 1.0), fmod(sh.uv.y + sh.scroll.y * dt, 1.0))
	var f: Transform3D = sh.frame
	f.origin.y = sh.y
	var world := inverse * f
	var tris := []
	if sh.a > 0.0 and (-cam.basis.z).dot(world.origin.normalized()) >= SHEET_FACING:
		var w: float = sh.w
		var h: float = sh.h
		var v := [Vector3(0, 0, -h), Vector3(w * 0.70711, 0, -h * 0.70711), Vector3.ZERO, Vector3(w, 0, 0),
				Vector3(w * 0.70711, 0, h * 0.70711), Vector3.ZERO, Vector3(0, 0, h)]
		var rep: Vector2 = sh.rep
		var uvs := [Vector2(0, 0), Vector2(rep.x * 0.70711, rep.y * 0.146445), Vector2(0, rep.y * 0.5), Vector2(rep.x, rep.y * 0.5),
				Vector2(rep.x * 0.70711, rep.y * 0.85355496), Vector2(0, rep.y * 0.5), Vector2(0, rep.y)]
		var al := [0.0, 0.0, sh.a, 0.0, 0.0, sh.a, 0.0]
		for t in [[0, 1, 2], [1, 2, 3], [2, 3, 4], [4, 5, 6]]:
			var tri := []
			for k in t:
				tri.append([world * (v[k] as Vector3), (uvs[k] as Vector2) + sh.uv, al[k]])
			tris.append(tri)
	_fill_uv_tris(sh.mesh, tris)


## Triangles of [position, uv, alpha] vertices -> the mesh's one surface.
## The triangles `tris` ([position, uv, alpha] a vertex, a fourth element the Z scale: UV2.x = it less 1, RAIN_SHADER) as
## `mi`'s mesh.
static func _fill_uv_tris(mi: MeshInstance3D, tris: Array) -> void:
	if mi == null:
		return
	var am := mi.mesh as ArrayMesh
	am.clear_surfaces()
	if tris.is_empty():
		return
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var col := PackedColorArray()
	for t in tris:
		for e in t:
			v.append(e[0])
			uv.append(e[1])
			uv2.append(Vector2(float(e[3]) - 1.0 if e.size() > 3 else 0.0, 0.0))
			col.append(GsDepth.stored(Color(1, 1, 1, clampf(e[2], 0.0, 1.0))))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_TEX_UV2] = uv2
	arr[Mesh.ARRAY_COLOR] = col
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)


## FUN_001647f8 (the spawner) and FUN_00163478 / FUN_00163d18 (petals and shadows), one frame; `draw` fills the meshes.
func petal_step(pe: Dictionary, cam: Transform3D, dt: float, wind: StageWind, draw: bool) -> void:
	if pe.live.size() < pe.limit and rng.mt_float() < 0.32999998 and not pe.pairs.is_empty():
		pe.live.append(_petal_new(petal_spawn(pe.pairs, cam, rng), wind))
	var tris := []
	var shadows := []
	for q in pe.live.duplicate():
		var w: Vector3 = wind.sample(q.p) if wind else Vector3.ZERO
		var k: float = q.k
		if q.landed == 0:
			w *= 1.5
			if w.y > 0.0:
				w.y *= 1.5
		else:
			var l: float = w.length()
			w = Vector3(w.x * 0.25, 0.0 if l < 0.02 else q.e.y * l + l, w.z * 0.25)
			k = (k + 1.0) * 0.5
		var rot: Basis = Basis.from_euler((q.e as Vector3) * TAU)
		var nrm: Vector3 = rot.y
		var target: Vector3 = w * (absf(nrm.dot(w.normalized())) * 2.0 + 0.099999994) if w.length() > 0.0 else Vector3.ZERO
		if q.p.z < 0.75:
			k *= 0.25
		q.v = q.v.lerp(target, k)
		var g: float = 0.05233333 if q.v.y > 0.0 else 0.12749998
		q.fall = clampf(q.fall - g * (0.765 - absf(nrm.y)), -0.0316666625, 0.0)
		var step: Vector3 = Vector3(q.v.x, q.v.y + q.fall, q.v.z)
		q.p += step
		var fl: float = PETAL_FLOOR if absf(q.p.x) < PETAL_BOX.x and absf(q.p.z) < PETAL_BOX.y else PETAL_OUT
		var h: float = q.p.y - fl
		q.age += dt
		if q.p.y <= fl and fl - q.p.y <= 0.049999997:
			q.p.y = fl
			q.landed = 4
			q.fall = 0.0
			q.v = Vector3.ZERO
			q.e.x *= 0.25
			q.e.z *= 0.25
			q.e.y = fmod(q.e.y + q.rate.y * 0.01, 1.0)
			if q.age >= 4.5 and q.a <= 0.95 and (cam.origin - q.p).length_squared() <= 49.0:
				if q.timer < 120.0:
					q.a = minf(q.a + 1.0 / 60.0, 0.95)
				else:
					q.a -= 1.0 / 360.0
				q.timer += rng.mt_float() + 1.0
			else:
				q.a -= 1.0 / 60.0
			h = 0.0
		else:
			if q.p.y <= fl:                                     # fell over an edge: back out of the step
				q.p.x -= 2.0 * step.x
				q.p.z -= 2.0 * step.z
				q.fall *= 0.25
			var sp: float = (q.v as Vector3).length() * 64.0 + 0.125
			if q.landed == 0:
				q.timer *= 0.5
				sp *= absf(nrm.y) * 0.5 + 0.5
				if q.p.y < -1.0:
					q.a -= 1.0 / 60.0
				elif q.a < 1.0:
					q.a = minf(q.a + 1.0 / 60.0, 1.0)
			else:
				sp *= 0.01
				q.landed -= 1
			q.e = Vector3(fmod(q.e.x + q.rate.x * sp, 1.0), fmod(q.e.y + q.rate.y * sp, 1.0), fmod(q.e.z + q.rate.z * sp, 1.0))
			if q.age > 100.0:
				q.a -= 1.0 / 60.0
			q.z = petal_z_scale(h, q.p.y)
			if h < 1.0:
				q.shadow = true
			elif h > 2.0:
				q.shadow = false
				q.sa = 0.0
		if q.a < 0.0:
			pe.live.erase(q)
			continue
		if not draw:
			continue
		rot = Basis.from_euler((q.e as Vector3) * TAU)
		var tri := []
		for i in 3:
			tri.append([q.p + rot * (PETAL[i] as Vector3), Vector2(1, 0) if i == 1 else (Vector2(0, 1) if i == 2 else Vector2.ZERO), q.a,
					q.z])
		tris.append(tri)
		if q.shadow:
			q.sa = minf(q.sa + 0.08333333, 1.0)
			var at: Vector3 = Vector3(q.p.x, fl, q.p.z)
			var st := []
			for i in 3:
				st.append([at + rot * (PETAL_SHADOW[i] as Vector3), Vector2(1, 0) if i == 1 else (Vector2(0, 1) if i == 2 else Vector2.ZERO),
						q.a * PETAL_LIGHT * q.sa, PETAL_Z_LOW])
			shadows.append(st)
	if draw:
		_fill_uv_tris(pe.mesh, tris)
		_fill_uv_tris(pe.shadow_mesh, shadows)


## FUN_00163260: a new petal at `at` (its draws in the game's order: the angles MT, Park-Miller, TT800, the rates TT800, Park-Miller,
## MT, the fall MRG, the drag TT800).
func _petal_new(at: Vector3, wind: StageWind) -> Dictionary:
	var e := Vector3(rng.mt_float(), rng.pm_float(), rng.tt_float())
	var rate := Vector3((rng.tt_float() + 0.5) * 0.43588987, (rng.pm_float() + 0.5) * 0.06431242, (rng.mt_float() + 0.5) * 0.33166248)
	var fall := (rng.mrg_float() - 0.099999994) * -0.03333333
	return {p = at, v = wind.sample(at) if wind else Vector3.ZERO, fall = fall, e = e, rate = rate, k = rng.tt_float() * 0.5,
			landed = 0, a = 1.0, timer = 0.0, age = 0.0, shadow = false, sa = 0.0, z = PETAL_Z_START}


## FUN_00163478: an airborne petal's Z scale at height `h` above the floor and `y`.
static func petal_z_scale(h: float, y: float) -> float:
	if h < PETAL_Z_LOW_H:
		return PETAL_Z_LOW
	return PETAL_Z_HIGH if y > PETAL_Z_HIGH_Y else 1.0


## FUN_00163fd0: a random point of a random (centre, extents) pair whose centre lies ahead of the camera (4 tries).
static func petal_spawn(pairs: Array, cam: Transform3D, r: GameRng) -> Vector3:
	var pick: Array = pairs[0]
	for t in 5:
		pick = pairs[int(float(pairs.size()) * r.tt_float())]         # (int)(n x r), TT800
		var v := cam.affine_inverse() * (pick[0] as Vector3)
		if (-v.z) / maxf(v.length(), 1e-9) > 0.79999995:
			break
	var a := r.tt_float() * TAU
	var o := Vector3(sin(a), cos(a), absf(sin(r.tt_float() * TAU)))
	return (pick[0] as Vector3) + o * (pick[1] as Vector3)


# ------------------------------------------------------------------------------------------------ 0102 cannon shots
const SHOT_HALF := 0.25                 # FUN_00167dd8 / FUN_00167a30: half size of the shot and its trail (draw type 3)
const TRAIL_LINKS := 4                  # FUN_00167a30: each link starts the next while its depth - the shot's < 4
const SHOT_SPRITES := 1 + TRAIL_LINKS
const TRAIL_FADE := 0.59999996          # +0xf4: a link's colour = its parent's x 0.6
const TRAIL_FOLLOW := 0.75              # FUN_00167c50: halfway and more from where the parent was to where it is
const SHOT_DRAG := Vector3(0.32999998, 0.5, 0.32999998)   # FUN_00167ff0 after the impact
const SPRAY_DEFAULT := 32               # FUN_00166228: the column record's u16 +6, 32 when 0
const SPRAY_CAP := 128
const SPRAY_SPIN := 0.001953125         # turns a frame, either sign
const SPRAY_GRAVITY := -0.23333329      # x dt, every frame on the vertical speed
const SPRAY_GROW := 0.16666666
const SPRAY_FADE := 0.049999997


## The cannon shot of 0102's splash controller (StageAnim waves; docs/formats/stage-geometry.md 3.1 "Cannon splashes"): the shot
## (FUN_00167dd8 / FUN_00167ff0, draw type 3, texture 1, white, normal blend in flight), its four trailing copies (FUN_00167a30 /
## FUN_00167c50) and, per water column, the spray (FUN_00166228 / FUN_00166640 / FUN_001668a8: draw type 5, texture 0, additive).
## The path and the spray are in the stage's rest frame; the spray is drawn x `inverse` (the instance motion's M^-1, FUN_001668a8), the
## shot takes it once a frame as it flies (FUN_00167d58), its trail and its drift after the impact run on those places.  Runs after
## StageAnim.step, which posts the events.
func splash_step(w: Dictionary, inverse: Transform3D) -> void:
	if splash.is_empty() or w.is_empty():
		return
	var sh: Dictionary = splash.shot
	for e in w.events:
		match String(e.kind):
			"shot":
				sh.clear()
				var start := inverse * (w.shot_pos as Vector3)
				sh.merge({on = true, landed = false, frames = 0, pos = start, v = Vector3.ZERO, alpha = 1.0, links = []})
				for k in TRAIL_LINKS:
					sh.links.append({pos = start, saved = start})
			"land":
				if sh.get("on", false):
					sh.v = (w.at as Vector3) - (sh.pos as Vector3)
					sh.pos = inverse * (w.at as Vector3)
					sh.landed = true
			"spray":
				splash.sprays.append({column = e.column, parts = _spray_parts(e.column, e.origin)})
			"end":
				splash.sprays.clear()
	w.events.clear()
	if sh.get("on", false):
		if not sh.landed:
			sh.pos = inverse * (w.shot_pos as Vector3)
		else:
			sh.v *= SHOT_DRAG
			sh.pos += sh.v
			sh.alpha *= 0.5
			sh.frames += 1
			if sh.frames > TRAIL_LINKS:
				sh.on = false
		var parent: Vector3 = sh.pos
		for k in TRAIL_LINKS:
			var l: Dictionary = sh.links[k]
			var old: Vector3 = l.saved
			l.saved = parent
			l.pos = old.lerp(parent, TRAIL_FOLLOW)
			parent = l.pos
	for sp in splash.sprays:
		spray_step(sp.parts, float(sp.column.pd))
	_draw_shot()
	_draw_spray(inverse)


## FUN_00166228: the particles of one column's spray.
func _spray_parts(col: Dictionary, origin: Vector3) -> Array:
	var n: int = col.rec.level if int(col.rec.level) > 0 else SPRAY_DEFAULT
	var height: float = col.height * 24.0
	var radius: float = col.radius * 2.0
	var dt := 1.0 / 59.94
	var parts := []
	for i in n:
		var a := rng.mt_float()
		var d := Vector2(_sin_t(a), _sin_t(a + 0.25)) * radius
		var pos := origin + Vector3(d.x, 0.0, d.y)
		var turn := rng.pm_float()
		var flips := (rng.mt_int() >> 7) & 3
		var spin := rng.pm_float() * (SPRAY_SPIN if rng.libc_float() < 0.5 else -SPRAY_SPIN)
		var g := (_sin_t(rng.mt_float() * 0.5 - 0.25) + 1.0) * 0.29749998 + 0.25
		var k := 0.84499997 - g
		var hd := d * (k * rng.pm_float() + 0.875)
		rng.pm_float()                                          # the velocity's w (+0xc), read by nothing
		var vel := Vector3(hd.x, absf(height * g), hd.y) * dt
		var c := rng.libc_float() * k + 0.79999995
		var half := rng.mt_float() * 1.3499999 * k + 1.0499998
		parts.append({pos = pos, vel = vel, start_y = pos.y, turn = turn, flips = flips, spin = spin, grow = 0.0, scale = 0.0,
				life = 1.0, on = true, colour = Color(c, c, c, 0.0), half = half})
	return parts


## FUN_00166640 over the particles of one spray; `p` = its column's delayed progress.
static func spray_step(parts: Array, p: float) -> void:
	var f6 := _sin_t(p * 0.5 + 0.25) * 0.5 + 0.5
	f6 = pow(f6, 0.7) if f6 > 0.0 else 0.0
	var dt := 1.0 / 59.94
	for q in parts:
		if not q.on:
			continue
		q.pos += q.vel
		q.turn += q.spin
		q.vel.x *= 0.97999996
		q.vel.z *= 0.97999996
		q.vel.y += SPRAY_GRAVITY * dt
		if f6 < 0.75:
			q.colour.g *= 0.96999997
			q.colour.b *= 0.92999995
		var f7 := f6
		if q.grow < 1.0:
			q.grow += SPRAY_GROW
			q.scale = q.grow
			f7 = q.grow * f6
		if q.grow >= 1.0 and q.pos.y < q.start_y:
			q.life -= SPRAY_FADE
			if q.life < 0.0:
				q.life = 0.0
				q.on = false
			q.colour.a = f7 * q.life
		else:
			q.colour.a = f7


func _draw_shot() -> void:
	var mix: MultiMesh = (splash.mm_mix as MultiMeshInstance3D).multimesh if splash.mm_mix else null
	var add: MultiMesh = (splash.mm_add as MultiMeshInstance3D).multimesh if splash.mm_add else null
	if mix == null or add == null:
		return
	var sh: Dictionary = splash.shot
	var on: bool = sh.get("on", false)
	var a: float = sh.get("alpha", 0.0)
	for i in SHOT_SPRITES:
		var at := Vector3.ZERO
		var c := Color(1, 1, 1, 0)
		if on and (i == 0 or i <= TRAIL_LINKS - int(sh.frames)):
			var src: Dictionary = sh if i == 0 else sh.links[i - 1]
			at = src.pos
			var f := pow(TRAIL_FADE, i)
			c = Color(f, f, f, f * a)
		for mm in [mix, add]:
			mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, at))
			mm.set_instance_custom_data(i, Color(SHOT_HALF, SHOT_HALF, 0.0, 0.0))
		mix.set_instance_color(i, c if on and not sh.landed else Color(1, 1, 1, 0))
		add.set_instance_color(i, c if on and sh.landed else Color(1, 1, 1, 0))


func _draw_spray(inverse: Transform3D) -> void:
	var mm: MultiMesh = (splash.spray_mm as MultiMeshInstance3D).multimesh if splash.spray_mm else null
	if mm == null:
		return
	var i := 0
	for sp in splash.sprays:
		for q in sp.parts:
			if i >= SPRAY_CAP:
				break
			mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, inverse * (q.pos as Vector3)))
			mm.set_instance_custom_data(i, Color(q.half * q.scale, q.half * q.scale, q.turn, float(int(q.flips) * 256)))
			mm.set_instance_color(i, q.colour if q.on else Color(1, 1, 1, 0))
			i += 1
	for j in range(i, SPRAY_CAP):
		mm.set_instance_color(j, Color(1, 1, 1, 0))


# ------------------------------------------------------------------------------------------------ Grand Labyrinth fireflies
const FF_COUNT := 60                    # FUN_002891a0: 60 sprites, 65 % (39) of group B, the other 21 of group A
const FF_B_SHARE := 0.65
const FF_SPEED := 0.02                  # FUN_0028a838 -> FUN_00288f90: 0.02 x dt x 60 m a frame
const FF_LIFE := 6.0                    # seconds: a life of 6..12 s with a fade-in and fade-out envelope
const FF_RING := 14.4                   # 16 spawn points 0.8 x 18 m out, up to 1/10 turn of elevation
const FF_JITTER := 4.0
const FF_FOLLOW := 0.03                 # the velocity eases toward the target velocity
const FF_CAM_NEAR := 12.25              # FUN_002897d8: within 3.5 m of the eye a firefly flees and dims
const FF_VIEW := [0.76604396, 0.866025] # FUN_00289670: spawn-point classes by the eye's horizontal view direction
const FF_FLOOR_A := 1.05
const FF_FLOOR_B := -1.0
const FF_ROOF := 16.199999
## FUN_00288dc8 / FUN_00288c68 / FUN_00288d08: the octagonal arena: corner zones 0..3 (planes through these points, normals
## up x the corner directions), zones 4 / 5 (|x| <= 10 beyond |z| = 12.5: wall at |z| = 17.5), zone 6 (wall at |x| = 19); the
## push direction of each zone (DAT_0053eed0).
const FF_CORNER := [Vector3(-19, 1, -12.5), Vector3(10, 1, -17.5), Vector3(-10, 1, 17.5), Vector3(19, 1, 12.5)]
const FF_CORNER_DIR := [Vector3(9, 0, -5), Vector3(9, 0, 5), Vector3(-9, 0, -5), Vector3(-9, 0, 5)]
const FF_PUSH_AXIS := [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, -1)]


func _fireflies(o: Dictionary) -> Dictionary:
	var dt := 1.0 / 59.94
	var ff := {half = float(o.a) if float(o.a) > 0.0 else 0.12, speed = FF_SPEED * dt * 60.0, life = FF_LIFE, tex = _tex(o, 0),
			emit = [], cls = [], attract = [], parts = [], mm = null, nb = int(FF_COUNT * FF_B_SHARE)}
	var az := 0.0
	for i in 16:
		var el := rng.tt_float() * 0.099999994
		ff.emit.append(Vector3(_sin_t(az + 0.25) * _sin_t(el + 0.25), _sin_t(el), _sin_t(az) * _sin_t(el + 0.25)) * 0.79999995 * 18.0)
		ff.cls.append(1)
		az += 0.0625
	var t := rng.tt_float()
	for i in 4:
		var r := rng.tt_float() * 18.0 * 0.35 + 5.3999996
		ff.attract.append(Vector3(_sin_t(t + 0.25) * r, rng.tt_float() * 18.0 * 0.39999998 + 1.5, _sin_t(t) * r))
		t = fmod(t + rng.tt_float() * 0.099999994 + 0.19999999, 1.0)
	for i in FF_COUNT:
		var q := {pos = Vector3.ZERO, on = false, v = Vector3.ZERO, tv = Vector3.ZERO, glow = 0.0, alpha = 0.0, glow_to = 1.0,
				env = 0.0, max_life = 0.0, left = -1.0, wait = 0.0, count = 0, attractor = 0, group_b = i >= FF_COUNT - int(FF_COUNT * FF_B_SHARE)}
		_ff_respawn(ff, q)
		ff.parts.append(q)
	return ff


## FUN_0028a5d8: a firefly reappears near a random spawn point that is not behind the eye; false when it is.
func _ff_respawn(ff: Dictionary, q: Dictionary) -> bool:
	var e := rng.tt_int() & 15
	if int(ff.cls[e]) == 2:
		q.on = false
		return false
	q.pos = (ff.emit[e] as Vector3) + Vector3(rng.tt_float() - 0.5, rng.tt_float() - 0.5, rng.tt_float() - 0.5) * FF_JITTER
	q.on = true
	q.alpha = 0.0
	q.glow = 1.0
	q.env = 0.0
	q.glow_to = 1.0
	q.attractor = rng.tt_int() & 3
	q.count = rng.tt_int() & 0x7f
	q.max_life = ff.life + rng.tt_float() * ff.life + (1.0 if int(ff.cls[e]) == 1 else 0.0)
	q.left = q.max_life
	q.wait = rng.tt_float() * ff.life
	q.v = Vector3.ZERO
	q.tv = Vector3(0, ff.speed * 0.25, 0)
	return true


## FUN_00288c68 + the jump table 0x4d6370 -> [zone, distance to its wall].
static func ff_wall(p: Vector3) -> Array:
	var zone := 6
	if p.z < -12.5:
		zone = 0 if p.x < -10.0 else 1 if p.x > 10.0 else 4
	elif p.z > 12.5:
		zone = 2 if p.x < -10.0 else 3 if p.x > 10.0 else 5
	if zone < 4:
		var n := Vector3.UP.cross((FF_CORNER_DIR[zone] as Vector3).normalized())
		return [zone, absf((p - (FF_CORNER[zone] as Vector3)).dot(n))]
	if zone < 6:
		return [zone, 17.5 - absf(p.z)]
	return [zone, 19.0 - absf(p.x)]


static func ff_push(zone: int) -> Vector3:
	return (FF_CORNER_DIR[zone] as Vector3).normalized() if zone < 4 else FF_PUSH_AXIS[zone - 4]


## FUN_0028aaf0: 3 / 2 / 1 when a fighter's chest (root + 1.2 m) is within 1 / sqrt 3 / sqrt 6 m, else 0.
func ff_near(p: Vector3) -> int:
	var best := 0
	for f in fighters:
		var d := ((f as Vector3) + Vector3(0, 1.1999999, 0) - p).length_squared()
		best = maxi(best, 3 if d <= 1.0 else 2 if d <= 3.0 else 1 if d <= 6.0 else 0)
	return best


## FUN_0028a900 + FUN_0028abf8: the box around the fighters (along their axis half the distance + 1.5, 3.5 m high, 1.5 m deep).
func ff_in_box(p: Vector3) -> bool:
	if fighters.size() < 2:
		return false
	var a: Vector3 = fighters[0]
	var b: Vector3 = fighters[1]
	var mid := (a + b) * 0.5
	var d := Vector3(b.x - a.x, 1.0, b.z - a.z).length()
	var q := Basis(Vector3.UP, atan2(b.z - a.z, b.x - a.x)) * (p - mid)
	return absf(q.x / (d * 0.5 + 1.5)) < 1.0 and absf(q.y * 0.285714269) < 1.0 and absf(q.z * 0.666666627) < 1.0


## FUN_00289670 (spawn-point classes), FUN_00289a40 (group A), FUN_0028a110 (group B), FUN_002897d8 (eye, colour), one frame.
func firefly_step(ff: Dictionary, cam: Transform3D, wind: StageWind) -> void:
	var dt := 1.0 / 59.94
	var fwd := -cam.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	for e in 16:
		var d: Vector3 = (ff.emit[e] as Vector3) - cam.origin
		d.y = 0.0
		var c := fwd.dot(d.normalized())
		ff.cls[e] = (1 if c <= FF_VIEW[1] else 0) if c > FF_VIEW[0] else 2
	var mid := Vector3.ZERO
	if fighters.size() >= 2:
		mid = ((fighters[0] as Vector3) + (fighters[1] as Vector3)) * 0.5
	elif fighters.size() == 1:
		mid = fighters[0]
	var sp: float = ff.speed
	for q in ff.parts:
		if q.left < 0.0 and not q.on:          # spent and faded out: wait, then reappear (every frame while behind the eye)
			q.wait -= dt
			if q.wait < 0.0 and _ff_respawn(ff, q) and q.group_b:
				q.pos.y = (rng.tt_float() - 0.5) * 1.5
			continue
		if q.count < 0:
			_ff_target(ff, q, mid, sp, wind)
		q.v = (q.v as Vector3).lerp(q.tv, FF_FOLLOW)
		q.pos += q.v
		var floor_y := FF_FLOOR_B if q.group_b else FF_FLOOR_A
		if q.pos.y < floor_y:
			q.left -= dt
			q.env = minf(q.left, q.pos.y - floor_y)
		elif q.pos.y > FF_ROOF:
			q.left -= dt
			q.env = minf(q.left, (2.0 - q.pos.y) if q.group_b else (17.199999 - q.pos.y))
		else:
			q.env = minf(q.left, q.max_life - q.left)
		q.env = maxf(q.env, 0.0)
		q.glow = q.glow * 0.9 + q.glow_to * 0.099999994
		q.alpha = q.alpha * 0.96999997 + q.env * 0.03
		q.count -= 1
		q.left -= dt
		q.on = true
		var dc: Vector3 = q.pos - cam.origin                   # FUN_002897d8: near the eye it flees and dims
		if dc.length_squared() < FF_CAM_NEAR:
			q.tv = (q.tv as Vector3).lerp(dc.normalized() * (sp + sp), 0.79999995)
			q.glow *= 0.95
		q.alpha = minf(q.alpha, 1.0)
		q.glow = minf(q.glow, 1.0)
		if q.alpha < 0.0009999999 or q.glow < 0.0009999999:
			q.on = false
	_ff_draw(ff)


## The target velocity of a firefly whose counter ran out.
func _ff_target(ff: Dictionary, q: Dictionary, mid: Vector3, sp: float, wind: StageWind) -> void:
	var near := 0 if q.group_b else ff_near(q.pos)
	if near > 0:
		var k := [1.5, 2.0, 3.0][near - 1] as float
		var e := StageAnim.euler((rng.tt_float() - 0.5) * 0.19999999, (rng.tt_float() - 0.5) * 0.59999996, (rng.tt_float() - 0.19999999) * 0.19999999)
		q.tv = (e * (q.pos - mid)).normalized() * (sp * k)
		q.count = (rng.tt_int() + [0, 3, 5][near - 1]) & 15
	else:
		var wall := ff_wall(q.pos)
		if float(wall[1]) < 0.5:
			q.tv = ((q.pos as Vector3) * -0.024999999 + ff_push(int(wall[0]))) * (sp * (1.05 - rng.tt_float() * 0.099999994))
		elif q.group_b and Vector2(q.pos.x, q.pos.z).length() < 8.5:
			q.tv = (q.pos as Vector3).normalized() * (sp * (1.05 - rng.tt_float() * 0.099999994))
		else:
			var t: Vector3 = (q.tv as Vector3) + Vector3(rng.tt_float() - 0.5, rng.tt_float() - 0.5, rng.tt_float() - 0.5) * 0.19999999
			t = t.normalized()
			if not q.group_b:
				var to: Vector3 = ((ff.attract[q.attractor] as Vector3) - q.pos).normalized()
				t = t.lerp(to, 0.08).normalized()
			q.tv = t * (sp * (1.05 - rng.tt_float() * 0.099999994))
			if not q.group_b and ff_in_box(q.pos) and wind:
				q.tv = (q.tv as Vector3).lerp(wind.sample(q.pos) * 3.0, 0.19999999)
		if q.group_b and q.pos.y < -1.0 and q.tv.y < 0.0:
			q.tv.y = -q.tv.y
		q.count = rng.tt_int() & 0x3f
	q.glow_to = rng.tt_float() * 0.75 + 0.25


func _ff_draw(ff: Dictionary) -> void:
	var mm: MultiMesh = (ff.mm as MultiMeshInstance3D).multimesh if ff.mm else null
	if mm == null:
		return
	for i in ff.parts.size():
		var q: Dictionary = ff.parts[i]
		var a := minf(q.alpha, 1.0)
		var g := minf(q.glow, 1.0)
		var on: bool = q.on and a >= 0.0009999999 and g >= 0.0009999999
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, q.pos))
		mm.set_instance_custom_data(i, Color(ff.half, ff.half, 0.0, 0.0))
		mm.set_instance_color(i, Color(g, g, g, a) if on else Color(1, 1, 1, 0))


## Lightning (gimmick types 2 / 23; docs/formats/stage-geometry.md 3.3 "Lightning"; FUN_00159dc8): one shared controller
## `LgtSuper` (FUN_00157188, update FUN_001571e0) picks when and which record strikes; a record `LgtCtrl` (FUN_00157740, update
## FUN_00158328) grows a bolt `Lghtning` (FUN_00156c18 / FUN_00156cc8, update FUN_00156e90, draw type 9 strips, texture 0),
## lights a cluster of clouds `LgtCloud` (FUN_00158c20 / FUN_00158d20, texture 1) and flashes; the near ones (record matrix
## translation x = 1) add a glow `Spark` (FUN_00159248, texture 2) and sparks `bit` (FUN_00158f00 / FUN_001591b8, texture 2).
## Type 23 writes its flash into the model's weight words (the node programs light the scenery). All additive (ALPHA 0x48).
const TYPE_BOLTS := 2                   # FUN_00159f40 -> FUN_00159dc8 flag 0
const TYPE_BOLTS_CTL := 23              # FUN_00159f60: flag 1, point 1 is the control point (matrix, weight words)
const LGT_MAX := 8                      # FUN_00157710: the controller takes at most 8 records
const LGT_ANGLES := Vector2(0.041666664, 0.11111111)   # FUN_00157740 without points: the LgtLight angles (1/24, 1/9 turn)
const LGT_FIRST := 360                  # state 0 lasts until its counter (+2 a frame) passes 6 x 60
const LGT_BUILD := 5                    # +0x74: bolt build steps a frame for all bolts together (FUN_001576c0)
const LGT_ROLL := 140                   # state 2: rand % 140 < 80 a strike, < 120 thunder only, else a pause
const LGT_ROLL_STRIKE := 80
const LGT_ROLL_THUNDER := 120
const LGT_WAIT := 240                   # 4 x 60 frames
const LGT_GAP := 60
const LGT_PAUSE := 180                  # 3 x 60
const LGT_THUNDER_GAP := 180            # state 7: the next roll 60 + 120 frames after the thunder
const LGT_NONE := 0xffff                # state 3: the delays of the records that do not strike
const LGT_FLICKER := 10                 # 60 / 6 frames of random flash levels (k + 1) / 2
const LGT_FLASH := 2.0
const LGT_DECAY := 0.84999996
const LGT_REFLASH := 0.049999997        # chance of a doubled flash, x (1 - t / 60)
const LGT_OFF := 0.01
const LGT_START := Vector3(0.0, 30.0, 80.0)   # FUN_00157740 without points
const LGT_SEG := 0.5                    # FUN_00156c18: the defaults of a / width / b = 0
const LGT_WIDTH := 1.0
## LgtSE (FUN_00159480 / FUN_001594c0): requests (FUN_001594a0) are taken only while idle; flag 1 (a near strike) plays 0xca
## and 0xce 12..36 frames later, flag 2 (a far one) 0xcc after 72..120 frames, flag 4 (distant thunder) 0xce at once; then it
## rests (36..72 frames after 0xcc, 96..144 after 0xce).  Every sound sounds at (0, 10, 100) through FUN_0027c460.
const LGT_SE_POINT := Vector3(0.0, 10.0, 100.0)
const LGT_SE_NEAR := 0xca
const LGT_SE_FAR := 0xcc
const LGT_SE_ROLL := 0xce
const LGT_SE_FLAG_NEAR := 1
const LGT_SE_FLAG_FAR := 2
const LGT_SE_FLAG_ROLL := 4
const LGT_SE_AFTER_NEAR := Vector2(0.19999999, 0.099999994)   # 2 fps (r a + b) frames until 0xce
const LGT_SE_BEFORE_FAR := Vector2(0.39999998, 0.59999996)    # 2 fps (...) until 0xcc
const LGT_SE_AFTER_FAR := Vector2(0.19999999, 0.19999999)     # 3 fps (...) rest
const LGT_SE_AFTER_ROLL := Vector2(0.39999998, 0.79999995)    # 2 fps (...) rest
const LGT_BUDGET := 100.0
const LGT_SWING := 0.125                # FUN_00156330: each step turns by -1/8..1/8 turn about the axis
const LGT_TAPER := 0.79999995           # FUN_00156618: a branch narrows by this a point after its first third, to width / 4
const LGT_BRANCH_MIN := 0.111111104     # FUN_00156968: a bend of more than 1/9 turn may fork
const LGT_CLOUD := Vector2(70.0, 40.0)  # FUN_00157740: the record matrix's row 2 / row 1 lengths when 0
const LGT_CLOUD_DIRS: Array[Vector2] = [Vector2(0, 1.5), Vector2(1, 1.5), Vector2(1, 0.5), Vector2(1, -0.5), Vector2(0, -0.5),
		Vector2(-1, -0.5), Vector2(-1, 0.5), Vector2(-1, 1.5)]   # 0x4bfee0
const LGT_SPARK_DROP := 1.1519998       # FUN_001580a0: the glow sits this far below the target
const LGT_SPARK_HALF := Vector2(4.0, 3.1999998)  # FUN_00159248(8, 6.4) / 2
const LGT_SPARK_LIFE := 180             # FUN_001593f0: 3 x 60 frames (the record's end kills it first)
const LGT_BIT_FADE := 0.95              # 0x3f733333
const LGT_BIT_SIZE := 0.29999998
const LGT_DT := 0.01668335              # DAT_0039956c
const LGT_BITS := 16                    # sprites a record's spark multimesh holds (2..4 a side a strike)
const LGT_ALPHA_MAX := 1.9921875        # the GS clamps the vertex alpha at 255 (128 = 1)
const LGT_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
uniform sampler2D tex : filter_linear;
varying float lost;
varying vec4 tint_w;                      // the vertex colour x its w, and that w (GsDepth.funcs)
varying float over_w;
GS_DEPTH_FUNCS
void vertex() {
	vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	over_w = gs_clip_w(PROJECTION_MATRIX, view);
	tint_w = gs_colour(COLOR) * over_w;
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

var lightning: Array = []               # LgtCtrl records: [{tex, flag, seg, width, budget, cloud, near, start, points, ctl, ctl_pos, cnt,
										#   last, state, t, flash, shown, made, done, target, bolts, clouds, spark, bits, meshes}]
var lgt_se := {state = 0, flags = 0, f = 0, wait = 0}   # LgtSE: +0x50 state, +0x54 requests, +0x58 counter, +0x5c wait
var stage_sound: StageSound             # the stage's sound slots (the meteor moves 2 / 3), null without
var sounds: Array = []                  # [[stage-bank entry, scene point]]: this step's FUN_0027c460 requests (the caller plays and clears them)
var lgt := {}                           # LgtSuper: {state, f, wait, active, hits, round, budget, frame, delays, rounds}
var lights: StageLights                 # the light list LgtLight / MeteoSun re-colour (null: the viewer's lights are off)
var meteors: Array = []                 # type 22 (FUN_0016b710): [{points, thresholds, rates, state, flash, level, heading, ...}]
## A bout's battle load before its stage is in: the stage load's case 3 (sc3_stage_load_task [B03 0x1e9850], at the loading
## task's word 2) makes the stage's node-record tasks (FUN_00117318) and loads the stage's light table right after them
## (FUN_001e97a0), so the meteor and its MeteoSun do not exist before it and never see the VS set-up's table [C code].  The host
## sets it with the load and calls `stage_in` then; the viewer alone has them from its start.
var waiting := false
## The stage's tasks carry 0x800, hidden: from the stage load to the stage shown (BattleLoad.stage_shown), STG_MDL's flag that
## sc3_task_run hands its children.  They are not drawn (BoutViewer._fx_drawn), and the meteor's update returns at once.
var hidden := false
var model_words: Array = []             # the model's weight-word table (a4_parse.model_tables): address per index
var model_mats: Array = []              # the model's world-matrix table


## The host's generator from now on, for this object and the ones it made (the game's one state of each generator).
func share(shared: GameRng) -> void:
	rng = shared
	for o in grass + cascades + [water, breath]:
		if o:
			o.rng = shared


func _lightning(o: Dictionary, flag: int) -> Dictionary:
	var m: Array = o.matrix
	var pts: Array = o.points
	var cloud := Vector2(Vector3(m[8], m[9], m[10]).length(), Vector3(m[4], m[5], m[6]).length())
	if cloud.x == 0.0:
		cloud.x = LGT_CLOUD.x
	if cloud.y == 0.0:
		cloud.y = LGT_CLOUD.y
	var points: Array[Vector3] = []
	for p in pts:
		points.append(Vector3(p[0], p[1], p[2]))
	var c := {tex = [_tex(o, 0), _tex(o, 1), _tex(o, 2)], flag = flag, seg = float(o.a), budget = float(o.b),
			width = Vector3(m[0], m[1], m[2]).length(), cloud = cloud, near = int(m[12]),
			start = points[0] if points.size() >= 2 else LGT_START, points = points, ctl = Vector3.ZERO, ctl_pos = Vector3.ZERO,
			cnt = pts.size() - 1 - flag, last = LGT_NONE, state = 0, t = 0, flash = 0.0, shown = 0.0, made = 0, done = 0,
			target = Vector3.ZERO, bolts = [], clouds = [], spark = {}, bits = [], mesh = null, cloud_mesh = null, spark_mm = null,
			bit_mm = null}
	if flag and pts.size() >= 2:
		c.ctl = Vector3(pts[1][4], pts[1][5], pts[1][6])
		c.ctl_pos = points[1]
	# FUN_00157740: the angles LgtLight gives its lights (point 0's second x / y, turns), on when its z is 0; none without points
	c.lgt_on = pts.size() >= 2 and float(pts[0][6]) == 0.0
	c.lgt_angles = Vector2(pts[0][4], pts[0][5]) if pts.size() >= 2 else LGT_ANGLES
	_lgt_rest(c)
	c.t = int(float(c.rest) * rng.tt_float())          # +0x8c: the frame counter starts somewhere in the rest
	return c


## +0x90 = 20 s x (0.4 .. 1.2), TT800 (FUN_00157740, FUN_00158328 at the strike's end); nothing reads it.
func _lgt_rest(c: Dictionary) -> void:
	c.rest = int(float(FPS * 20) * (rng.tt_float() * 0.79999995 + 0.39999998))


## LgtSuper (FUN_001571e0), once a frame before the records.
func _lgt_super() -> void:
	var n := lightning.size()
	lgt.budget = LGT_BUILD
	match int(lgt.state):
		0:
			lgt.f += 1
			if lgt.f > LGT_FIRST:
				lgt.state = 1
			lgt.f += 1
		1:
			if n == 0:
				lgt.state = 2
				lgt.f += 1
			else:
				var k := 0
				for i in n:
					if int(lightning[i].near) != 0:
						k = i
						break
				_lgt_strike(lightning[k])
				lgt.f = 1
				lgt.state = 5
		2:
			var r := rng.tt_int() % LGT_ROLL
			if r < LGT_ROLL_STRIKE:
				lgt.state = 3 if n > 0 else 8
			elif r < LGT_ROLL_THUNDER:
				lgt.state = 6
			else:
				lgt.state = 8
			lgt.f += 1
		3, 4:
			if int(lgt.state) == 3:
				_lgt_pick_record()
				lgt.hits = 0
				lgt.f = 0
				lgt.state = 4
			var f: int = lgt.f
			for i in n:
				if int(lgt.delays[i]) <= f:
					_lgt_strike(lightning[i])
					lgt.hits += 1
			if int(lgt.hits) == 1:
				lgt.state = 5
			lgt.f = f + 1
		5:
			if int(lgt.active) == 0:
				lgt.wait = LGT_WAIT
				if LGT_WAIT - int(lgt.f) < LGT_GAP:
					lgt.wait = int(lgt.f) + LGT_GAP
				lgt.state = 10
			lgt.f += 1
		6:
			lgt.wait = int(float(LGT_WAIT) * rng.tt_float())
			lgt.state = 7
			lgt.f = 1
		7:
			if int(lgt.f) >= int(lgt.wait):     # distant thunder
				lgt_se_request(LGT_SE_FLAG_ROLL)
				lgt.wait = int(lgt.f) + LGT_THUNDER_GAP
				lgt.state = 10
			lgt.f += 1
		8, 9:
			lgt.f = 1
			lgt.wait = LGT_PAUSE
			lgt.state = 10
		10:
			if int(lgt.f) >= int(lgt.wait):
				lgt.state = 2
			lgt.f += 1
		_:
			lgt.f += 1


## FUN_001594a0: a thunder request, taken only while LgtSE is idle.
func lgt_se_request(flag: int) -> void:
	if int(lgt_se.state) == 0:
		lgt_se.flags = int(lgt_se.flags) | flag


## FUN_001594c0 (once a frame; the game's gate FUN_002780f0, silent in the game modes 6, 0xd, 10 and 0x24, is not modelled).
func lgt_se_step() -> void:
	var s := lgt_se
	if int(s.state) == 0:
		var fl := int(s.flags)
		if fl & LGT_SE_FLAG_NEAR:
			s.state = 1
		if fl & LGT_SE_FLAG_FAR:
			s.f = 0
			s.state = 2
			s.wait = _lgt_se_wait(2, LGT_SE_BEFORE_FAR)
		if fl & LGT_SE_FLAG_ROLL:
			s.wait = 0
			s.state = 4
		s.flags = 0
	s.f = int(s.f) + 1
	match int(s.state):
		1:
			sounds.append([LGT_SE_NEAR, LGT_SE_POINT])
			s.f = 0
			s.wait = _lgt_se_wait(2, LGT_SE_AFTER_NEAR)
			s.state = 4
		2, 3:
			if int(s.state) == 2:
				if int(s.f) < int(s.wait):
					return
				s.state = 3
			sounds.append([LGT_SE_FAR, LGT_SE_POINT])
			s.f = 0
			s.wait = _lgt_se_wait(3, LGT_SE_AFTER_FAR)
			s.state = 5
		4:
			if int(s.f) < int(s.wait):
				return
			sounds.append([LGT_SE_ROLL, LGT_SE_POINT])
			s.f = 0
			s.wait = _lgt_se_wait(2, LGT_SE_AFTER_ROLL)
			s.state = 5
		5:
			if int(s.wait) <= int(s.f):
				s.state = 0


## `k` x DAT_0039955f x (r x.x + x.y) frames, truncated.
func _lgt_se_wait(k: int, x: Vector2) -> int:
	return int(EeMem.f(float(k * FPS) * EeMem.f(EeMem.f(rng.tt_float() * x.x) + x.y)))


## State 3: every delay off, then one record that did not strike in the last round gets a delay of 0..4 s.
func _lgt_pick_record() -> void:
	var n := lightning.size()
	for i in n:
		lgt.delays[i] = LGT_NONE
	lgt.round = (int(lgt.round) + 1) & 0xff
	if int(lgt.round) == 0xff:
		lgt.round = 1
		for i in n:
			lgt.rounds[i] = lgt.round if int(lgt.rounds[i]) == 0xff else 0
	var i0 := rng.tt_int() % n
	var i := i0
	while true:
		if int(lgt.rounds[i]) < int(lgt.round):
			break
		i = (i + 1) % n
		if i == i0:
			break
	lgt.rounds[i] = (int(lgt.round) + 1) & 0xff
	lgt.delays[i] = int(float(LGT_WAIT) * rng.tt_float())


## FUN_00158bf8: a record starts its strike.
func _lgt_strike(c: Dictionary) -> void:
	c.state = 1
	lgt.active += 1


## FUN_00157b58: a random target point (index np - r / 3), avoiding the last r for up to 10 tries.
func _lgt_target(c: Dictionary) -> int:
	var r := 0
	for k in 10:
		r = rng.tt_int() % (int(c.cnt) * 3) + 3
		if r != int(c.last):
			break
	c.last = r
	return (c.points as Array).size() - r / 3


## The model-table index of a control value (turns x 360, rounded half away from zero) and whether it inverts.
static func lgt_index(v: float) -> int:
	return -int(v * 360.0 - 0.5) if v < 0.0 else int(v * 360.0 + 0.5)


## LgtCtrl (FUN_00158328), once a frame after the controller; `cam` = the camera position.
func _lgt_ctrl(c: Dictionary, cam: Vector3, anim: StageAnim) -> void:
	c.t += 1
	match int(c.state):
		1:
			var tgt: Vector3 = c.points[_lgt_target(c)]
			if c.flag:
				var k := int(c.ctl.x * 360.0 + 0.5)
				if k < model_mats.size() and int(model_mats[k]) != 0 and anim and anim.world.has(int(model_mats[k])):
					tgt = (anim.world[int(model_mats[k])] as Transform3D) * (tgt - (c.ctl_pos as Vector3))
			c.target = tgt
			var st: Vector3 = ((c.start as Vector3) - tgt) * (rng.tt_float() * 0.3 + 0.39999998) + tgt
			st.y = c.start.y
			_lgt_bolt(c, false, c.seg, c.width, c.budget, 1.0, st, tgt)
			_lgt_clouds(c, cam)
			c.state = 2
		2:
			if int(c.made) == int(c.done):
				c.state = 3
				c.t = 0
				if int(c.near) == 1:
					_lgt_sparks(c)
		3:
			if int(c.t) < LGT_FLICKER:
				c.flash = float((rng.tt_int() & 3) + 1) * 0.5
			else:
				c.state = 4
				c.flash = LGT_FLASH
				c.t = 0
			c.shown = c.flash
			_lgt_light(c, c.flash * 0.5)
		4:                                  # the thunder, asked for every frame (taken when LgtSE is idle)
			lgt_se_request(LGT_SE_FLAG_NEAR if int(c.near) != 0 else LGT_SE_FLAG_FAR)
			if c.flash == 0.0:
				c.bolts.clear()             # FUN_00129118: the record's children end with it
				c.clouds.clear()
				c.spark = {}
				c.t = 0
				_lgt_rest(c)
				lgt.active -= 1
				c.state = 0
				c.shown = 0.0
				_lgt_light(c, 0.0)
			else:
				c.flash *= LGT_DECAY
				if c.flash < LGT_OFF:
					c.flash = 0.0
				if rng.tt_float() < (1.0 - float(c.t) / FPS) * LGT_REFLASH:
					c.flash += c.flash
				c.flash = minf(c.flash, LGT_FLASH)
				c.shown = c.flash
				_lgt_light(c, c.flash * 0.5)
	if c.flag and anim:
		_lgt_word(anim, c.ctl.y, c.flash)
		_lgt_word(anim, c.ctl.z, c.flash)


## FUN_0016b4c8 / FUN_0016b448: the meteor record (points: the first vector of each, over the defaults; a / b seconds when
## positive) -> its state.  Fields are named after the task's offsets: t6c / t70 / t74 the heading thresholds (point 0 / 360),
## r7c / r84 the flash fall and the level rise a frame, flash +0x64, level +0x5c (to +0x68 = 1), heading +0x90, elev +0x8c.
func _meteor(o: Dictionary) -> Dictionary:
	var pts: Array = METEOR_POINTS.duplicate()
	for i in mini((o.points as Array).size(), pts.size()):
		var q: Array = o.points[i]
		pts[i] = Vector4(q[0], q[1], q[2], q[3])
	var a: float = o.a if float(o.a) > 0.0 else 2.5
	var b: float = o.b if float(o.b) > 0.0 else 0.29999998
	return {points = pts, t6c = pts[0].x * 0.0027777776, t70 = pts[0].y * 0.0027777776, t74 = pts[0].z * 0.0027777776,
			r7c = 1.0 / (a * 60.0), r84 = 1.0 / (b * 60.0), state = 0, flash = 0.0, level = 0.0, target = 1.0,
			heading = 0.0, elev = 0.0, pos = Vector3.ZERO, prev = Vector3.ZERO, sun = false, record = o}


## The stage load's case 3 in a bout's battle load (`waiting`): the meteors made now (FUN_0016b4c8, each with its MeteoSun on its
## first step), on the stage's light table the host has just loaded.
func stage_in() -> void:
	waiting = false
	for i in meteors.size():
		meteors[i] = _meteor(meteors[i].record)


## FUN_0016b710 (one frame of the viewer's fixed step: DAT_00399570 = 1), then MeteoSun.  The meteor is the translation of the model
## table's world matrix 0 (the stage animation flies it); heading and elevation are those of its previous position (turns).
## The strike's sound 0xce sounds at (-12, -0.5, -14) (DAT_004c02a0) through FUN_0027c460 (`sounds`); the stage sound slots
## 2 / 3 it moves (the meteor's flight x 0.018, random points) belong to the stage's looped sounds.  A hidden task's update (its
## flag 0x800, `hidden`) returns at once: the meteor stands until the stage is shown; MeteoSun's has no such test.
func _meteor_step(m: Dictionary, anim: StageAnim) -> void:
	if waiting:
		return
	if not hidden:
		var k := int(model_mats[0]) if not model_mats.is_empty() else 0
		var pos: Variant = (anim.world[k] as Transform3D).origin if k != 0 and anim and anim.world.has(k) else null
		meteor_update(m, pos)
		if stage_sound and pos != null:
			stage_sound.meteor_slots(pos, LGT_DT)
		if m.get("struck", false):
			m.struck = false
			sounds.append([METEOR_SOUND, METEOR_SOUND_POINT])
	if lights:                                      # MeteoSun's task runs after the meteor's and sees this frame [C capture]
		if not m.sun:
			m.sun = true
			lights.meteo_create(m)
		lights.meteo_step(m, hidden)


## FUN_0016b710 on the meteor's world position `pos` (null: no matrix table, only the flash and the level run); `frames` =
## DAT_00399570, the frames the game counts since its last update (1, 2 when it lags) [C capture].
static func meteor_update(m: Dictionary, pos: Variant, frames := 1.0) -> void:
	if pos != null:
		m.pos = pos
		var p: Vector3 = m.prev
		var n := p.normalized() if p.length() > 0.0 else Vector3.ZERO
		var h := atan2(n.z, n.x) / TAU
		m.heading = h + 1.0 if h < 0.0 else h
		m.elev = atan2(n.y, sqrt(n.x * n.x + n.z * n.z)) / TAU
		match int(m.state):
			0:
				if float(m.heading) < float(m.t70):
					m.state = 1
			1:
				m.pos = (m.pos as Vector3).lerp(m.prev, 0.75)
				if float(m.heading) < float(m.t74):
					m.state = 2
					m.flash = 1.0
					m.struck = true
	if float(m.flash) > 0.0:
		m.flash = float(m.flash) - float(m.r7c) * frames
		if float(m.flash) <= 0.0:
			m.level = 0.0
			m.target = 1.0
			m.heading = 0.998999953
			m.prev = m.pos
			m.state = 0
			m.flash = 0.0
		else:
			m.level = 1.0
	else:
		m.level = float(m.level) + float(m.r84) * frames if float(m.level) < float(m.target) else float(m.target)   # may pass it
		m.prev = m.pos


## LgtCtrl -> LgtLight (DAT_003dcc08 +0xa0 / +0xa4 / +0x50 / +0xa8) for a record whose point 0 enables it.
func _lgt_light(c: Dictionary, half: float) -> void:
	if lights and c.lgt_on:
		lights.lgt_flash(c.lgt_angles, half)


## A weight word of the control point: the flash, or 1 - flash / 2 (at least 0) for a negative index.
func _lgt_word(anim: StageAnim, v: float, flash: float) -> void:
	var k := lgt_index(v)
	if k == 0 or k >= model_words.size() or not anim.consts.has(int(model_words[k])):
		return
	anim.consts[int(model_words[k])][0] = maxf(1.0 - flash * 0.5, 0.0) if v < 0.0 else flash


## FUN_00156c18 + init FUN_00156cc8: a bolt from `a` to `b` of int(2 |b - a| / seg) points (none below 3).
func _lgt_bolt(c: Dictionary, branch: bool, seg: float, width: float, budget: float, bright: float, a: Vector3, b: Vector3) -> void:
	seg = seg if seg != 0.0 else LGT_SEG
	c.made += 1
	c.bolts.append({branch = branch, seg = seg, width = width if width != 0.0 else LGT_WIDTH,
			budget = budget if budget != 0.0 else LGT_BUDGET, bright = bright, start = a, end = b,
			n = int(2.0 * a.distance_to(b) / seg), pts = [], verts = [], step = 0, shown = false, born = lgt.frame})


## FUN_00156e90 for the bolts of one record: each build step takes one of the controller's steps of this frame.
func _lgt_bolts(c: Dictionary, cam: Vector3) -> void:
	var i := 0
	while i < c.bolts.size():
		var bo: Dictionary = c.bolts[i]
		i += 1
		if int(bo.born) == int(lgt.frame):  # a task created this frame runs from the next one [L]
			continue
		if int(bo.n) < 3:
			c.done += 1
			c.bolts.erase(bo)
			i -= 1
			continue
		match int(bo.step):
			0:
				if _lgt_token():
					bo.pts = lgt_points(bo.start, bo.end, bo.n, bo.seg, cam, rng)
					bo.step = 1
			1:
				if _lgt_token():
					bo.verts = lgt_strip(bo.pts, bo.width, bo.branch, cam)
					bo.step = 2
			2:
				if _lgt_token():
					_lgt_branches(c, bo)
					c.done += 1
					bo.step = 3
			3:
				if int(c.made) == int(c.done):
					bo.step = 4
					bo.shown = true


func _lgt_token() -> bool:
	if int(lgt.budget) <= 0:
		return false
	lgt.budget -= 1
	return true


## FUN_00156330: the bolt's points, stepping `seg` from both ends in turn towards the other front, each step turned by a random
## -1/8..1/8 turn about `((mid - cam) x d) x d`, until the fronts are within 2 seg or the n points are used.
static func lgt_points(a: Vector3, b: Vector3, n: int, seg: float, cam: Vector3, r: GameRng) -> Array:
	var p: Array = []
	p.resize(n)
	p[0] = a
	p[n - 1] = b
	var d := b - a
	var axis := (a + d * 0.5 - cam).cross(d).cross(d).normalized()
	var placed := 2
	var s := 0
	var e := n - 1
	while placed < n:
		var v: Vector3 = (p[e] as Vector3) - p[s]
		if v.length() < seg + seg:
			break
		p[s + 1] = (p[s] as Vector3) + _lgt_turn(v.normalized(), axis, r.tt_float() * 0.25 - LGT_SWING) * seg
		s += 1
		placed += 1
		if placed >= n:
			break
		v = (p[s] as Vector3) - p[e]
		if v.length() < seg + seg:
			break
		p[e - 1] = (p[e] as Vector3) + _lgt_turn(v.normalized(), axis, r.tt_float() * 0.25 - LGT_SWING) * seg
		e -= 1
		placed += 1
	return p.slice(0, s + 1) + p.slice(e, n)


static func _lgt_turn(v: Vector3, axis: Vector3, turns: float) -> Vector3:
	return v.rotated(axis, turns * TAU) if axis.is_normalized() else v


## FUN_00156618: the triangle strip as point pairs [p + side, p - side, v]; side = (n_i + n_(i-1)) x width / 4 with n_i the unit
## normal of (p_i - cam) x (p_(i+1) - p_i); a branch narrows after its first third and ends in its tip, the main bolt ends wide.
static func lgt_strip(pts: Array, width: float, branch: bool, cam: Vector3) -> Array:
	var out := []
	var half := width * 0.5
	var prev := Vector3.ZERO
	var side := Vector3.ZERO
	var v := 0.0
	var n := pts.size()
	for i in n - 1:
		if branch and i > n / 3:
			half = maxf(half * LGT_TAPER, width * 0.25)
		var p: Vector3 = pts[i]
		var nrm := (p - cam).cross((pts[i + 1] as Vector3) - p).normalized()
		side = (nrm + prev) * (half * 0.5)
		prev = nrm
		out.append([p + side, p - side, v])
		v = 1.0 - v
	var last: Vector3 = pts[n - 1]
	out.append([last, last, v] if branch else [last + side, last - side, v])
	return out


## FUN_00156968: at the bends of the first two thirds sharper than 1/9 turn a branch may start (cos x (7..10) below the
## budget) along the incoming direction, `|p - end| (0.3..0.6)` long, with the budget x the bend and the brightness x the share
## of the budget left; every bend spends its share of the budget.
func _lgt_branches(c: Dictionary, bo: Dictionary) -> void:
	var pts: Array = bo.pts
	var n := pts.size()
	var budget: float = bo.budget
	var cur: Vector3 = ((pts[1] as Vector3) - pts[0]).normalized()
	var i := 1
	while i < n - 1:
		var prev := cur
		cur = ((pts[i + 1] as Vector3) - pts[i]).normalized()
		var cs: float = prev.dot(cur)
		var ang := acos(clampf(cs, -1.0, 1.0)) / TAU
		if i < (n * 2) / 3 and ang > LGT_BRANCH_MIN and cs * (rng.tt_float() * 3.0 + 7.0) < budget:
			var p: Vector3 = pts[i]
			var tip: Vector3 = p + prev * (p.distance_to(bo.end) * (rng.tt_float() * 0.29999998 + 0.29999998))
			_lgt_bolt(c, true, bo.seg, bo.width, budget * ang, float(bo.bright) * budget / float(bo.budget), p, tip)
		budget *= 1.0 - ang
		i += 1


## FUN_00157bf0: 3..6 cloud quads around the start point in the plane facing the camera (row 0 = up x view, row 1 = view x
## row 0); the cloud's apparent height h = |(w cos e, h0 sin e)| with e = 1/4 - acos(view.xz^2) / 2 pi turns.
func _lgt_clouds(c: Dictionary, cam: Vector3) -> void:
	var sz: float = c.cloud.x
	var sy: float = c.cloud.y
	var start: Vector3 = c.start
	var a := (start - cam).normalized()
	var e := 0.25 - acos(clampf(a.x * a.x + a.z * a.z, -1.0, 1.0)) / TAU
	var h := Vector2(sz * cos(e * TAU), sy * sin(e * TAU)).length()
	var right := Vector3.UP.cross(a).normalized()
	var up := a.cross(right).normalized()
	var used := 0
	for i in (rng.tt_int() & 3) + 3:
		var off := Vector2((rng.tt_float() - 0.5) * sz * 0.5, (rng.tt_float() - 0.5) * h * 0.5)
		var bright := 1.0
		var size := Vector2.ZERO
		if i == 0:
			size.x = sz * (rng.tt_float() * 0.19999999 + 0.9) * 1.4
			size.y = h * (rng.tt_float() * 0.19999999 + 0.9) * 1.4
		else:
			var k := 0
			for t in 10:
				k = rng.tt_int() & 7
				if used & (1 << k) == 0:
					break
			used |= 1 << k
			off += Vector2(sz * 0.59999996 * LGT_CLOUD_DIRS[k].x, h * 0.39999998 * LGT_CLOUD_DIRS[k].y)
			bright = rng.tt_float() * 0.19999999 + 0.7
			size.x = sz * (rng.tt_float() * 0.19999999 + 0.9)
			size.y = h * (rng.tt_float() * 0.19999999 + 0.9)
		var fx := 1.0 if rng.tt_int() & 1 else -1.0
		var fy := 1.0 if rng.tt_int() & 1 else -1.0
		c.clouds.append({pos = start + right * off.x + up * off.y, x = right * size.x * fx, y = up * size.y * fy, bright = bright,
				shown = false})


## FUN_001580a0: the glow under the target and 2..4 sparks to either side of the way back to the origin.
func _lgt_sparks(c: Dictionary) -> void:
	var tgt: Vector3 = c.target
	c.spark = {pos = tgt - Vector3(0.0, LGT_SPARK_DROP, 0.0), t = 0}
	var dir := Vector3(tgt.x, 0.0, tgt.z).normalized()
	for sgn in [-1.0, 1.0]:
		for j in rng.tt_int() % 3 + 2:
			var ang: float = 0.5 + sgn * (rng.tt_float() * 0.6666666 + 0.3333333) * 0.25
			var v := Basis(Vector3.UP, ang * TAU) * dir          # FUN_001012b0: about y
			var size := (rng.tt_float() * 0.19999999 + 0.9) * LGT_BIT_SIZE
			c.bits.append({pos = tgt, vel = v * ((rng.tt_float() * 0.39999998 + 0.79999995) * 6.0 * LGT_DT),
					g = (rng.tt_float() * 3.0 + 0.7) * 0.099999994 * LGT_DT, spin = LGT_DT * (-0.5 if v.x > 0.0 else 0.5),
					alpha = 1.0, half = size * 0.5, turn = rng.tt_float()})


## FUN_001591b8: one frame of the sparks (they belong to the controller and outlive the record's strike).
static func lgt_bits_step(bits: Array) -> void:
	var i := 0
	while i < bits.size():
		var q: Dictionary = bits[i]
		q.vel.y -= q.g
		q.pos += q.vel
		q.turn += q.spin
		q.alpha *= LGT_BIT_FADE
		if q.alpha < LGT_OFF:
			bits.remove_at(i)
		else:
			i += 1


## One frame of the lightning; runs before StageAnim.step, which reads the weight words it writes. `anim` gives the world
## matrices type 23 places its targets with (last frame's) and the weight words.
func lightning_step(cam: Vector3, anim: StageAnim = null) -> void:
	for m in meteors:
		_meteor_step(m, anim)
	if lightning.is_empty():
		return
	lgt.frame += 1
	lgt_se_step()                       # its task was made before LgtSuper's: it takes last frame's requests [L]
	_lgt_super()
	for c in lightning:
		_lgt_ctrl(c, cam, anim)
		_lgt_bolts(c, cam)
		for cl in c.clouds:                 # FUN_00158e40: shown once every bolt of the strike is built
			if not cl.shown and int(c.made) == int(c.done):
				cl.shown = true
		if not c.spark.is_empty():
			c.spark.t += 1
			if int(c.spark.t) >= LGT_SPARK_LIFE:
				c.spark = {}
		lgt_bits_step(c.bits)
		_lgt_draw(c)


func _lgt_draw(c: Dictionary) -> void:
	if c.mesh:
		var quads := []
		for bo in c.bolts:
			if not bo.shown:
				continue
			var a: float = minf(c.flash * bo.bright, LGT_ALPHA_MAX)
			for k in (bo.verts as Array).size() - 1:
				var s0: Array = bo.verts[k]
				var s1: Array = bo.verts[k + 1]
				quads.append([s0[0], s0[1], s1[0], s1[1], a, s0[2], s1[2]])
		_lgt_fill(c.mesh, quads)
	if c.cloud_mesh:
		var quads := []
		for cl in c.clouds:
			if cl.shown:
				var p: Vector3 = cl.pos
				var x: Vector3 = cl.x * 0.5
				var y: Vector3 = cl.y * 0.5
				quads.append([p - x + y, p + x + y, p - x - y, p + x - y, minf(c.shown * cl.bright, LGT_ALPHA_MAX), 0.0, 1.0, true])
		_lgt_fill(c.cloud_mesh, quads)
	if c.spark_mm:
		var mm: MultiMesh = (c.spark_mm as MultiMeshInstance3D).multimesh
		var on: bool = not c.spark.is_empty()
		mm.set_instance_transform(0, Transform3D(Basis.IDENTITY, c.spark.pos if on else Vector3.ZERO))
		mm.set_instance_custom_data(0, Color(LGT_SPARK_HALF.x, LGT_SPARK_HALF.y, 0.0, 0.0))
		mm.set_instance_color(0, Color(1, 1, 1, clampf(c.flash * 0.5, 0.0, 1.0) if on else 0.0))
	if c.bit_mm:
		var mm: MultiMesh = (c.bit_mm as MultiMeshInstance3D).multimesh
		for i in LGT_BITS:
			var on: bool = i < c.bits.size()
			var q: Dictionary = c.bits[i] if on else {}
			mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, q.pos if on else Vector3.ZERO))
			mm.set_instance_custom_data(i, Color(q.half, q.half, q.turn, 0.0) if on else Color(0, 0, 0, 0))
			mm.set_instance_color(i, Color(1, 1, 1, q.alpha if on else 0.0))


## Quads [p00, p10, p01, p11, alpha, v0, v1(, uv by corner)]: bolt segments take u 0 / 1 across and v0 / v1 along, clouds
## the template UVs (0x3db7c0: (0, 0) top left .. (1, 1) bottom right).
static func _lgt_fill(mi: MeshInstance3D, quads: Array) -> void:
	var am := mi.mesh as ArrayMesh
	am.clear_surfaces()
	if quads.is_empty():
		return
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var col := PackedColorArray()
	var idx := PackedInt32Array()
	for q in quads:
		var b := v.size()
		v.append_array([q[0], q[1], q[2], q[3]])
		var c := GsDepth.stored(Color(1, 1, 1, float(q[4])))
		col.append_array([c, c, c, c])
		if q.size() > 7:
			uv.append_array([Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)])
		else:
			uv.append_array([Vector2(0, q[5]), Vector2(1, q[5]), Vector2(0, q[6]), Vector2(1, q[6])])
		idx.append_array([b, b + 1, b + 2, b + 2, b + 1, b + 3])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_COLOR] = col
	arr[Mesh.ARRAY_INDEX] = idx
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)


## Flip-book strips (type 26, 0116; FUN_00288c00, init FUN_00288588, update FUN_00288a68, draw hook FUN_00288b48; manager
## FUN_00287f20 / FUN_00288008, join FUN_002880a0, update FUN_00288320, alpha FUN_002884a8; docs/formats/stage-geometry.md 3.3
## "Flip-book strips"): the records join groups by `a`; a group waits `b (0.25 + 0.15 r)` s, plays every strip of the group
## once through its `cols x rows` cells at point 0's z frames a second (a strip with a sound point, the last point when np is
## even, plays 0xce there through FUN_0027c460: `sounds`),
## and when all are done waits `b (0.75 + 0.5 r)` s again (b = the largest of the group).  A strip is a triangle strip of
## (np - 1) / 2 vertices (odd points: position, even points: (u, v, alpha) in cell units); alpha x the facing of the camera
## towards the strips' mean direction (1 beyond 0, 0 below -0.5).  Draw type 9, texture 0, ALPHA 0x44.
const TYPE_FLIPBOOK := 26
const FB_GROUPS := 16                   # FUN_002880a0: group ids below 16
const FB_FIRST := Vector2(0.25, 0.14999999)   # first wait: b (0.25 + 0.15 r)
const FB_AGAIN := Vector2(0.75, 0.5)          # later waits: b (0.75 + 0.5 r)
const FB_FACING_OFF := -0.5
const FB_SOUND := 0xce

var flipbooks: Array = []               # [{tex, group, cols, rows, dur, verts, uvs, alpha, on, t, frame, col, row, mesh}]
var fb_groups := {}                     # group id -> {interval, wait, armed}
var fb_dir := Vector3.ZERO              # +0xb0: the strips' mean position, normalised
var fb_alpha := 1.0                     # DAT_00468368


func _flipbook(o: Dictionary) -> Dictionary:
	var pts: Array = o.points
	var n := (pts.size() - 1) / 2
	if pts.size() <= 3 or o.textures.is_empty() or int(o.a) >= FB_GROUPS:
		return {}
	var fb := {tex = _tex(o, 0), group = int(o.a), cols = int(pts[0][0]), rows = int(pts[0][1]), dur = 1.0 / float(pts[0][2]),
			verts = [], uvs = [], alpha = [], on = false, t = 0.0, frame = 1, col = 0, row = 0, mesh = null}
	var c := Vector3.ZERO
	for i in n:
		var p: Array = pts[1 + 2 * i]
		var q: Array = pts[2 + 2 * i]
		fb.verts.append(Vector3(p[0], p[1], p[2]))
		fb.uvs.append(Vector2(q[0] / fb.cols, q[1] / fb.rows))
		fb.alpha.append(float(q[2]))
		c += Vector3(p[0], p[1], p[2])
	fb.centre = c / n
	fb.sound = null                     # +0xa4 / +0xb0: the sound point
	if pts.size() > 2 * n + 1:
		var q: Array = pts[pts.size() - 1]
		fb.sound = Vector3(q[0], q[1], q[2])
	return fb


## FUN_002880a0 for every strip in record order: its group's interval is the largest b, the first wait b (0.25 + 0.15 r).
func _flipbook_groups(objects: Array) -> void:
	var k := 0
	var sum := Vector3.ZERO
	for o in objects:
		if int(o.type) != TYPE_FLIPBOOK or k >= flipbooks.size():
			continue
		var fb: Dictionary = flipbooks[k]
		k += 1
		var b := float(o.b)
		var g: Dictionary = fb_groups.get(fb.group, {})
		if g.is_empty() or b > float(g.interval):
			fb_groups[fb.group] = {interval = b, wait = b * (FB_FIRST.x + FB_FIRST.y * rng.libc_float()), armed = true}
		sum += fb.centre
	if not flipbooks.is_empty():
		fb_dir = (sum / flipbooks.size()).normalized()


## The camera factor: forward (x, z) . the strips' direction -> 1 at >= 0, 2 d + 1 down to -0.5, then 0.
static func fb_facing(forward: Vector3, dir: Vector3) -> float:
	var d := Vector3(forward.x, 0.0, forward.z).dot(dir)
	return 0.0 if d < FB_FACING_OFF else (d + d + 1.0 if d < 0.0 else 1.0)


## One frame: the manager's group timers, then the strips playing; `cam` = the camera transform.
func flipbook_step(cam: Transform3D, dt: float) -> void:
	if flipbooks.is_empty():
		return
	fb_alpha = fb_facing(-cam.basis.z, fb_dir)
	for id in fb_groups:
		var g: Dictionary = fb_groups[id]
		if g.wait > 0.0:
			g.wait -= dt
			continue
		var members := flipbooks.filter(func(f): return f.group == id)
		if g.armed:
			g.armed = false
			for f in members:
				f.on = true
				if f.sound != null:
					sounds.append([FB_SOUND, f.sound])
		if not members.any(func(f): return f.on):
			g.armed = true
			g.wait = g.interval * (FB_AGAIN.x + FB_AGAIN.y * rng.libc_float())
	for f in flipbooks:
		if f.on:
			flipbook_advance(f, dt)
		_fb_draw(f)


## FUN_00288a68: the cell steps every `dur` seconds, row by row; after the last cell the strip stops and rewinds.
static func flipbook_advance(f: Dictionary, dt: float) -> void:
	f.t += dt
	if f.t >= float(f.frame) * f.dur:
		f.frame += 1
		f.col += 1
		if f.col >= f.cols:
			f.col = 0
			f.row += 1
			if f.row >= f.rows:
				f.t = 0.0
				f.frame = 0
				f.on = false
				f.row = 0


func _fb_draw(f: Dictionary) -> void:
	if f.mesh == null:
		return
	var am := (f.mesh as MeshInstance3D).mesh as ArrayMesh
	am.clear_surfaces()
	if not f.on or fb_alpha <= 0.0:
		return
	var off := Vector2(float(f.col) / f.cols, float(f.row) / f.rows)
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var col := PackedColorArray()
	var n: int = f.verts.size()
	for k in n - 2:                         # the strip as triangles
		for j in 3:
			var i := k + j
			v.append(f.verts[i])
			uv.append((f.uvs[i] as Vector2) + off)
			col.append(GsDepth.stored(Color(1, 1, 1, clampf(float(f.alpha[i]) * fb_alpha, 0.0, 1.0))))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_COLOR] = col
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
