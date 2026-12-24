class_name WeaponTrail
extends RefCounted
## The weapon trails of the motion-script commands 1000 `WEAPON_TRAIL` / 1024 (docs/formats/motion-commands.md 5; A10
## addresses, identical in B03).  The executor (case 1000, 0x176378) passes a1 slot (0..26), a2 time (0x7fff = to the motion's
## end: running channel +0x10 - +8; bit 0x8000 = frozen, the attack's end), a3 points (< 0: 10, at most 14), a4 mode, a5 hue
## (0xff = the fighter's, < 0xc0 = a5 / 32 sextants, 0xc0 / 0xc1 = white), a6 half scale (alpha only; 0 with 7 arguments),
## a7 palette (0x400 = the fighter's) and a8 the ALPHA entry; 1024 is the same with flags bit 0.  FUN_00217de0 turns mode
## -1 / 0 into 1 (slots 0x14 / 0x17 and resource 0x23: mode 2), >= 8 goes to the sprite system (FUN_002139e8 -> FUN_0020c588,
## FighterSprites, started by FighterFx); its jump table 0x4cf2e0 sends 1 / 6 / 7 to FUN_00218100 (kinds 0 / 3 (half scale, white) / 2) and 2 / 3 to
## FUN_00217560 [B03 0x217078] (kind 1, the ribbon below).  Slot 1 needs table 0x43a260[resource] >= 2.
## * A slot's master (FUN_00216368, fighter +0x3c28 + 12 slot, update FUN_00216e58) is reused by a new command
##   (FUN_00216b68: time, scale, alpha 1, fade -1/14 (frozen -1/24), points, flags, colours; the point count n goes on);
##   1004 (FUN_002164f0 / FUN_00216498) sets its time to 0.  A frame: n moves one toward the points while time > 0, else
##   drops by 2; with n >= 3 the geometry is rebuilt; time -= tick; once time <= 0 the slot is free and alpha += fade
##   until n < 1 or alpha <= 0 ends it.  A frozen trail (bit 8) keeps its geometry once time is over.
## * Its sampler (FUN_00218c50, fighter +0x3c24 + 12 slot) records every frame, into rings of 16, the tip and the base:
##   two vectors of table 0x440100 (row 0x442780[0x442998[res][x]], (x, matrix slot) = 0x43fd38[res][slot]) through the
##   slot's world matrix (FUN_0020a698; its first run takes last frame's matrices, FUN_00218ec8).
## * Geometry: rim A = the uniform cubic B-spline (0x528c00, 8 points between) of the tips [h, h, h+1 .. h+n-1, h+n-1] plus
##   the last control point (FUN_00215cc0); centre B = the same of lerp(tip, base, 1 - (k / (n + 1))^3) (FUN_002190e0), so
##   the band narrows onto the tip path at the tail; flag 1: natural cubic splines through the n points, 6 between
##   (FUN_00215e68 / FUN_002160f0).  A triangle strip (FUN_00218558) of pairs (B, UV (0.5, 0.5), colour c1 -> c3) and (A,
##   UV ((sin 2 pi s + 1) / 2, (1 - cos 2 pi s) / 2), colour c0 -> c2), s = A's arc length 0..1 (FUN_00216d70): the circular
##   sprites (a notch at the top) wrap the trail around their centre.  c0..c3 = HSV (FUN_0011b098) of the kind's table
##   (FUN_00217380) with the hue code; alpha x scale x fade.
## * Texture: the EFFECT pool's set (a2/0000, fx_0000.glb `sc3_fx_pack`), kind -> 0x442e88 {sprite 14 / 14 / 15 / 17..24
##   (8 frames, no palette) / 16}, drawn with CBP + palette (FUN_002065c0 / FUN_00119240).  Draw type 9, context 2, ALPHA_2 =
##   ALPHA_REGS[a8] (B03 0x439e50 / A10 0x43a450, a u64 an entry, FUN_00218100 / FUN_002161a0 into the draw header +0) [C code
##   + states]: entry 0 = 0x48, Cs As + Cd with As = the vertex alpha (alpha x scale x fade, capped at 255 / 128) x the texel's,
##   so the fade dims the band; entry 5 = 0x44, (Cs - Cd) As + Cd (`blend_of`); depth test without depth writes [L].
## * The ribbon (modes 2 / 3: kind 1 with its own draw task, B03 FUN_00217078 / FUN_002173e8 / FUN_00217548 / FUN_00218070)
##   [C code, 2026-11-24]: the tips' curve only (the master's update FUN_00216970 rebuilds it into the task's +0x4500), taken
##   into view space, its arc length normalised (FUN_00216888); the half width ramps from 0 by w / k over the k leading points
##   whose arc length is below 0.1, then down by w / (n - k - 1); each point's offset is the view-space segment direction turned
##   a quarter turn about the view axis and normalised (FUN_00213d40: kept below 1e-7; FighterSprites.quarter, whose sense is
##   [L]) times the width, averaged with the previous segment's; side A = p - e with the circle's UV of its arc length, side
##   B = p + e with UV (0.5, 0.5); colours, alpha and texture as the band's (kind 1).  The width (FUN_002178f8): mode 2 0.04
##   (0.02 on the eye slots 0x19 / 0x1a; 0.08 for resource 0x23 when its mode came from -1 / 0), mode 3 0.025 (0.005 on the
##   eyes).
## * The samplers of the slots 10 .. 26 (FUN_00218768 [B03]: the matrix slot of 0x442edc [B03] and the vector pair of
##   0x442b48 [B03], resource-independent; 0x19 / 0x1a are the eyes, matrix slots 64 / 72) [C code].
## * Two matrices (FUN_0020a2f8 [B03]: the tip through one slot, the base through another; a missing vector is the slot's
##   origin) [C code]: resources 0xb / 0x4b (Ivy, Aurelia) sample every slot below 10 at tip = slot 0x1f x the row's tip, base =
##   slot 0x1d x its base (slot 9 on the row of the table's first entry); slot 9 of the other resources takes the springs of the
##   fighter's chains flagged 2 (tip) and 1 (base) (FUN_001cc0e8 on fighter +0xbc0: the first spring whose +0x3e has the
##   bits, its +0x10 = the bone's index byte) and reads their index bytes as matrix slots, so it samples the origins of the
##   bones two indices lower (the array holds index k at slot k + 2): Lizardman's SHIPPO10 / SHIPPO01 give 137 / 90 (model
##   0080), his tail's eighth segment and a thigh helper; without both springs the sampler is not made (`trail_sampler`).
## Checked against the game: `tests/test_trail_capture.gd` with SC3_TRAIL_CAPTURE (tools/trail_capture.py on attract bouts forced
## to Ivy vs Lizardman: the samplers' slots and vectors, every ring record and first run, slot 9's springs, and with P2's pads
## scripted (`tools/pad_scenarios.json` lizard_slot9, trail_attract3.json) Lizardman's slot 9 itself; motion-commands.md 5).
## Resource 0x4b (Aurelia) is unreachable in the arcade and runs Ivy's code.
## The hit colours (flags 2, fighter +0x3b80, FUN_00216768) are unreachable: no trail start passes flags bit 1 (docs/formats/
## motion-commands.md 5 "Trail colours"), so they are not ported.  Flags bit 4 (slots 0x14 / 0x17 at mode -1 / 0) only picks
## the sampler task's list (FUN_00210330's first argument: 2 x side + 4 + bit, the game's update order) and moves nothing.

