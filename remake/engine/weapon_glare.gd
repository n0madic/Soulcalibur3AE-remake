class_name WeaponGlare
extends RefCounted
## The weapon's glare (GlareMan, vtable 0x4b5078; docs/formats/model.md 5.10): strips of light that slide along the blade as the
## view and the light turn, trailing four fading copies, and a star flash when the blade faces the light, from `extras.sc3_glare`
## (WEAP chunk 2, `a5_parse.glare`, put on the fighter by WeaponAttach.merged_extras).
##
## Parts in the game's creation order (their task index +0x33 staggers the 6-frame recompute): a type-0 record one STRIP (vtable
## 0x4b5190), a type-1 record a STRIP and FOLLOW parts (0x4b51e0) on its bone, a type-3 record a SET (0x4b5280: one glint over a
## chain of SET_PART strips, 0x4b5230).  Each frame (`step`): the flashes age (FUN_00298a80), every part starts once (vtable +0xc,
## FUN_00295970) or updates (+0x14: FUN_00297ea0 / FUN_00297ee8 / FUN_00298550 / FUN_002987a8) and, before the next part, a strip
## prepares its vertices (+0x24, FUN_00297b50: the full build FUN_00297340 every 6th frame, else FUN_00297690 carries the last
## block along): a FOLLOW part copies its first part's length factor after that part's preparation [C capture, glare_select1:
## 128 frames, earlier the port prepared every part after all updates and its FOLLOW parts lagged one rate behind].
## `draw` turns the five vertex blocks into additive triangles (ALPHA 0x48, a2/0006 descriptor 1) and the flashes into star
## billboards (descriptor 0).
## The glare runs wherever the fighter's weapon is drawn: the character select's previews and the bouts (`switch_on`: WPNMDL's
## per-frame switch) [C code + PCSX2x6 probe, 2026-11-27: an attract bout's parts read +0x8c = 1 through the phases 1 and 2,
## flashes included].  GlareMan's fade-out while DAT_00398f69 and DAT_00419728 = 2 (the fight phase) and its fade-in 120 frames
## later are dead in B03: the only stores to DAT_00398f69 are sc3_frame's zeroes (B03 0x12e64c / 0x12e820) and the image holds 0.
## Left out as dead in the arcade: the switch on WPNMDL +0x69 (FUN_00295748's state +0xa4: its only store of 0, B03 0x1e0228,
## comes with the GlareMan's kill) and the pause test FUN_001997d0(0x419754) (the pause controller's +0x20: its states 1 / 3 /
## 2 / 7 / 9 never run in the arcade, docs/05 4.6) [C code + PCSX2x6 probes, 2026-11-27].  A part whose bone code names no
## bone (the game reads slot -1's matrix; weapon 498's code 1 only) is left out: weapon 498 is Inferno's w = 2, which no arcade
## path selects (docs/04 2.2.1), only the remake's added weapon step.
## The flash's draw type 5 (FUN_00110d30) offsets the corners around the projected centre by the half sizes +0x30 / +0x34 turned
## by the angle +0x3c (FUN_00100ae0: its sine and cosine in turns) and divided by w, its +0x1f set, so without the context's
## aspect factors (GsDepth.CONTEXT_ASPECT: the world quad's x / y halves over them, state 476's flash packet [C]): a
## camera-facing quad whose vertices 0 .. 3 are
## the top left, top right, bottom left and bottom right corners at the angle 0 with the frame's UV records 0 .. 3 ((0, 0), (1, 0),
## (0, 1), (1, 1): the default table B03 0x391ec0), a positive angle turning it counter-clockwise on the screen [C disassembly,
## B03 0x1110b0 .. 0x111158, 2026-11-27; earlier L].
## Checked against the game: `tests/test_weapon_glare.gd` with SC3_GLARE_CAPTURE (tools/glare_capture.py on the character select:
## types 0, 1 and 3, every word, tip, vertex, alpha and flash of glare_select3's 6472 frame pairs equal, model.md 5.10).