const RING := 16
const SLOTS := 27
const POINTS := 10                        # a3 < 0
const POINTS_MAX := 14
const FADE := -0.0714285672                # 0xbd924924
const FADE_FROZEN := -0.041666664         # 0xbd2aaaaa
const TO_END := 0x7fff
const FROZEN_TIME := 0x8000
const NATURAL := 1                        # flags (master +0x7c)
const FROZEN := 8
const HOLD := 0x10
const BSPLINE_STEPS := 8                  # FUN_00215cc0(.., 8, ..): 9 points a segment (10 on the last)
const NATURAL_STEPS := 6                  # FUN_00215df8(.., 6): 7 points a segment, then the last point
const MODE_KINDS := {1: 0, 6: 3, 7: 2}
const WHITE := 0xc1
const HUE_OWN := 0xff
const PALETTE_OWN := 0x400
const PALETTE_DEFAULT := 0xd
const PALETTE_LAST := 0x16
const MODE6_SCALE := 0.5
const WIDE_SLOTS := [0x14, 0x17]          # mode -1 / 0 -> 2 (and flags bit 4, not ported)
const WIDE_RESOURCE := 0x23
const GATED_SLOT := 1                     # slot 1 needs SLOT1_GATE[res] >= 2
const ALPHA5_CHARS := [0x26, 0x27]        # mode 0: ALPHA entry 5
const ALPHA5_ENTRY := 5
const RIBBON_KIND := 1                    # modes 2 / 3 (FUN_00217078's kind)
const EYE_SLOTS := [0x19, 0x1a]
## FUN_002178f8: the ribbon's half width per mode, [other slots, the eye slots]; resource 0x23's mode-2 width from mode -1 / 0.
const RIBBON_WIDTHS := {2: [0.04, 0.02], 3: [0.024999999, 0.005]}
const RIBBON_WIDTH_RES23 := 0.08
const RIBBON_LEAD := 0.099999994          # FUN_00217548: the leading points below this arc length widen the ribbon
const SPECIAL_FIRST := 10
const BONE_SLOT := 9                      # FUN_00218768: slot 9 samples two flagged springs' slots (FUN_001cc0e8)
const BONE_TIP_FLAG := 2
const BONE_BASE_FLAG := 1
const TWO_MATRIX_RESOURCES := [0xb, 0x4b] # Ivy, Aurelia: slots 0 .. 9 through two matrix slots (FUN_0020a2f8)
const TWO_MATRIX_TIP := 0x1f
const TWO_MATRIX_BASE := 0x1d
## FUN_00218768 [B03] for the slots 10 .. 26: (matrix slot, tip, base) of 0x442edc / 0x442b48 [B03].
const SPECIAL_SAMPLERS := [
	[2, Vector3(0.43999997, 0, 0), Vector3.ZERO], [5, Vector3(0, 0, 0.21999998), Vector3(0, 0, -0.039999995)],
	[7, Vector3(0.29999995, 0, 0), Vector3(-0.09999999, 0, 0)], [8, Vector3(0.29999995, 0, 0), Vector3(-0.09999999, 0, 0)],
	[9, Vector3(0.09999999, 0, 0), Vector3(-0.029999997, 0, 0)], [11, Vector3(0.29999995, 0, 0), Vector3(-0.09999999, 0, 0)],
	[12, Vector3(0.29999995, 0, 0), Vector3(-0.09999999, 0, 0)], [13, Vector3(0.09999999, 0, 0), Vector3(-0.029999997, 0, 0)],
	[14, Vector3.ZERO, Vector3(0.29999995, 0, 0)], [15, Vector3(0.44999996, 0, 0), Vector3(-0.09999999, 0, 0)],
	[16, Vector3(0.54999995, 0, 0), Vector3(-0.09999999, 0, 0)],
	[17, Vector3(0.039999995, -0.31999996, 0), Vector3(0.019999998, 0.15999998, 0)],
	[15, Vector3(0.44999996, 0, 0), Vector3(-0.09999999, 0, 0)], [20, Vector3(0.54999995, 0, 0), Vector3(-0.09999999, 0, 0)],
	[21, Vector3(0.039999995, -0.31999996, 0), Vector3(0.019999998, 0.15999998, 0)],
	[64, Vector3(0, 0, 0.019999998), Vector3(0, 0, 0.009999999)], [72, Vector3(0, 0, 0.019999998), Vector3(0, 0, 0.009999999)]]
## Per kind (0x442e88 + 16 kind): sprite id, palette applies (+8 != -1), frames (+0xc).
const KIND_SPRITE := {0: [14, true, 1], 1: [14, true, 1], 2: [15, true, 1], 3: [17, false, 8], 4: [16, true, 1]}
## Per kind (0x442de0 -> 0x528e40.., FUN_00217380): (h, s, v, a) of the head rim, head centre, tail rim, tail centre.
const KIND_HSVA := {
	0: [[0.0, 0.79999995, 0.79999995, 1.0], [0.0, 0.7, 0.7, 0.9], [0.0, 0.5, 0.5, 0.39999998], [0.0, 0.19999999, 0.0, 0.0]],
	1: [[0.0, 0.79999995, 0.79999995, 1.0], [0.0, 0.79999995, 0.79999995, 1.0], [0.0, 0.19999999, 0.0, 0.0], [0.0, 0.19999999, 0.0, 0.0]],
	2: [[0.0, 1.0, 1.0, 1.0], [0.0, 1.0, 1.0, 0.9], [0.0, 1.0, 1.0, 0.39999998], [0.0, 1.0, 1.0, 0.0]],
	3: [[0.0, 0.59999996, 1.0, 1.0], [0.0, 0.59999996, 1.0, 1.0], [0.0, 0.59999996, 1.0, 1.0], [0.0, 0.59999996, 1.0, 1.0]],
	4: [[0.0, 1.0, 1.0, 1.0], [0.0, 1.0, 1.0, 0.9], [0.0, 1.0, 1.0, 0.39999998], [0.0, 1.0, 1.0, 0.0]]}
## ALPHA_2 per entry a8: the u64 at B03 0x439e50 + 8 a8 (A10 0x43a450), which FUN_00218100 (FUN_002161a0 on a restart) writes
## into the draw header +0 [C code; every trail of the 30 strong-hit states draws with 0x48, Night Terror's mode-0 bands with
## 0x44].  The scripts pass no a8 (none of the 9495 commands 1000 / 1024 of the KH11 packages), so entry 0 and Abyss's / Night
## Terror's entry 5 are the only ones reached.
const ALPHA_REGS := [0x48, 0x42, 0x89, 0x09, 0x49, 0x44, 0x01, 0x54, 0x2a]
const GS_CD := 1                          # ALPHA's A / B / D selectors: 0 Cs, 1 Cd (2, and the reserved 3, are 0)
const GS_C_AD := 1                        # C: 0 As, 1 Ad, 2 FIX
const GS_C_FIX := 2
## The GS blend (A - B) C + D of `blend_of` as Godot's premultiplied blend `ALBEDO + Cd (1 - ALPHA)`: Cs x (src.x + src.y As)
## + Cd x (dst.x + dst.y As), As = the texel's alpha x the vertex alpha (GS modulate, the texels' 0x80 at 1.0).
const SHADER := """
shader_type spatial;
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled;
uniform sampler2D tex : filter_linear;
uniform vec2 src = vec2(0.0, 1.0);
uniform vec2 dst = vec2(1.0, 0.0);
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
	vec4 f = tint_w / over_w;
	float a_s = gs_as(t.a, f.a) / 128.0;
	vec3 c = gs_cs(t.rgb, f.rgb) * (src.x + src.y * a_s);
	ALBEDO = (dst.y == 0.0 ? floor(c) : c) / 255.0;    // the shift of a share that does not hang on Cd (GsDepth.funcs)
	ALPHA = 1.0 - (dst.x + dst.y * a_s);
}
"""
## Per fighter id (+0x2320): the hue in sextants (0x439ae0) and the palette (0x439ea0) of hue code 0xff / palette 0x400.
const HUES := [0.0, 0.0, 1.25, 3.0, 2.0, 2.5, 5.75, 3.0, 1.0, 0.5, 0.0, 4.5, 3.0, 5.5, 2.5, 2.0, 3.5, 4.5, 0.5, 4.25, 0.0,
	1.0, 3.5, 5.5, 0.0, 4.625, 1.5, 3.25, 3.75, 2.0, 1.0, 0.75, 4.25, 2.0, 3.0, 5.0, 4.5, 2.5, 4.625, 4.625, 4.0, 4.0, 4.0, 4.0,
	4.0, 4.0, 4.0, 4.0, 0.15625, 4.0, 4.0, 4.0, 4.0, 4.0, 4.0, 4.0, 4.0, 4.0, 4.0, 4.0, 4.0, 4.0, 4.0, 4.0, 4.0, 0.5, 1.0, 1.5,
	2.0, 2.5, 3.0, 3.5, 4.0, 4.0, 5.0, 0.5, 1.5, 0.0, 0.5, 5.5, 4.0, 2.0, 4.0, 4.0, 2.5, 4.0, 4.0, 4.0, 5.5, 0.0, 0.5, 1.0, 1.5]
const PALETTES := [0, 0, 2, 6, 4, 5, 11, 6, 2, 1, 0, 9, 6, 11, 5, 4, 7, 9, 1, 1, 0, 2, 7, 11, 0, 9, 3, 7, 8, 4, 2, 2, 8, 4,
	6, 10, 9, 5, 13, 13, 8, 8, 8, 8, 8, 8, 8, 8, 0, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 1, 2, 3, 4, 5, 6, 7, 8, 8,
	10, 1, 3, 0, 1, 11, 8, 4, 8, 8, 5, 8, 8, 8, 11, 0, 1, 2, 3]
## Per resource id (+0x2324): table 0x43a260 (slot 1 needs >= 2).
const SLOT1_GATE := [1, 2, 1, 2, 2, 2, 2, 1, 1, 1, 1, 1, 2, 1, 2, 2, 1, 1, 1, 2, 2, 1, 2, 2, 2, 2, 1, 5, 2, 1, 2, 1, 1, 2, 2,
	3, 7, 1, 7, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2, 2, 2, 2, 1, 1, 2, 1, 1, 2, 2, 2,
	2, 1, 2, 2, 2, 2, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1, 1]