const PACK := "res://assets/fx_0006.glb"   # a2/0006: the texture set 0x42ef80 (FUN_001fd730)
const SPRITE_STAR := 1                     # descriptor 0 (sprite ids are descriptor + 1)
const SPRITE_STRIP := 2                    # descriptor 1
const FPS := 60.0                          # DAT_00398f5f
const F_WEAPON_SHOWN := 0x2338             # the fighter's weapon drawn (FUN_001e1c20's third word)
const HIDE_RULES := [0x1a, 0xc]            # the battle rules that hide the weapon while the bout runs (WPNMDL, profile 1)
const IMMEDIATE_OFF_PROFILES := Vector2i(2, 3)  # FUN_001e1c20: the profiles (battle loads, modes 0x12 / 0x13's) that switch it off
const RINGS := 5                           # the vertex blocks (+0x8f)
const RECOMPUTE := 6
const EASE := 0.25                         # FUN_00296298 / FUN_002983c8
const FADE_RATE := 2.6999998 / FPS         # FUN_002968b0
const STEP := 2.6666665 / FPS              # FUN_00297ca0: the target's step limit a frame
const SLOW := 1.3                          # FUN_00297c48
const RATE_LIMIT := (2.9999998 / FPS) / 6.0   # FUN_00297980
const RATE_FROM := 0.34999996
const RATE_SPAN := 0.65000004
const MIRROR := 0.39999998                 # FUN_00297dd8: the target runs over length + 0.4, mirrored, from -0.2
const MIRROR_SHIFT := 0.19999999
const MIDDLE := 0.19999999                 # FUN_00297ca0: the slowing starts 0.2 length from the middle's edge
const ENDS := 0.049999997                  # the target stays 5 % off either end
const SET_MIDDLE := 0.39999998             # FUN_00298738
const SET_FULL := 0.7                      # FUN_00298660
const SET_FALL := 0.3                      # 0x3e99999a: 1 - 0.7 as the compiler folded it
const SET_EDGE := 0.0001                   # FUN_00298260
const BRIGHT_BASE := 0.59999996            # FUN_002962c0: +0xf4 = 0.6 + 0.4 f
const BRIGHT_SPAN := 0.40000004
const FLASH_AT := 0.99499995               # FUN_00296068
const FLASH_COOLDOWN := 300                # DAT_00398f5f x 5 calls
const FLASH_LIFE := 60                     # FUN_00298820: +0x26 = DAT_00398f5f
const FLASH_SIZE := 0.199999988           # FUN_002988a0: +0x30 / +0x34 (0x3e4ccccc)
const FLASH_SHRINK := 0.19999999 / FPS     # FUN_00298a80
const FLASH_ALPHA := 0.29999998 / FPS      # FUN_00298a38: alpha = life x 0.3 / fps
const STRIP_ALPHA := 0.54999995            # FUN_00296738
const TRAIL_FADE := 0.65
const SHORT := 0.29999998                  # FUN_00296738: the alpha falls below +0xfc 0.3
const CAP_AT := 0.79999995                 # FUN_00296220
const CAP_MIN := 0.015
const SEE_MIN := 0.04                      # FUN_00296688
const SEE_FULL := 0.29999998
const SEE_SPAN := 0.25999996
const SEE_GAIN := 0.98999995
const SEE_FLOOR := 0.01
const FC_MIN := 0.0009999999               # FUN_00297b50
const TANGENT_OK := [0.9999, 1.0000999]    # FUN_00297340
const AXIS := Vector3(0, 1, 0)             # +0x130 (FUN_00295888 / FUN_00295970)
const AXIS_Z := Vector3(0, 0, 1)           # resource id RES_Z_AXIS
const RES_Z_AXIS := 0x54
const LENGTH_STEPS := 16                   # FUN_00295d28: FUN_002940a8(spline, 16, 1), trapezoids
const STRIP_BIAS := 0.049999997            # FUN_00295a10: the strips' draw record +0x28 (task +0x78)
const FLASH_BIAS := 0.14999999             # FUN_002988a0: the flash's sprite element +0x38
const DEPTH_FLOOR := 0.08                  # B03 0x4bcd30 / 0x4bcd60 (0, 0, 0.08, 10000): the flash's shifted depth's floor and ceiling
const DEPTH_CEILING := 10000.0
const W_REJECT := 0.08                     # FUN_00113388: a strip vertex with w below it drops its triangles (f18)
## Additive (ALPHA 0x48: Cs As + Cd, the GS's modulate of texel and vertex colour, 1.0 = 0x80).  A draw record with +0x1f set (the
## parts' and the flash's +0x6f = 8) takes its depth from w less its bias (the strips' STRIP_BIAS, FUN_00113388; the flash's
## FLASH_BIAS, FUN_00110d30), toward the eye, the flash's held in DEPTH_FLOOR .. DEPTH_CEILING (its vmax / vmini), the strips'
## not: FUN_00113388 loads the same block (0, 0, 0.08, 10000) but its `vmax.z vf19, vf19, vf18` (0x11383c) clamps the last
## vertex's depth after its store and vf19.z is rewritten before the next read, and 10000 goes to f19, which nothing reads; its
## 0.08 (f18) rejects a vertex with w below it: the loop sets the ADC bit on it and on the next two (s3 = 2, counted down at
## 0x1138bc), so no strip triangle that holds it is drawn (`strips`, W_REJECT) [C disassembly B03 0x113844 .. 0x1138e8,
## 2026-11-27; earlier L].  The same path rejects a vertex off the GS's coordinates (0x1138a4), as every draw's (GsDepth.SPAN).  x / y from the plain projection: the strips on the blade's centre line show over it [C code].  The
## strips' Z is the GS's field of A + B / (w - bias) (GsDepth.biased_w): a strip vertex at w below about 0.13 m wraps past 2^24
## and falls behind (stage-geometry.md 3.3 "The effects' depth").
const SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
uniform sampler2D tex : filter_linear;
uniform float bias = 0.05;
uniform bool held = true;                  // the flash's w - bias held in depth_floor .. depth_ceiling (FUN_00110d30)
uniform float depth_floor = 0.08;
uniform float depth_ceiling = 10000.0;
varying float lost;
varying vec4 tint_w;                      // the vertex colour x its w, and that w (GsDepth.funcs)
varying float over_w;
GS_DEPTH_FUNCS
void vertex() {
	vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	over_w = gs_clip_w(PROJECTION_MATRIX, view);
	tint_w = gs_colour(COLOR) * over_w;
	// w less the bias: the flash's held (its Z within 24 bits), the strips' unclamped through the GS's Z (GsDepth)
	float d = held ? clamp(-view.z - bias, depth_floor, depth_ceiling) : gs_biased_w(-view.z, bias);
	POSITION = gs_at_depth(PROJECTION_MATRIX, view, d);
	lost = gs_lost(PROJECTION_MATRIX, view.xyz, vec2(0.0)) ? 1.0 : 0.0;
}
void fragment() {
	if (lost > 0.0) {
		discard;                                  // a triangle with a vertex off the GS's coordinates
	}
	vec4 t = texture(tex, UV);
	ALBEDO = gs_added(t, tint_w / over_w).rgb;
}
"""

enum {STRIP, FOLLOW, SET, SET_PART}

static var _sprites: Dictionary = {}


## The spline object (+0x98, FUN_00294180 / FUN_00294268 / FUN_001033d8 / FUN_002940a8 / FUN_002942d8): knots P with uniform
## parameters, the natural cubic's A / B, the half widths, the segment lengths.
class Spline:
	var p := PackedVector3Array()
	var a := PackedVector3Array()          # a[i + 1] = p[i + 1] - p[i]
	var b := PackedVector3Array()
	var widths := PackedFloat32Array()     # +0xc8
	var max_width := 0.0                   # +0xcc
	var lengths := PackedFloat32Array()    # +0xb4
	var total := 0.0                       # +0xbc
	var mode := 1                          # +0xc4: 1 linear, 0 cubic

	func _init(points: PackedVector3Array, w: PackedFloat32Array, m: int) -> void:
		p = points
		widths = w
		mode = m
		for x in w:
			max_width = maxf(max_width, x)
		_solve()
		_measure()

	## FUN_001033d8: B[i-1] + 4 B[i] + B[i+1] = A[i+1] - A[i], B at both ends 0.  With two knots the game reads A[2] past the
	## array; here B stays 0 [L].
	func _solve() -> void:
		var n := p.size()
		a.resize(n)
		b.resize(n)
		for i in n - 1:
			a[i + 1] = p[i + 1] - p[i]
		if n < 3:
			return
		var diag := PackedFloat32Array()
		diag.resize(n)
		diag[1] = 4.0
		b[1] = a[2] - a[1]
		for i in range(1, n - 2):
			var r := -1.0 / diag[i]
			b[i + 1] = (a[i + 2] - a[i + 1]) + b[i] * r
			diag[i + 1] = 4.0 + r
		b[n - 2] -= b[n - 1]
		for i in range(n - 2, 0, -1):
			b[i] = (b[i] - b[i + 1]) / diag[i]

	## FUN_00103970 mode 1 over 16 steps: the cubic tangent's length by trapezoids, whatever the mode.
	func _measure() -> void:
		lengths.resize(maxi(p.size() - 1, 0))
		total = 0.0
		var h := 1.0 / LENGTH_STEPS
		for s in lengths.size():
			var l := 0.0
			for k in LENGTH_STEPS:
				l += h * (cubic_tangent(s, k * h).length() + cubic_tangent(s, (k + 1) * h).length()) * 0.5
			lengths[s] = l
			total += l

	## FUN_002942d8: the arc s -> [segment, t]; past the end [n - 2, 1].
	func locate(s: float) -> Array:
		for i in lengths.size():
			if s <= lengths[i]:
				return [i, s / lengths[i] if lengths[i] != 0.0 else 0.0]
			s -= lengths[i]
		return [maxi(p.size() - 2, 0), 1.0]

	func width(seg: int, t: float) -> float:
		return widths[seg] * (1.0 - t) + widths[seg + 1] * t

	## FUN_00294180: mode 1 the linear blend, mode 0 the cubic (FUN_001036a8).
	func point(seg: int, t: float) -> Vector3:
		if mode != 0:
			return p[seg] * (1.0 - t) + p[seg + 1] * t
		return ((((b[seg + 1] - b[seg]) * t + b[seg] * 3.0) * t + a[seg + 1] - b[seg] * 2.0 - b[seg + 1]) * t) + p[seg]

	## FUN_00294268: mode 1 P[s+1] - P[s], mode 0 the cubic's derivative.
	func tangent(seg: int, t: float) -> Vector3:
		return p[seg + 1] - p[seg] if mode != 0 else cubic_tangent(seg, t)

	## FUN_001037d8.
	func cubic_tangent(seg: int, t: float) -> Vector3:
		return ((b[seg + 1] - b[seg]) * (t * 3.0) + b[seg] * 6.0) * t + a[seg + 1] - b[seg] * 2.0 - b[seg + 1]


## A glare part (the task FUN_00295888 initialises).
class Part:
	var kind := STRIP
	var bone := -1                         # +0x84 (a Skeleton3D bone here)
	var spline: Spline
	var segs := 0                          # +0x8e
	var rate := 0.0                        # +0xd0
	var speed := 0.0                       # +0xd4
	var alpha := 1.0                       # +0xd8
	var colour := Color.WHITE              # the vertices' +0x20
	var loop := false                      # +0xe6
	var index := 0                         # +0x33: the task's place among GlareMan's children
	var counter := 0                       # +0x28
	var recompute := false                 # +0xe7
	var ring := 0                          # +0x8f
	var last_ring := 0                     # +0x90
	var pos := PackedVector3Array()        # +0x94: RINGS blocks of 2 x segs vertices
	var alphas := PackedFloat32Array()
	var strip_on := true                   # +0x8c (and the ADC bits): FUN_00295db8 on, FUN_00295e38 off; part of the view test
	var started := false
	var shown := false                     # +0x6e
	var view := false                      # +0x23 and the fighter's +0x2338 (FUN_00295f20 with +0x8c: `_viewed`)
	var ec := 0.0                          # the glint's arc
	var f0 := 0.0                          # its target
	var f4 := 0.0                          # brightness 0.6 .. 1
	var f8 := 0.0                          # alpha by facing
	var fc := 1.0                          # length factor
	var fade := 1.0                        # +0x100
	var fade_mode := 0                     # +0x88
	var rate_len := 0.0                    # +0x140
	var prev := 0.0                        # +0x150 of a STRIP: the last unclamped target
	var flip := false                      # +0xe8
	var cooldown := 0                      # +0xe4
	var axis := AXIS                       # +0x130
	var m := Transform3D()                 # +0x104: the bone's world matrix
	var eye := Vector3.ZERO                # +0x120
	var tip := Vector3.ZERO                # +0x110
	var up := -1                           # +0x150 of a FOLLOW / SET_PART part: its first part / set (an index of `parts`)
	var parts: Array = []                  # a SET's (+0x140)
	var active := 0                        # +0x151
	var local := 0.0                       # +0x158
	var running := false                   # a SET's +0x154
	var flash: Flash = null                # +0xdc / +0xe0

	func block(r: int) -> int:
		return r * 2 * segs


## The flash task (0x4b52d0: FUN_00298820 / FUN_002988a0, update FUN_00298a80): one sprite.
class Flash:
	var pos := Vector3.ZERO                # +0x00, set by the part's build (FUN_002960d0)
	var half := FLASH_SIZE                 # +0x30 / +0x34
	var turn := 0.0                        # +0x3c = the part's +0xec
	var alpha := 1.0                       # +0x2c
	var life := FLASH_LIFE                 # +0x26
	var owner := -1                        # the part (an index of `parts`)


var parts: Array = []
var flashes: Array = []
var shadow := Vector3(0, 1, 0)             # the shadow direction of light channel 0 (FUN_001444f8(0x80000001), +0x710)
var _bone_world: Callable
var _strip_mesh: MeshInstance3D
var _flash_mesh: MeshInstance3D


## The glare of a fighter's weapon: `extras.sc3_glare`, the skeleton's bones by name, its resource id (+0x2322).  Null without
## glare records.
static func of_rig(rig: FighterRig) -> WeaponGlare:
	return of_skeleton(rig.extras, rig.skeleton, rig.fm.m.s16(rig.fm.f + MotionVM.F_RES_ID) if rig.fm else 0)


## The same from a fighter root's extras, its skeleton and its resource id.
static func of_skeleton(extras: Dictionary, sk: Skeleton3D, res: int) -> WeaponGlare:
	var recs: Array = extras.get("sc3_glare", [])
	if recs.is_empty() or sk == null:
		return null
	var bones := {}
	for i in sk.get_bone_count():
		bones[sk.get_bone_name(i)] = i
	var g := WeaponGlare.new(recs, bones, res)
	return g if not g.parts.is_empty() else null


## FUN_001e1c20's own switch (B03 0x1e1c88 .. 0x1e1cc0): with the draw flags it turns every part on (FUN_002954c0) when the
## fighter's +0x2338 is set and the memory profile is not 2 / 3, else off (FUN_00295528), at once.  Its callers (the battle's
## phases in the battle task, priority 10; the fighters' tasks, 100 / 200; the K.O. replay; the select's previews, inside the
## select task) all run before GlareMan (priority 500, a sibling under the scene's task) in the task list, so that frame's step
## sees it, and WPNMDL (550 / 551) decides again after the step.  [C disassembly + PCSX2x6 task list, 2026-11-27]
static func immediate_on(vm: MotionVM, f: int) -> bool:
	var profile := vm.gs16(BattleLoad.G_PROFILE)
	return vm.m.s32(f + F_WEAPON_SHOWN) != 0 and (profile < IMMEDIATE_OFF_PROFILES.x or profile > IMMEDIATE_OFF_PROFILES.y)


## Turns every part on or off (FUN_002954c0 / FUN_00295528), as FUN_001e1c20 does before the glare's tasks run.
func immediate(on: bool) -> void:
	for p: Part in parts:
		p.strip_on = on


## WPNMDL's switch of the bout fighter `f` on `side` (FUN_001e1878 [B03] 0x1e1960 .. 0x1e1a4c, the weapon model's task; the
## select's previews take `on` from SelectPreview's words): on while its weapon is drawn (+0x2338), but off for Olcadan (the id
## 0x25) while the battle loads (the memory profile 2) and, while the bout runs (profile 1), when battle rule 0x1a or 0xc is on
## for its side (console-only rules, `BattleRules`).  The task's weapon test +0x5354 = 5 holds wherever a WeaponGlare exists: the
## weapon loader FUN_001dffb0 [A10] creates GlareMan (for a WEAP package with a chunk 2) and sets +0x5354 = 5 in the same call
## (B03 0x1e011c / 0x1e01e8), but for the ids of FUN_001e7320 (Olcadan's), which have no weapon file here; the port builds the
## glare from the loaded weapon's extras.  The switch runs only while sc3_fighter_ready(f, 1) (B03 0x1e18d0), which the port's
## loaded fighters are.  [C disassembly, 2026-11-27]
static func switch_on(vm: MotionVM, f: int, side: int) -> bool:
	if vm.m.s32(f + F_WEAPON_SHOWN) == 0:
		return false
	var profile := vm.gs16(BattleLoad.G_PROFILE)
	if profile == BattleLoad.PROFILE_LOAD and vm.m.s16(f + MotionVM.F_ID) == Roster.RANDOM_ID:
		return false
	if profile == BattleLoad.PROFILE_RUN:
		for id in HIDE_RULES:
			if BattleRules.on(vm, side, id):
				return false
	return true


## `recs`: the glare records; `bones`: bone name -> the index `step`'s bone_world takes; `res`: the fighter's resource id.
func _init(recs: Array, bones: Dictionary, res := 0) -> void:
	var axis := AXIS_Z if res == RES_Z_AXIS else AXIS
	for r in recs:
		match int(r.get("type", -1)):
			0:
				_add_strip(r.part, STRIP, bones, axis)
			1:
				var first: Part = null
				for q in r.parts:                  # FUN_00294e28: the others on the first part's bone and spline mode
					if first == null:
						first = _add_strip(q, STRIP, bones, axis)
						if first == null:
							break
					else:
						var f := _add_strip(q, FOLLOW, bones, axis, first)
						if f:
							f.up = parts.find(first)
			3:
				_add_set(r, bones, axis)


func _bone(bones: Dictionary, name) -> int:
	return int(bones.get(String(name), -1)) if name != null else -1


## A strip part from a part record (FUN_00294a70 / FUN_00294678 / FUN_00295a10); `like`: the bone and mode of type 1's first part.
func _add_strip(q: Dictionary, kind: int, bones: Dictionary, axis: Vector3, like: Part = null) -> Part:
	var bone := like.bone if like else _bone(bones, q.get("bone"))
	var mode := like.spline.mode if like else int(q.get("flag", 1))
	var pts := PackedVector3Array()
	var w := PackedFloat32Array()
	for v in q.get("points", []):
		pts.append(Vector3(v[0], v[1], v[2]))
		w.append(float(v[3]))
	if bone < 0 or pts.size() < 2 or int(q.get("segments", 0)) < 2:
		return null
	var p := Part.new()
	p.kind = kind
	p.bone = bone
	p.spline = Spline.new(pts, w, mode)
	p.segs = int(q.segments)
	p.rate = float(q.get("rate", 0.0))
	if kind == STRIP:                          # FUN_00294e28 / FUN_00295018 give type 1's others and a set's parts no speed (+0xd4
		p.speed = float(q.get("speed", 0.0)) * 60.0 / FPS      # stays 0: they never aim) [C code + capture, glare_select1 / 2]
	p.alpha = float(q.get("alpha", 1.0))
	var c: Array = q.get("colour", [1.0, 1.0, 1.0])
	p.colour = Color(c[0], c[1], c[2], 1.0)
	p.loop = int(q.get("loop", 0)) > 0
	p.axis = axis
	p.pos.resize(RINGS * 2 * p.segs)
	p.alphas.resize(RINGS * 2 * p.segs)
	p.index = parts.size() & 0xff
	parts.append(p)
	return p


## A type-3 set (FUN_00295018): the set, then its parts each on its own bone; the set's spline runs through the parts' cumulative
## lengths along x (FUN_00297f68), linear.
func _add_set(r: Dictionary, bones: Dictionary, axis: Vector3) -> void:
	var bone := _bone(bones, r.get("bone"))
	if bone < 0:
		return
	var s := Part.new()
	s.kind = SET
	s.bone = bone
	s.speed = float(r.get("speed", 0.0)) * 60.0 / FPS
	s.axis = axis
	s.index = parts.size() & 0xff
	parts.append(s)
	var knots := PackedVector3Array([Vector3.ZERO])
	var w := PackedFloat32Array([0.0])
	var sum := 0.0
	for q in r.get("parts", []):
		var c := _add_strip(q, SET_PART, bones, axis)
		if c == null:                              # the game drops the whole set (+0x8d) when a part fails
			for x in [s] + s.parts:
				parts.erase(x)
			return
		c.up = parts.find(s)
		s.parts.append(c)
		sum += c.spline.total
		knots.append(Vector3(sum, 0, 0))
		w.append(0.0)
	if s.parts.is_empty():
		parts.erase(s)
		return
	s.spline = Spline.new(knots, w, 1)


## One frame: `on` the fighter's weapon drawn (+0x2338 with the WPNMDL's view byte), `eye` the camera, `shadow_dir` light channel
## 0's shadow direction, `bone_world(bone) -> Transform3D` this frame's world matrix of a bone.
## The weapon model's task WPNMDL (FUN_001e1878) runs after the glare's tasks and switches every part (+0x8c) on while the weapon
## is drawn (FUN_002954c0 on the fighter's GlareMan +0x3d68) or off (FUN_00295528); a set's update turns its inactive parts off
## again on the next frame before they run, so they stand still with +0x8c = 1 between frames [C disassembly B03 0x1e1a18 ..
## 0x1e1a4c + capture glare_select2: the inactive parts' +0x8c read 1 on every poll, their counters frozen; its test of the
## weapon file, +0x5354 = 5, holds wherever the glare exists: `switch_on`].
func step(on: bool, eye: Vector3, shadow_dir: Vector3, bone_world: Callable) -> void:
	shadow = shadow_dir
	_bone_world = bone_world
	for p: Part in parts:
		p.view = on
		p.eye = eye
	for p: Part in parts:
		if not p.started and p.kind != SET:
			p.started = true
			_start(p)
		else:
			match p.kind:
				STRIP:
					if _frame(p) and _viewed(p):
						_strip_update(p)
				FOLLOW:
					_follow_update(p)
				SET:
					_set_update(p)
				SET_PART:
					_set_part_update(p)
		if p.kind != SET:
			_prep(p)
	for f in flashes.duplicate():                  # their tasks come after the parts': a new one runs in its own frame already
		_flash_step(f)
	for p: Part in parts:                          # FUN_001e1878: the weapon model's task, after the glare's, every frame
		p.strip_on = on                            # FUN_002954c0 (all on) / FUN_00295528 (all off)


## FUN_00295f20: the part is drawn and runs: its +0x8c (a set's inactive parts are off, FUN_00295e38, and stand still: no
## counter, ring, matrix or vertices until the glint comes back to them [C code + capture, glare_select2]), the WPNMDL's +0x23
## and the fighter's +0x2338.
func _viewed(p: Part) -> bool:
	return p.view and p.strip_on


## A FOLLOW part's first part, a SET_PART's set.
func _up(p: Part) -> Part:
	return parts[p.up]


## FUN_00295970 (vtable +0xc): the axis, the glint and its target at the middle, one frame step.
func _start(p: Part) -> void:
	p.ec = p.spline.total * 0.5
	p.f0 = p.ec
	_frame(p)


## FUN_00296be8: drawn while on; the eye, the bone matrix, the tip (the last knot), the counter, the 6-frame flag, the ring.
func _frame(p: Part) -> bool:
	p.shown = _viewed(p)
	if not p.shown:
		return false
	p.m = _bone_world.call(p.bone)
	p.tip = p.m * p.spline.p[p.spline.p.size() - 1]
	p.counter += 1
	p.recompute = (p.counter + p.index) % RECOMPUTE == 0
	p.ring = (p.ring + 1) % RINGS
	return true


## FUN_00296d98: while visible, the aim every 6th frame and the ease; the fade.
func _strip_update(p: Part) -> void:
	if p.fade > 0.0:
		if p.recompute:
			_aim(p)
		p.ec += (p.f0 - p.ec) * EASE
	_fade(p)


## FUN_002962c0: d to the eye, c to the light, h halfway; n the bone's axis (flipped toward the eye: +0xe8); the target from
## |h . n|, the brightness from c . n, the flash.
func _aim(p: Part) -> void:
	var d := (p.eye - p.tip).normalized()
	var c := -shadow
	var h := (c + d).normalized()
	var n := (p.m.basis * p.axis).normalized()
	var nf := n
	p.flip = n.dot(d) < 0.0
	if p.flip:
		nf = -n
	p.f0 = _target(p, minf(absf(h.dot(n)), 1.0) * p.speed)
	var f := (clampf(c.dot(nf), 0.0, 1.0) + 1.0) / 2.0
	p.f4 = f * BRIGHT_SPAN + BRIGHT_BASE
	if p.cooldown == 0:                        # FUN_00296068
		if f > FLASH_AT:
			_new_flash(p)
			p.cooldown = FLASH_COOLDOWN
	else:
		p.cooldown -= 1


## vtable +0x44: a STRIP's FUN_00297dd8, a SET's FUN_002980a0.
func _target(p: Part, x: float) -> float:
	var total := p.spline.total
	if p.kind == SET:
		return fmod(x, total)
	var l := total + MIRROR
	var f := fmod(x, l + l)
	if f > l:
		f = l + l - f
	var v := _slow(p, f - MIRROR_SHIFT)
	p.prev = v
	var lo := total * ENDS
	return minf(maxf(v, lo), total - lo)


## FUN_00297ca0: near the middle the target is pushed on (up to 1.3 x the step) and every move is limited to STEP a frame; the
## length rate follows (FUN_00297980).
func _slow(p: Part, x: float) -> float:
	var half := p.spline.total * 0.5
	var q := p.spline.total * MIDDLE
	var e := half - q
	var dist := absf(p.prev - half)
	var r := minf((dist - e) / q, 1.0)
	_length_rate(p, r)
	var v := x
	if dist > e and (x - p.prev) * (x - half) > 0.0:
		var s := STEP * SLOW * r
		v = x + (-s if half < p.prev else s)
	return minf(maxf(v, p.prev - STEP), p.prev + STEP)


## FUN_00297980: the length factor's rate toward 1 - (r - 0.35) / 0.65 (r in 0.35 .. 1), else toward 1.
func _length_rate(p: Part, r: float) -> void:
	if r >= RATE_FROM and r <= 1.0:
		p.rate_len = clampf(((1.0 - (r - RATE_FROM) / RATE_SPAN) - p.fc) / 6.0, -RATE_LIMIT, RATE_LIMIT)
	else:
		p.rate_len = minf((1.0 - p.fc) / 6.0, RATE_LIMIT)


## FUN_002968b0.
func _fade(p: Part) -> void:
	if p.fade_mode == 1:
		p.fade += FADE_RATE
		if p.fade >= 1.0:
			p.fade = 1.0
			p.fade_mode = 0
	elif p.fade_mode == 2:
		p.fade -= FADE_RATE
		if p.fade <= 0.0:
			p.fade = 0.0
			p.fade_mode = 0


## FUN_00297ee8: type 1's other parts at the first part's fraction of its length, its brightness, length factor and fade.
func _follow_update(p: Part) -> void:
	if _frame(p) and _viewed(p):
		var q := _up(p)
		p.ec = minf(q.ec / q.spline.total * p.spline.total, p.spline.total)
		p.f4 = q.f4
		p.fc = q.fc
		p.fade = q.fade


## FUN_00298550: once every part has a length the set starts (FUN_00295970); the aim with the loop's ease, the fade, the active
## part and the flash.  The set draws nothing.
func _set_update(s: Part) -> void:
	for c: Part in s.parts:
		if c.spline.total <= 0.0:
			return
	if not s.running:
		_start(s)
		s.running = true
	if _frame(s) and _viewed(s):
		if s.fade > 0.0:                       # FUN_00298460
			if s.recompute:
				_aim(s)
			_loop_ease(s)
		_fade(s)
		if s.fade > 0.0:
			_pick(s)
			if s.flash:                        # FUN_002984b8: at the active part (its matrix and glint of the last frame)
				var c: Part = s.parts[s.active]
				if _viewed(c):
					s.flash.pos = c.m * _point_at(c, c.ec)
					s.flash.turn = s.ec
		s.shown = false


## FUN_002983c8: the ease the short way round the loop, wrapped into 0 .. length.
func _loop_ease(s: Part) -> void:
	var total := s.spline.total
	var d := s.f0 - s.ec
	if absf(d) > total * 0.5:
		d = ((-total if s.ec <= total * 0.5 else total) - s.ec) + s.f0
	var v := s.ec + d * EASE
	if v < 0.0:
		v += total
	elif v > total:
		v -= total
	s.ec = minf(v, total)


## FUN_00298260: the part under the glint (the set's segment lengths) goes on with the local arc +0x158; the others off, their
## alpha 0 (FUN_00296968 / FUN_00295e38).
func _pick(s: Part) -> void:
	s.local = s.ec
	var found := false
	for i in s.parts.size():
		var c: Part = s.parts[i]
		if not found and s.spline.lengths[i] > s.local:
			s.active = i
			c.strip_on = true
			s.local = minf(maxf(s.local, SET_EDGE), c.spline.total - SET_EDGE)
			found = true
			continue
		if not found:
			s.local -= s.spline.lengths[i]
		if _viewed(c):
			c.alphas.fill(0.0)
			c.strip_on = false


## FUN_002987a8: a set's part takes the set's local arc and brightness; its length rate and fade from its distance to the middle.
func _set_part_update(p: Part) -> void:
	var s := _up(p)
	if not (_frame(p) and s.running and _viewed(p)):
		return
	var total := p.spline.total
	p.ec = minf(s.local, total)
	p.f4 = s.f4
	var half := total * 0.5
	var q := total * SET_MIDDLE
	_length_rate(p, minf((absf(p.ec - half) - (half - q)) / q, 1.0))      # FUN_00298738
	if p.fade_mode == 1 or p.fade_mode == 2:                               # FUN_002986e8
		p.fade = s.fade
	else:
		var d := absf(p.ec - half) / half                                  # FUN_00298660
		p.fade = 1.0 if d <= SET_FULL else pow(1.0 - (d - SET_FULL) / SET_FALL, 2)


## FUN_00297b50 (vtable +0x24): the length factor, then the full build every 6th frame or the carried block.
func _prep(p: Part) -> void:
	if p.fade == 0.0:
		p.shown = false
		return
	if not _viewed(p):
		return
	p.fc = minf(maxf(_shorten(p, p.fc + p.rate_len), FC_MIN), 1.0)
	if p.f4 > 0.0:
		if p.recompute:
			_build(p)
			_untwist(p)
		else:
			_carry(p)


## FUN_00297aa0: within m = min(rate x +0xf4 / 2, length) of an end the factor is the distance / m.
func _shorten(p: Part, v: float) -> float:
	if v >= 1.0:
		return 1.0
	var total := p.spline.total
	var m := minf(p.rate * p.f4 * 0.5, total)
	var s := p.ec
	if s >= total * 0.5:
		s = total - s
	if m * v < s and s < m:
		return s / m
	return v


func _point_at(p: Part, s: float) -> Vector3:
	var st := p.spline.locate(s)
	return p.spline.point(st[0], st[1])


## FUN_00297340: the centre pair at the glint, (segs - 1) / 2 pairs up to Lh past it and as many down, Lh = rate x +0xfc x +0xf4
## / 2; the flash at the glint; the alpha.
func _build(p: Part) -> void:
	var a := (p.eye - p.tip).normalized()
	var st := p.spline.locate(p.ec)
	var tl := (p.m.basis * p.spline.tangent(st[0], st[1])).normalized().length()
	if not (tl > TANGENT_OK[0] and tl < TANGENT_OK[1]):
		p.shown = false                        # +0x23 = 0
		return
	var x := absf(a.dot((p.m.basis * p.axis).normalized()))    # FUN_00296158
	var cap := _cap(p, x)
	var base := p.block(p.ring)
	_pair(p, p.ec, cap, base + p.segs - 1)
	var k := (p.segs - 1) / 2
	if k >= 1:
		var lh := p.rate * p.fc * p.f4 * 0.5
		var up := (minf(p.ec + lh, p.spline.total) - p.ec) / k
		var down := (p.ec - maxf(p.ec - lh, 0.0)) / k
		for i in range(1, k + 1):
			_pair(p, p.ec + i * up, cap, base + p.segs - 2 * i - 1)
			_pair(p, p.ec - i * down, cap, base + p.segs + 2 * i - 1)
	if p.flash:
		p.flash.pos = p.m * p.spline.point(st[0], st[1])
		p.flash.turn = p.ec
	p.f8 = _seen(p, x)
	_alpha(p)


## FUN_00296220: the half width's cap, narrower as the blade turns edge-on.
func _cap(p: Part, x: float) -> float:
	var mw := p.spline.max_width
	if x <= CAP_AT and mw >= CAP_MIN:
		return (mw - CAP_MIN) * (1.0 - (CAP_AT - x) / CAP_AT) + CAP_MIN
	return mw


## FUN_002971b0 / FUN_00296510: the point at arc s and its two vertices across (point - eye) x tangent at the capped half width,
## its sign by the flip (the loop byte inverting it).
func _pair(p: Part, s: float, cap: float, i: int) -> void:
	var st := p.spline.locate(s)
	var w := minf(p.spline.width(st[0], st[1]), cap)
	var at := p.m * p.spline.point(st[0], st[1])
	var tg := (p.m.basis * p.spline.tangent(st[0], st[1])).normalized()
	var side := (at - p.eye).cross(tg)
	if p.flip != p.loop:
		w = -w
	var l := side.length()
	side = side * (w / l) if l > 0.0 else Vector3.ZERO
	p.pos[i] = at + side
	p.pos[i + 1] = at - side


## FUN_00296688: the alpha by facing, 0 below 0.04, ramping in up to 0.3.
func _seen(p: Part, x: float) -> float:
	if x < SEE_MIN:
		return 0.0
	var v := (p.f4 - BRIGHT_BASE) * SEE_GAIN / BRIGHT_SPAN + SEE_FLOOR
	if x < SEE_FULL:
		v *= (x - SEE_MIN) / SEE_SPAN
	return v


## FUN_00296738: the current block's alpha min(a, 1) x 0.55; when the ring moved the other blocks fade by 0.65.
func _alpha(p: Part) -> void:
	var a := p.f8
	if p.fc < SHORT:
		a *= 1.0 - (SHORT - p.fc) / SHORT
	a = maxf(a * p.fade * p.alpha, 0.0)
	var base := p.block(p.ring)
	for j in 2 * p.segs:
		p.alphas[base + j] = minf(a, 1.0) * STRIP_ALPHA
	if p.ring != p.last_ring:
		for r in RINGS:
			if r != p.ring:
				for j in 2 * p.segs:
					p.alphas[p.block(r) + j] *= TRAIL_FADE
	p.last_ring = p.ring


## FUN_002969a8: a pair whose (v0 - v1) points against the previous pair's is swapped.
func _untwist(p: Part) -> void:
	var base := p.block(p.ring)
	var prev := p.pos[base] - p.pos[base + 1]
	for j in range(1, p.segs):
		var i := base + 2 * j
		var cur := p.pos[i] - p.pos[i + 1]
		if prev.dot(cur) < 0.0:
			var t := p.pos[i]
			p.pos[i] = p.pos[i + 1]
			p.pos[i + 1] = t
			prev = -cur
		else:
			prev = cur


## FUN_00297690: the last block's pairs moved by their centres' shift to this frame's points.
func _carry(p: Part) -> void:
	var base := p.block(p.ring)
	var last := p.block((p.ring + RINGS - 1) % RINGS)
	_shift(p, p.ec, base + p.segs - 1, last + p.segs - 1)
	var k := (p.segs - 1) / 2
	if k >= 1:
		var lh := p.rate * p.fc * p.f4 * 0.5
		var up := (minf(p.ec + lh, p.spline.total) - p.ec) / k
		var down := (p.ec - maxf(p.ec - lh, 0.0)) / k
		for i in range(1, k + 1):
			_shift(p, p.ec + i * up, base + p.segs - 2 * i - 1, last + p.segs - 2 * i - 1)
			_shift(p, p.ec - i * down, base + p.segs + 2 * i - 1, last + p.segs + 2 * i - 1)
	if p.flash:
		p.flash.pos = p.m * _point_at(p, p.ec)
		p.flash.turn = p.ec
	_alpha(p)


## FUN_002972a8 / FUN_002970a8.
func _shift(p: Part, s: float, i: int, from: int) -> void:
	var at := p.m * _point_at(p, s)
	var d := at - (p.pos[from] + p.pos[from + 1]) * 0.5
	p.pos[i] = p.pos[from] + d
	p.pos[i + 1] = p.pos[from + 1] + d


## FUN_00295ff0: a new flash task (its position comes with the part's next build or carry).
func _new_flash(p: Part) -> void:
	var f := Flash.new()
	f.owner = parts.find(p)
	p.flash = f
	flashes.append(f)


## FUN_00298a80: dies at life 0 or a zero position, else shrinks and fades with its life (the task's counter +0x26, one a
## frame, 59 left at the end of the frame that made it [C capture, glare_select3]); the destructor 0x298890 clears the part's +0xe0.
func _flash_step(f: Flash) -> void:
	if f.pos == Vector3.ZERO or f.life <= 0:
		flashes.erase(f)
		var p: Part = parts[f.owner]
		if p.flash == f:
			p.flash = null
		return
	f.half -= FLASH_SHRINK
	f.alpha = f.life * FLASH_ALPHA
	f.life -= 1


## The strips as triangles: {vertices, uvs, colours}, every block with alpha of every drawn part (u 0 / 1 across a pair, v = j /
## (segs - 1) along); seen from `cam` (a camera's world transform, looking along its -z), a triangle with a vertex whose w (its
## depth in front of the camera) is below W_REJECT is left out (FUN_00113388's ADC, above).
func strips(cam := Transform3D.IDENTITY, culled := false) -> Dictionary:
	var view := cam.affine_inverse()
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var col := PackedColorArray()
	for p: Part in parts:
		if p.kind == SET or not p.shown or not p.strip_on:
			continue
		for r in RINGS:
			var base := p.block(r)
			var a := p.alphas[base]
			if a <= 0.0:
				continue
			var c := GsDepth.stored(Color(p.colour, a))
			var out := PackedByteArray()                   # per vertex of the block: rejected
			out.resize(2 * p.segs)
			if culled:
				for i in out.size():
					out[i] = int(-(view * p.pos[base + i]).z < W_REJECT)
			for j in p.segs - 1:
				var t0 := float(j) / (p.segs - 1)
				var t1 := float(j + 1) / (p.segs - 1)
				var k := 2 * j
				var i := base + k
				if out[k + 1] or out[k + 2]:               # the pair's two triangles share this edge
					continue
				if not out[k]:
					v.append_array([p.pos[i], p.pos[i + 1], p.pos[i + 2]])
					uv.append_array([Vector2(0, t0), Vector2(1, t0), Vector2(0, t1)])
					col.append_array([c, c, c])
				if not out[k + 3]:
					v.append_array([p.pos[i + 1], p.pos[i + 3], p.pos[i + 2]])
					uv.append_array([Vector2(1, t0), Vector2(1, t1), Vector2(0, t1)])
					col.append_array([c, c, c])
	return {vertices = v, uvs = uv, colours = col}


## The flashes as camera-facing quads turned by their +0x3c turns (FUN_00110d30's corner order, above): {vertices, uvs, colours}.
## `lim`: GsDepth.reach of the view (a flash with a corner outside it is not drawn).
func flash_quads(cam: Transform3D, lim := Vector2(INF, INF)) -> Dictionary:
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var col := PackedColorArray()
	for f: Flash in flashes:
		if f.half <= 0.0 or not _viewed(parts[f.owner]):
			continue
		if not GsDepth.on_frame(cam.affine_inverse() * f.pos, lim, GsDepth.turned_box(Vector2(f.half, f.half), f.turn) / GsDepth.CONTEXT_ASPECT):
			continue
		var ang := TAU * f.turn
		var bx := cam.basis.x / GsDepth.CONTEXT_ASPECT.x
		var by := cam.basis.y / GsDepth.CONTEXT_ASPECT.y
		var x := (bx * cos(ang) + by * sin(ang)) * f.half
		var y := (by * cos(ang) - bx * sin(ang)) * f.half
		var c := GsDepth.stored(Color(1, 1, 1, f.alpha))
		for q in [[-1, 1, 0, 0], [1, 1, 1, 0], [-1, -1, 0, 1], [1, 1, 1, 0], [1, -1, 1, 1], [-1, -1, 0, 1]]:
			v.append(f.pos + x * q[0] + y * q[1])
			uv.append(Vector2(q[2], q[3]))
			col.append(c)
	return {vertices = v, uvs = uv, colours = col}


## The texture set of fx_0006.glb (WeaponTrail.load_pack), loaded once.
static func sprites() -> Dictionary:
	if _sprites.is_empty() and ResourceLoader.exists(PACK):
		var scene := load(PACK) as PackedScene
		if scene == null:
			push_warning("%s does not load as a scene: the weapon glare is not drawn" % PACK)
			return _sprites
		var n := scene.instantiate()
		_sprites = WeaponTrail.load_pack(FighterFx.fx_pack(n))[0]
		n.free()
		if _sprites.is_empty():
			push_warning("%s has no sc3_fx_pack: the weapon glare is not drawn" % PACK)
	return _sprites


## Two meshes under `parent` (whose transform stays the identity: the vertices are in world space).
func attach(parent: Node) -> void:
	var sp := sprites()
	_strip_mesh = _mesh(parent, sp.get(SPRITE_STRIP), STRIP_BIAS, false)
	_flash_mesh = _mesh(parent, sp.get(SPRITE_STAR), FLASH_BIAS, true)


## The meshes gone with their weapon (FUN_001e27c8 deletes the weapon's object, GlareMan under it).
func detach() -> void:
	for mi in [_strip_mesh, _flash_mesh]:
		if mi:
			(mi as MeshInstance3D).queue_free()
	_strip_mesh = null
	_flash_mesh = null


## `held`: the shifted depth held in DEPTH_FLOOR .. DEPTH_CEILING (the flash's), else unclamped through the GS's Z (the strips').
static func _mesh(parent: Node, tex: Texture2D, bias: float, held: bool) -> MeshInstance3D:
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = GsDepth.with_funcs(SHADER)
	mat.shader = sh
	mat.render_priority = StageFx.EFFECT_PRIORITY                # after the stage's blended layers
	mat.set_shader_parameter("tex", tex)
	mat.set_shader_parameter("bias", bias)
	mat.set_shader_parameter("held", held)
	mat.set_shader_parameter("depth_floor", DEPTH_FLOOR)
	mat.set_shader_parameter("depth_ceiling", DEPTH_CEILING)
	var mi := MeshInstance3D.new()
	mi.mesh = ArrayMesh.new()
	mi.material_override = mat
	mi.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
	mi.visible = tex != null
	parent.add_child(mi)
	return mi


## This frame's strips and flashes into the meshes.
func draw(cam: Transform3D, half_tan: float) -> void:
	_fill(_strip_mesh, strips(cam, true))
	_fill(_flash_mesh, flash_quads(cam, GsDepth.reach(half_tan)))


static func _fill(mi: MeshInstance3D, d: Dictionary) -> void:
	if mi == null:
		return
	var am := mi.mesh as ArrayMesh
	am.clear_surfaces()
	if (d.vertices as PackedVector3Array).is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = d.vertices
	arrays[Mesh.ARRAY_TEX_UV] = d.uvs
	arrays[Mesh.ARRAY_COLOR] = d.colours
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