## Per resource id: for trail slots 0..8 the pairs (matrix-array slot, vector row) of 0x43fd38 / 0x442998 / 0x442780.
const TRAIL_ROWS := [
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 0
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 1
	[23, 13, 24, 0, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 2
	[23, 24, 24, 24, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 3
	[23, 35, 24, 35, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 4
	[23, 46, 24, 46, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 5
	[23, 57, 24, 68, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 6
	[23, 119, 23, 119, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 7
	[23, 79, 24, 0, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 8
	[23, 80, 24, 0, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 9
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 10
	[23, 81, 24, 82, 25, 82, 26, 82, 27, 82, 28, 82, 29, 82, 30, 82, 31, 82],  # 11
	[23, 83, 24, 0, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 12
	[23, 94, 24, 0, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 13
	[23, 105, 24, 106, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 14
	[23, 107, 24, 118, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 15
	[23, 1, 24, 12, 25, 12, 26, 12, 27, 12, 28, 12, 29, 12, 30, 12, 31, 12],  # 16
	[23, 119, 23, 119, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 17
	[23, 130, 24, 0, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 18
	[23, 141, 24, 142, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 19
	[23, 143, 24, 154, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 20
	[23, 165, 24, 0, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 21
	[23, 176, 24, 187, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 22
	[23, 191, 24, 202, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 23
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 24
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 25
	[23, 214, 24, 0, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 26
	[23, 1, 29, 12, 30, 0, 24, -1, 26, -1, 25, -1, 27, -1, 28, -1, 31, -1],  # 27
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 28
	[23, 1, 24, 12, 25, 12, 26, 12, 27, 12, 28, 12, 29, 12, 30, 12, 31, 12],  # 29
	[23, 35, 24, 35, 25, 35, 26, 35, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 30
	[23, 1, 24, 12, 25, 12, 26, 12, 27, 12, 28, 12, 29, 12, 30, 12, 31, 12],  # 31
	[23, 1, 24, 12, 25, 12, 26, 12, 27, 12, 28, 12, 29, 12, 30, 12, 31, 12],  # 32
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 33
	[23, 287, 24, 288, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 34
	[23, 289, 23, 290, 23, 291, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 35
	[23, 292, 23, 293, 25, 0, 26, 0, 27, 0, 23, 294, 23, 295, 30, 0, 31, 0],  # 36
	[23, 1, 24, 12, 25, 12, 26, 12, 27, 12, 28, 12, 29, 12, 30, 12, 31, 12],  # 37
	[23, 292, 23, 293, 25, 0, 26, 0, 27, 0, 23, 294, 23, 295, 30, 0, 31, 0],  # 38
	[23, 296, 23, 0, 25, -1, 26, -1, 27, -1, 28, -1, 29, -1, 30, -1, 31, -1],  # 39
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 40
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 41
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 42
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 43
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 44
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 45
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 46
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 47
	[23, 297, 24, 0, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 48
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 49
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 50
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 51
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 52
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 53
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 54
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 55
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 56
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 57
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 58
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 59
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 60
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 61
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 62
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 63
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 64
	[23, 1, 24, 298, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 65
	[23, 299, 24, 299, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 66
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 67
	[23, 300, 24, 0, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 68
	[23, 94, 24, 0, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 69
	[23, 301, 24, 301, 23, 302, 24, 302, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 70
	[23, 83, 24, 0, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 71
	[23, 303, 24, 0, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 72
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 73
	[23, 304, 24, 0, 25, -1, 26, -1, 27, -1, 28, -1, 29, -1, 30, -1, 31, -1],  # 74
	[23, 81, 24, 82, 25, 82, 26, 82, 27, 82, 28, 82, 29, 82, 30, 82, 31, 82],  # 75
	[23, 305, 24, 306, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 76
	[23, 119, 24, 119, 25, 119, 26, 119, 27, 119, 28, 119, 29, 119, 30, 119, 31, 119],  # 77
	[23, 57, 24, 68, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 78
	[23, 56, 24, 56, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 79
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 80
	[23, 35, 24, 35, 25, 35, 26, 35, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 81
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 82
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 83
	[23, 307, 24, 307, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 84
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 85
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 86
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 87
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 88
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 89
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 90
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 91
	[23, 1, 24, 12, 25, 0, 26, 0, 27, 0, 28, 0, 29, 0, 30, 0, 31, 0],  # 92
]
## Vector rows of 0x440100 (0x20 bytes): the tip and the base in the slot's frame (-1: the zeros before the table).
const TRAIL_VECTORS := {
	-1: [Vector3.ZERO, Vector3.ZERO],
	0: [Vector3(0.25, 0.0, 0.0), Vector3(-0.25, 0.0, 0.0)],
	1: [Vector3(0.95, 0.0, 0.072), Vector3(0.078999996, 0.0, -0.036999997)],
	12: [Vector3(0.866, 0.0, 0.077), Vector3(0.0819999948, 0.0, 0.019)],
	13: [Vector3(0.95, 0.0, 0.02), Vector3(0.0, 0.0, 0.0)],
	24: [Vector3(0.5, 0.0, 0.0), Vector3(0.0, 0.0, 0.0)],
	35: [Vector3(0.48499998, 0.0, 0.0), Vector3(-0.01, 0.0, 0.0)],
	46: [Vector3(0.54499996, 0.0, 0.0), Vector3(0.09999999, 0.0, 0.0)],
	56: [Vector3(0.4899, 0.0, 0.0), Vector3(-0.0138, 0.0, 0.0)],
	57: [Vector3(0.71999997, 0.0, 0.0), Vector3(0.09999999, 0.0, 0.0)],
	68: [Vector3(0.0, -0.19999999, 0.0), Vector3(0.0, 0.19999999, 0.0)],
	79: [Vector3(0.75079995, 0.0, 0.0), Vector3(0.27999997, 0.0, 0.0)],
	80: [Vector3(1.0, 0.0, 0.03), Vector3(0.13999999, 0.0, 0.0)],
	81: [Vector3(0.19999999, 0.0, 0.0), Vector3(-0.19999999, 0.0, 0.0)],
	82: [Vector3(0.09999999, 0.0, 0.0), Vector3(-0.09999999, 0.0, 0.0)],
	83: [Vector3(1.0, 0.0, 0.0), Vector3(-1.0, 0.0, 0.0)],
	94: [Vector3(0.85999995, 0.0, 0.0), Vector3(0.06, 0.0, 0.0)],
	105: [Vector3(0.679999948, 0.0, -0.14999999), Vector3(0.19999999, 0.0, -0.14999999)],
	106: [Vector3(0.0, -0.19999999, 0.0), Vector3(0.0, 0.32, 0.0)],
	107: [Vector3(0.95, 0.0, 0.072), Vector3(0.078999996, 0.0, -0.036999997)],
	118: [Vector3(0.866, 0.0, 0.077), Vector3(0.0819999948, 0.0, 0.019)],
	119: [Vector3(1.52, 0.0, 0.0), Vector3(0.12, 0.0, 0.0)],
	130: [Vector3(0.75, 0.0, 0.0), Vector3(0.0, 0.0, 0.0)],
	141: [Vector3(1.0, 0.0, 0.0), Vector3(0.125, 0.0, 0.0)],
	142: [Vector3(0.9, 0.0, 0.049999997), Vector3(0.11, 0.0, 0.0)],
	143: [Vector3(1.01, 0.0, 0.0), Vector3(0.125, 0.0, -0.105)],
	154: [Vector3(0.705, 0.0, 0.03), Vector3(0.11, 0.0, 0.0)],
	165: [Vector3(1.0999999, 0.0, 0.0), Vector3(0.078999996, 0.0, 0.0)],
	176: [Vector3(0.45, -0.089999996, 0.0), Vector3(0.12, -0.089999996, 0.0)],
	187: [Vector3(0.45, -0.089999996, 0.0), Vector3(0.12, -0.089999996, 0.0)],
	191: [Vector3(0.71999997, 0.0, 0.0), Vector3(0.09999999, 0.0, 0.0)],
	202: [Vector3(0.0, -0.19999999, 0.0), Vector3(0.0, 0.19999999, 0.0)],
	214: [Vector3(0.885, 0.0, 0.03), Vector3(0.13999999, 0.0, 0.0)],
	287: [Vector3(0.7, 0.0, 0.02), Vector3(0.12, 0.0, 0.0)],
	288: [Vector3(0.9, 0.0, 0.0), Vector3(0.25, 0.0, 0.0)],
	289: [Vector3(0.619999945, 0.0, -0.049999997), Vector3(0.39999998, 0.0, -0.29999998)],
	290: [Vector3(-0.27999997, 0.0, 0.54999995), Vector3(0.049999997, 0.0, 0.5)],
	291: [Vector3(-0.32999998, 0.0, -0.5), Vector3(-0.45, 0.0, -0.19999999)],
	292: [Vector3(0.75, 0.0, -0.7), Vector3(0.9, 0.0, 0.0)],
	293: [Vector3(-1.0999999, 0.0, 0.0), Vector3(-0.59999996, 0.0, 0.0)],
	294: [Vector3(0.16, 0.0, 0.0), Vector3(-0.79999995, 0.0, 0.0)],
	295: [Vector3(0.9, 0.0, -0.099999994), Vector3(0.54999995, 0.0, 0.0)],
	296: [Vector3(2.0, 0.0, 0.0), Vector3(0.12, 0.0, 0.0)],
	297: [Vector3(0.82, 0.0, 0.0), Vector3(0.078999996, 0.0, 0.0)],
	298: [Vector3(-0.03, 0.0, 0.39), Vector3(0.03, 0.0, -0.39)],
	299: [Vector3(0.35, 0.0, 0.0), Vector3(0.0, 0.0, 0.0)],
	300: [Vector3(1.0, 0.0, 0.03), Vector3(0.13999999, 0.0, 0.0)],
	301: [Vector3(0.29999998, -0.125, 0.0), Vector3(0.015, -0.16499999, 0.0)],
	302: [Vector3(-0.32999998, -0.175, 0.0), Vector3(-0.19999999, -0.11, 0.0)],
	303: [Vector3(1.6999999, 0.0, 0.0), Vector3(0.19999999, 0.0, 0.0)],
	304: [Vector3(0.75, 0.0, 0.0), Vector3(0.049999997, 0.0, 0.0)],
	305: [Vector3(0.41, 0.0, 0.06), Vector3(0.12, 0.0, -0.049999997)],
	306: [Vector3(0.09999999, 0.0, 0.0), Vector3(-0.09999999, 0.0, 0.0)],
	307: [Vector3(0.9, -0.59999996, 0.0), Vector3(0.12, -0.5, 0.0)]}
## The rows' width (the tip vector's w, 0x44010c + 0x20 row): the half width of the sprite system's streaks (FUN_0020d368).
const TRAIL_WIDTHS := {-1: 0.0, 0: 0.09599999, 1: 0.12799999, 12: 0.12799999, 13: 0.08, 24: 0.09599999, 35: 0.08, 46: 0.08,
	56: 0.24499999, 57: 0.08, 68: 0.25599998, 79: 0.12799999, 80: 0.12799999, 81: 0.099999994, 82: 0.08, 83: 0.09599999,
	94: 0.063999996, 105: 0.088, 106: 0.288, 107: 0.08, 118: 0.063999996, 119: 0.08, 130: 0.12799999, 141: 0.12799999,
	142: 0.063999996, 143: 0.12799999, 154: 0.063999996, 165: 0.16, 176: 0.09599999, 187: 0.09599999, 191: 0.08,
	202: 0.25599998, 214: 0.12799999, 287: 0.12799999, 288: 0.12799999, 289: 0.08, 290: 0.08, 291: 0.08, 292: 0.12799999,
	293: 0.12799999, 294: 0.09599999, 295: 0.12799999, 296: 0.08, 297: 0.16, 298: 0.54999995, 299: 0.12799999, 300: 0.12799999,
	301: 0.12799999, 302: 0.12799999, 303: 0.12799999, 304: 0.12799999, 305: 0.12799999, 306: 0.08, 307: 0.12799999}

var slot := 0
var kind := 0
var flags := 0
var time := 1.0                           # master +0x54
var scale := 1.0                          # +0x58 / +0x5c
var alpha := 1.0                          # +0x60
var fade := FADE                          # +0x64
var frame := 0                            # +0x68: the sprite frame
var shown_alpha := 1.0                    # alpha and frame of the last built frame (the draw comes before the step's fade)
var shown_frame := 0
var points := POINTS                      # +0x72
var n := 1                                # +0x74: points in use
var head := 0                             # +0x70: the sampler's ring position this trail draws from
var colours: Array = []                   # head rim, head centre, tail rim, tail centre (alpha x scale x fade at draw time)
var palette := 0
var alpha_reg: int = ALPHA_REGS[0]       # the draw header's ALPHA_2 (ALPHA_REGS[a8])
var done := false
var rim := PackedVector3Array()           # A
var centre := PackedVector3Array()        # B
var arc := PackedFloat32Array()           # A's arc length 0..1
var ribbon := false                       # kind 1's draw task (modes 2 / 3): the tips' curve as a view-facing ribbon
var width := 0.0                          # its task's +0xd8
var mesh: MeshInstance3D


## The tip / base recorder of one trail slot (FUN_00218c50): rings of RING world points, newest at `head`.
class Sampler:
	extends RefCounted
	var matrix_slot := 0
	var base_slot := -1                  # FUN_0020a2f8's second slot (-1: the base on matrix_slot too)
	var tip_local := Vector3.ZERO
	var base_local := Vector3.ZERO
	var width := 0.0                     # the row's width (TRAIL_WIDTHS)
	var tips := PackedVector3Array()
	var bases := PackedVector3Array()
	var head := 0

	func _init(slot_: int, tip: Vector3, base: Vector3) -> void:
		matrix_slot = slot_
		tip_local = tip
		base_local = base
		tips.resize(RING)
		bases.resize(RING)

	## The matrix slot of the base.
	func base_matrix_slot() -> int:
		return matrix_slot if base_slot < 0 else base_slot

	## FUN_00218fc8 / FUN_0020a698 (FUN_0020a7b8 & co. with two slots): one record through the slots' world matrices, `mb`
	## that of base_matrix_slot (null: `m`).  The game's third ring (+0x200: m's row 1, or the two origins' midpoint) is
	## written but never read (FUN_00218b38's two calls, B03 0x216b28 / 0x216c50, pass t0 = 0), so it is not kept.
	func record(m: Transform3D, mb: Variant = null) -> void:
		head = (head - 1) & (RING - 1)
		tips[head] = m * tip_local
		bases[head] = (m if mb == null else mb as Transform3D) * base_local


## `extras.sc3_fx_pack` of fx_0000.glb -> [{sprite id: Texture2D}, {sprite id: [Texture2D per palette]}].
static func load_pack(pack: Dictionary) -> Array:
	var sprites := {}
	var palettes := {}
	var sp: Dictionary = pack.get("sprites", {})
	for k in sp:
		sprites[int(k)] = _png(sp[k])
	var pl: Dictionary = pack.get("palettes", {})
	for k in pl:
		palettes[int(k)] = (pl[k] as Array).map(_png)
	return [sprites, palettes]


static func _png(b64: String) -> Texture2D:
	var img := Image.new()
	if img.load_png_from_buffer(Marshalls.base64_to_raw(b64)) != OK:
		return null
	return ImageTexture.create_from_image(img)


## FUN_00218768: the trail's sampler of slot `trail_slot` for resource `res`; `springs` = the index bytes of the fighter's
## springs flagged 2 and 1 (`bone_springs`, -1 none) for slot 9.  Null where the game makes none.
static func trail_sampler(res: int, trail_slot: int, springs := [-1, -1]) -> Sampler:
	if trail_slot >= 0 and trail_slot <= BONE_SLOT and res in TWO_MATRIX_RESOURCES:
		var row: Array = TRAIL_ROWS[res]
		var r := int(row[2 * trail_slot + 1] if trail_slot < BONE_SLOT else row[1])   # slot 9: the table's x = 0 (slot 0's)
		var v: Array = TRAIL_VECTORS.get(r, TRAIL_VECTORS[-1])
		var two := Sampler.new(TWO_MATRIX_TIP, v[0], v[1])
		two.base_slot = TWO_MATRIX_BASE
		two.width = TRAIL_WIDTHS.get(r, 0.0)
		return two
	if trail_slot == BONE_SLOT:
		if int(springs[0]) < 0 or int(springs[1]) < 0:
			return null
		var bones := Sampler.new(int(springs[0]), Vector3.ZERO, Vector3.ZERO)
		bones.base_slot = int(springs[1])
		return bones
	return sampler_for(res, trail_slot)


## FUN_001cc0e8 (flags 2, then 1) over `springs`, the fighter's `extras.sc3_swing.springs` (its chains' springs in bone order;
## a spring's index byte is its bone): [tip, base] index bytes, -1 where no spring has the flag's bits.
static func bone_springs(springs: Array) -> Array:
	var out := [-1, -1]
	for k in 2:
		var f := BONE_TIP_FLAG if k == 0 else BONE_BASE_FLAG
		for d in springs:
			if not bool(d.get("weapon", false)) and int(d.get("flags", 0)) & f == f:
				out[k] = int(d.get("bone", -1))
				break
	return out


## The table's sampler of trail slot `trail_slot` for resource `res` (null: a slot >= 9 or a resource without a row): the
## sprite system's weapon bones (FUN_0020ce80 [B03]) read it without FUN_00218768's two-matrix cases.
static func sampler_for(res: int, trail_slot: int) -> Sampler:
	if trail_slot >= SPECIAL_FIRST and trail_slot < SPECIAL_FIRST + SPECIAL_SAMPLERS.size():
		var sp: Array = SPECIAL_SAMPLERS[trail_slot - SPECIAL_FIRST]
		return Sampler.new(int(sp[0]), sp[1], sp[2])
	if trail_slot < 0 or trail_slot >= 9 or res < 0 or res >= TRAIL_ROWS.size():
		return null
	var row: Array = TRAIL_ROWS[res]
	var r := int(row[2 * trail_slot + 1])
	var v: Array = TRAIL_VECTORS.get(r, TRAIL_VECTORS[-1])
	var sm := Sampler.new(int(row[2 * trail_slot]), v[0], v[1])
	sm.width = TRAIL_WIDTHS.get(r, 0.0)
	return sm


## FUN_0011b098: hue in sextants, saturation toward white, value, alpha clamped to 0..2.
static func hsv(h: float, s: float, v: float, a: float) -> Color:
	if h >= 6.0:
		h = fmod(h, 6.0)
	var i := int(h)
	var f := h - float(i)
	var c: Vector3 = [Vector3(1, f, 0), Vector3(1 - f, 1, 0), Vector3(0, 1, f), Vector3(0, 1 - f, 1), Vector3(f, 0, 1),
		Vector3(1, 0, 1 - f)][clampi(i, 0, 5)]
	var sat := clampf(s, 0.0, 1.0)
	c = (c * sat + Vector3.ONE * (1.0 - sat)) * maxf(v, 0.0)
	return Color(maxf(c.x, 0.0), maxf(c.y, 0.0), maxf(c.z, 0.0), clampf(a, 0.0, 2.0))


## FUN_00216548: the four colours of `kind` with hue code `hue` (0xff: the fighter's hue `own`).
static func kind_colours(k: int, hue: int, own: float) -> Array:
	var h := own if hue == HUE_OWN else (hue * 0.03125 if hue < 0xc0 else -1.0)
	var out: Array = []
	for e in KIND_HSVA[k]:
		var s: float = 0.0 if hue == 0xc0 or hue == WHITE else e[1]
		out.append(hsv(e[0] if h < 0.0 else h, s, e[2], e[3]))
	return out


## FUN_002077f8: palette code 0x400 = the fighter's, above 0x16 = 0xd.
static func palette_of(code: int, fighter_id: int) -> int:
	if code == PALETTE_OWN:
		return PALETTES[fighter_id] if fighter_id >= 0 and fighter_id < PALETTES.size() else PALETTE_DEFAULT
	return PALETTE_DEFAULT if code > PALETTE_LAST else code


## The GS's blend (A - B) C + D of ALPHA register `reg` (A bits 0..1, B 2..3, C 4..5, D 6..7, FIX 32..39) as the factors of Cs
## and Cd, each x + y As: [src, dst] for SHADER, [] for C = Ad (the frame's alpha: entry 7, which no command reaches; not
## ported).  The reserved selector 3 of A / B / D acts as 0 (PCSX2's clamp to 2).
static func blend_of(reg: int) -> Array:
	var c := reg >> 4 & 3
	if c == GS_C_AD:
		return []
	var cf := Vector2(float(reg >> 32 & 0xff) / 128.0, 0.0) if c == GS_C_FIX else Vector2(0.0, 1.0)
	var f := [Vector2.ZERO, Vector2.ZERO]       # [Cs, Cd]
	var a := reg & 3
	var b := reg >> 2 & 3
	var d := reg >> 6 & 3
	if a <= GS_CD:
		f[a] += cf
	if b <= GS_CD:
		f[b] -= cf
	if d <= GS_CD:
		f[d] += Vector2(1.0, 0.0)
	return f


## FUN_00216b68 (+ FUN_00216768's first call): (re)start with the time code `t` read against the running channel's frame /
## length and the attack's end frame `times` = (frame, length, end or -1).
func start(scale_: float, t: int, points_: int, kind_: int, hue: int, flags_: int, fighter_id: int, times: Vector3) -> void:
	scale = scale_
	alpha = 1.0
	frame = 0
	var span: float
	if t & FROZEN_TIME == 0:
		span = times.y - times.x if t == TO_END else float(t)
		fade = FADE
	else:
		flags_ |= FROZEN
		if t & TO_END == TO_END:
			var end := times.z
			if end < 0.0:
				end = times.y
			else:
				end += 2.0 if slot in WIDE_SLOTS else 1.0
			span = end - times.x
		else:
			span = float(t & TO_END)
		fade = FADE_FROZEN
	time = span if span > 0.0 else 1.0
	points = POINTS if points_ < 0 else mini(points_, POINTS_MAX)
	flags = flags_
	kind = kind_
	var own: float = HUES[fighter_id] if fighter_id >= 0 and fighter_id < HUES.size() else 0.0
	colours = kind_colours(kind, hue, own)


## FUN_00216e58: one frame against the slot's sampler.  Returns false once the trail has ended.
func update(s: Sampler, tick: float) -> bool:
	var rebuild := true
	if flags & FROZEN == 0 or time > 0.0:
		head = s.head
		if time > 0.0:
			n += signi(points - n)
		elif n >= 1:
			n = maxi(n - 2, 0)
	else:
		rebuild = false
	shown_alpha = alpha
	shown_frame = frame
	if rebuild:
		if n < 3:
			rim.clear()
			centre.clear()
			arc.clear()
		else:
			build(s)
	if flags & HOLD == 0:
		time -= tick
	frame = (frame + 1) % int(KIND_SPRITE[kind][2])
	if time <= 0.0:
		if n < 1 or alpha + fade <= 0.0:
			done = true
			return false
		alpha += fade
	return true


## The ribbon's half width (FUN_002178f8) for `mode` 2 / 3 on trail slot `trail_slot`; `res23` resource 0x23's mode 2 from
## mode -1 / 0.
static func ribbon_width(mode: int, trail_slot: int, res23: bool) -> float:
	var w: Array = RIBBON_WIDTHS.get(mode, [0.0, 0.0])
	if trail_slot in EYE_SLOTS:
		return w[1]
	return RIBBON_WIDTH_RES23 if res23 and mode == 2 else w[0]


## FUN_00219020 / FUN_002190e0 + the splines: rim A, centre B and A's arc length (the ribbon: the tips' curve alone).
func build(s: Sampler) -> void:
	var tips := PackedVector3Array()
	var mids := PackedVector3Array()
	var natural := flags & NATURAL != 0
	var m := n if natural else n + 2
	var last := float(m - 1)
	for k in m:
		var i := k if natural else clampi(k - 1, 0, n - 1)
		var r := (head + i) & (RING - 1)
		var t := float(k) / last
		tips.append(s.tips[r])
		mids.append(s.tips[r].lerp(s.bases[r], 1.0 - t * t * t))
	rim = natural_spline(tips, NATURAL_STEPS) if natural else bspline(tips, n - 1, BSPLINE_STEPS)
	if ribbon:
		centre.clear()
	else:
		centre = natural_spline(mids, NATURAL_STEPS) if natural else bspline(mids, n - 1, BSPLINE_STEPS)
	arc = arc_length(rim)


## FUN_00215cc0 with the weights of FUN_00215c00: `segs` uniform cubic B-spline segments of `ctrl`, steps + 1 points each
## (one more on the last), then the control point after the last segment as is.
static func bspline(ctrl: PackedVector3Array, segs: int, steps: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	var per := steps + 1
	for j in segs:
		var cnt := per + 1 if j == segs - 1 else per
		for q in cnt:
			var t := float(q) / float(per)
			var t2 := t * t
			var t3 := t2 * t
			var w0 := (1.0 - t) * (1.0 - t) * (1.0 - t) / 6.0
			var w1 := t3 * 0.5 - t2 + 2.0 / 3.0
			var w2 := (t2 * 0.5 - t3 * 0.5) + t * 0.5 + 1.0 / 6.0
			var w3 := t3 / 6.0
			out.append(ctrl[j] * w0 + ctrl[j + 1] * w1 + ctrl[j + 2] * w2 + ctrl[j + 3] * w3)
	out.append(ctrl[segs + 2])
	return out


## FUN_00215e68 / FUN_002160f0: the natural cubic spline through `pts` (unit spacing, M = second derivative / 6), steps + 1
## points a segment, then the last point.
static func natural_spline(pts: PackedVector3Array, steps: int) -> PackedVector3Array:
	var c := pts.size()
	var d: Array = []
	var r: Array = []
	d.resize(c)
	r.resize(c)
	d.fill(0.0)
	r.fill(Vector3.ZERO)
	if c >= 3:
		d[1] = 4.0
		r[1] = (pts[2] - pts[1]) - (pts[1] - pts[0])
		for i in range(1, c - 2):
			r[i + 1] = ((pts[i + 2] - pts[i + 1]) - (pts[i + 1] - pts[i])) - (r[i] as Vector3) / float(d[i])
			d[i + 1] = 4.0 - 1.0 / float(d[i])
		for i in range(c - 2, 0, -1):
			r[i] = ((r[i] as Vector3) - (r[i + 1] as Vector3)) / float(d[i])
	var out := PackedVector3Array()
	var per := steps + 1
	for i in c - 1:
		var m0: Vector3 = r[i]
		var m1: Vector3 = r[i + 1]
		for q in per:
			var t := float(q) / float(per)
			out.append(pts[i] + ((pts[i + 1] - pts[i]) - (m0 * 2.0 + m1)) * t + m0 * (3.0 * t * t) + (m1 - m0) * (t * t * t))
	out.append(pts[c - 1])
	return out


## FUN_00216d70: cumulative length along `p`, 0 at the first point, 1 at the last.
static func arc_length(p: PackedVector3Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(p.size())
	var total := 0.0
	for i in range(1, p.size()):
		total += p[i].distance_to(p[i - 1])
		out[i] = total
	if total > 0.0:
		for i in range(1, p.size()):
			out[i] /= total
	return out


## FUN_00217548: the ribbon's two sides around the view-space curve `p` (arc lengths `s`, half width `w`): [A, B].
static func ribbon_sides(p: PackedVector3Array, s: PackedFloat32Array, w: float) -> Array:
	var c := p.size()
	var a := PackedVector3Array()
	var b := PackedVector3Array()
	a.resize(c)
	b.resize(c)
	var lead := 0
	while lead < c and s[lead] < RIBBON_LEAD:
		lead += 1
	var up := w / float(lead)
	var down := w / float(c - lead - 1)
	var cur := 0.0
	for i in c - 1:
		var d := FighterSprites.quarter(p[i + 1] - p[i], 1.0)   # FUN_001013e8(0.25) / FUN_00213d40, as the sprite ribbons
		var e := d * cur
		cur += up if i < lead else -down
		if i == 0:
			a[0] = p[0] - e
			b[0] = p[0] + e
		else:
			a[i] = (a[i] + (p[i] - e)) * 0.5
			b[i] = (b[i] + (p[i] + e)) * 0.5
		var e2 := d * cur
		a[i + 1] = p[i + 1] - e2
		b[i + 1] = p[i + 1] + e2
	return [a, b]


## FUN_00218558 / FUN_00218070: the triangle strip (B, A) per point: vertices, UVs and colours (only the alpha x scale x fade;
## at most 255 / 128, FUN_00113388) as the mesh stores them (GsDepth.stored); the ribbon's sides from the camera `cam`
## (its global transform).
func strip(cam := Transform3D.IDENTITY) -> Array:
	var c := rim.size()
	var sides: Array = []
	if ribbon:
		var view := cam.affine_inverse()
		var p := PackedVector3Array()
		for q in rim:
			p.append(view * q)
		sides = ribbon_sides(p, arc, width)
		for k in 2:
			var w := PackedVector3Array()
			for q in sides[k]:
				w.append(cam * q)
			sides[k] = w
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var col := PackedColorArray()
	var k := scale * shown_alpha
	var den := float(maxi(c - 1, 1))
	for i in c:
		var f := float(i) / den
		var cb: Color = (colours[1] as Color).lerp(colours[3], f)
		var ca: Color = (colours[0] as Color).lerp(colours[2], f)
		cb.a *= k
		ca.a *= k
		v.append(sides[1][i] if ribbon else centre[i])
		uv.append(Vector2(0.5, 0.5))
		col.append(GsDepth.stored(cb))
		v.append(sides[0][i] if ribbon else rim[i])
		var a := float(arc[i]) * TAU
		uv.append(Vector2((sin(a) + 1.0) * 0.5, (1.0 - cos(a)) * 0.5))
		col.append(GsDepth.stored(ca))
	return [v, uv, col]


## The sprite this frame: palette variant `palette` of the kind's sprite, or its flip-book frame.
func texture(sprites: Dictionary, palettes: Dictionary) -> Texture2D:
	var ks: Array = KIND_SPRITE[kind]
	if ks[1] and palettes.has(int(ks[0])):
		var pv: Array = palettes[int(ks[0])]
		return pv[palette] if palette < pv.size() else null
	return sprites.get(int(ks[0]) + shown_frame)


## The strip under `parent` (null: no drawing), blended by `alpha_reg` (none for an ALPHA blend_of does not port).
func draw(parent: Node, sprites: Dictionary, palettes: Dictionary) -> void:
	var blend := blend_of(alpha_reg)
	if parent == null or blend.is_empty():
		return
	if mesh == null:
		var mat := ShaderMaterial.new()
		var sh := Shader.new()
		sh.code = GsDepth.with_funcs(SHADER)
		mat.shader = sh
		mat.render_priority = StageFx.EFFECT_PRIORITY            # after the stage's blended layers
		mesh = MeshInstance3D.new()
		mesh.mesh = ArrayMesh.new()
		mesh.material_override = mat
		mesh.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
		parent.add_child(mesh)
	var sm := mesh.material_override as ShaderMaterial
	sm.set_shader_parameter("tex", texture(sprites, palettes))
	sm.set_shader_parameter("src", blend[0])                      # a restart rewrites the header's ALPHA (FUN_00218100)
	sm.set_shader_parameter("dst", blend[1])
	var am := mesh.mesh as ArrayMesh
	am.clear_surfaces()
	if rim.size() < 2:
		return
	var cam := parent.get_viewport().get_camera_3d() if ribbon else null
	if ribbon and cam == null:
		return
	var s := strip(cam.global_transform if cam else Transform3D.IDENTITY)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = s[0]
	arrays[Mesh.ARRAY_TEX_UV] = s[1]
	arrays[Mesh.ARRAY_COLOR] = s[2]
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLE_STRIP, arrays)


func free_mesh() -> void:
	if mesh:
		mesh.queue_free()
		mesh = null
