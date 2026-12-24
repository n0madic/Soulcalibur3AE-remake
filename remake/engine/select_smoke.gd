class_name SelectSmoke
extends RefCounted
## The character select's smoke (docs/04 2.2.2 "The smoke"; B03 FUN_002677e8 / FUN_00266a38 / FUN_00266fd0 / FUN_00266028 /
## FUN_002665c8): per side a list of bone boxes from the fighter's body and weapon strings, one emitter a frame, three billboard
## layers per emitter over the MOYA sheet that follow the preview's bones, flare with the preview's smoke word (+0x74) and drift
## off once its fighter is in.  The particle arrays come from the effect pool (FUN_0020b140: 2 KB blocks, a pool-out flag on
## the P1 preview task), and the draw enters every particle into the ordering table by depth (FUN_00110d30 / FUN_0010d868), so
## the three blends interleave far to near.  The random draws come from an RNG of its own (the game's FUN_00154f98 /
## FUN_00154940 / FUN_00155078 / FUN_001551c0 are not mirrored).

# The emitter strings (B03 0x42d358 body, 0x42d858 weapon, 0x42ddf8 the rows of the ids from 0x30; FUN_001fc1a8 / FUN_001fc240
# with their fallbacks resolved) are the executable's: tools/viewer_assets.py --smoke-tables (make import) writes them from the
# user's copy of the game to DATA: {strings: the distinct strings (hex: a letter, two bytes, the count, then 8-byte records),
# body: BODY_IDS x BODY_VARIANTS indices into them, weapon: WEAPON_IDS x WEAPONS, rows: {id: the ids from 0x30 that have a
# row: ROW_WEAPONS indices}}.  test_select_smoke.gd checks them against SC3_B03_IMAGE.
const DATA := "res://assets/data/smoke_tables.json"
# the particle size by layer (x the cell): SmokeD, SmokeL, SmokeS, -, then the same for a grown cell
const LAYER_SIZES := [2.0999999046325684, 1.899999976158142, 0.949999988079071, 0.0, 2.125, 2.0, 1.5, 0.0]

const BODY_IDS := 0x50
const FEMALE_BODY := 10                   # the body strings of a female id from 0x50 (FUN_001fc1a8)
const BODY_VARIANTS := 4
const VARIANT_FOLD := 8                   # a variant above 7 less 8 (FUN_001fc1a8)
const WEAPON_IDS := 0x28
const WEAPONS := 9
const ROW_WEAPONS := 7
const NO_WEAPON_ID := 0x25                # Olcadan: no weapon list (FUN_002677e8)
const SETSUKA := 0x22                     # resource id: its emitter on bone 26 copies slot 24 to slot 26 (FUN_00266fd0)
const SETSUKA_BONES := Vector2i(26, 24)
const REBUILT_ID := 0x4a                  # resource id: the slots from 24 rebuilt from slot 23 (FUN_00266fd0, B03 0x267170)
const REBUILT_FIRST := 24
const REBUILT_BASE := 23
const REBUILT_TURNS := [0.0, -0.01111111044883728, 0.01111111044883728, 0.02222222089767456]   # about y by bone & 3
const LETTER := 0x41                      # FUN_001fc2f8: scale 1 + (letter - 'A') / 4
const LETTER_STEP := 0.25
const HUNDREDTH := 0.009999999776482582   # the strings' hundredths (float32 0.01)
const BONE_FOLD := 0x40                   # |bone| >= 0x40 in a string: +-0xc0 added, which the emitter's init takes back as 0x100
const BONE_ADD := 0xc0
const BONE_WRAP := 0x100
const DONE := 9999                        # +0x88 once the list is out (FUN_002677e8)
# FUN_002677e8 cases 2 .. 4: [bone, size (w unused), offset] of the emitters after the list
const EXTRAS := [[6, Vector4(0.099999994, 0.099999994, 0.099999994, 0.0), Vector3(0.0, 0.099999994, 0.0)],
		[10, Vector4(0.099999994, 0.099999994, 0.099999994, 0.0), Vector3(0.0, -0.099999994, 0.0)],
		[5, Vector4(0.049999997, 0.14999999, 0.14999999, 0.0), Vector3(-0.049999997, 0.0, 0.14999999)]]
# the emitter's init (FUN_00266a38)
const BOX_SCALE := 0.625
const CENTRE := 0.3999999761581421
const CELL := 1.0499999523162842
const ROUND_UP := 0.9998999834060669
const GROW := 1.125
const GRID_MIN := 4
const GRID_MAX := 50
const DENSE := 1.25
const DENSE_BONES := [3, 4, 14]
const BROWN_MODES := [7, 8, 0xe]          # DAT_0041971e: brown-tinted colours (no arcade mode stores them)
# RGBA by kind (+0x130 + 0x10 kind): SmokeL additive, SmokeS mix, SmokeD subtractive
const COLOURS := [Color(0.16, 0.19999999, 0.17999999, 0.86999995), Color(0.48, 0.5, 0.5, 1.0),
		Color(0.17999999, 0.19999999, 0.19999999, 0.5)]
const COLOURS_BROWN := [Color(0.21, 0.19, 0.13999999, 0.84999996), Color(0.54999995, 0.39999998, 0.29999998, 1.0),
		Color(0.19999999, 0.17999999, 0.17999999, 0.5)]
# the layers in creation order (task priorities 2, 1, 0): [kind, size table index, scroll a frame, spread across]
const LAYERS := [[2, 0, 0.00729927, 0.9], [0, 1, 0.009708737, 0.75], [1, 2, 0.014925373, 0.32999998]]
const UPDATE_ORDER := [1, 0, 2]           # the layers run by task priority: SmokeS, SmokeL, SmokeD
const FACTOR := [1.25, 1.149999976158142, 1.0999999046325684]   # +0x38: the ordering table's key factor and the Z's scale
# the effect pool (PTR_DAT_0043f230 + 0x44: FUN_0020fb70 / FUN_0020afa0 / FUN_0020b140; FUN_00266028's request)
const POOL_BLOCK := 0x800                 # FUN_0020afa0's block size
const POOL_BLOCKS := 282                  # the region 0x41aaa8 (0x18e000) less FUN_001a5ba0's 1 MB, its block table taken out [L]
const POOL_RESERVE := 0x29                # FUN_00266028 asks only while free - bytes / 2 KB stays at 41 blocks or more
const PARTICLE_BYTES := 0x70
const POOL_TRIES := 0x33                  # the 51st refusal ends the layer task (+0x25)
# the draw (FUN_00110d30: GS ALPHA 0x48 additive, 0x44 (Cs - Cd) As + Cd, 0x42 Cd - Cs As) into the ordering table (FUN_0010d868)
const NEAR_W := 0.08                      # FUN_00110d30 draws a particle whose w is above 0.08
const KEY_MAX := 12.5                     # FUN_0010d868 drops a key +0x38 / w above 12.5
const KEY_SCALE := 0.11999999731779099
const OT_ENTRIES := 0x1fea
const OT_SEGMENTS := 1                    # FUN_0012ae08: one per active camera, the select's one [L]
const OT_BUCKETS := float(OT_ENTRIES / OT_SEGMENTS - 2)   # DAT_004e4d34
const FLIP_CODE := 256                    # the instance's code: frame + 256 flips + 1024 blend
const BLEND_CODE := 1024
const RENDER_PRIORITY := StageFx.EFFECT_PRIORITY   # after the fighters' blended layers: the table goes out after the models [L]
# FUN_00110d30 without +0x1f: Z = FACTOR z' / w (GsDepth), so the smoke shows over the fighter it stands a little behind (at 4.5 m
# the additive layer is drawn as at 3.6 m) [C: the select's save states, states_select, every record's +0x38 and header +0x1f].
# Regression: drawn at its own depth, a fighter coming out of it stood in front of the smoke.
# One MultiMesh in the table's order: each blend as a premultiplied blend Cs' + (1 - As') Cd on the float colour buffer
# (additive: Cs As, As' 0; mix: Cs As, As; subtractive: -Cs As, 0), so the order between the blends is kept; the GS clamps
# every blend to 0 .. 255, this buffer does not.
const SHADER := """
shader_type spatial;
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled;
uniform sampler2D tex : filter_linear;
uniform vec2 grid = vec2(1.0);
uniform vec3 z_scale = vec3(1.0);                                 // per blend: FACTOR
varying vec2 local_uv;
varying vec2 cell0;
varying flat int flips;
varying flat int blend;
GS_DEPTH_FUNCS
void vertex() {
	vec3 c = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float a = INSTANCE_CUSTOM.z * TAU;
	vec2 q = VERTEX.xy * 2.0 * INSTANCE_CUSTOM.xy;
	q = vec2(q.x * cos(a) - q.y * sin(a), q.x * sin(a) + q.y * cos(a));
	vec2 h = mat2(vec2(abs(cos(a)), abs(sin(a))), vec2(abs(sin(a)), abs(cos(a)))) * abs(INSTANCE_CUSTOM.xy);
	int code = int(INSTANCE_CUSTOM.w + 0.5);
	int cell = code % 256;
	local_uv = UV;
	cell0 = vec2(float(cell % int(grid.x)), float(cell / int(grid.x)));
	flips = (code / 256) % 4;
	blend = code / 1024;
	POSITION = gs_lost(PROJECTION_MATRIX, c, h) ? GS_NOWHERE
			: gs_at_depth(PROJECTION_MATRIX, vec4(c + vec3(q, 0.0), 1.0), gs_scaled_w(-c.z, z_scale[blend]));
}
void fragment() {
	vec2 uv = local_uv;
	if ((flips & 1) != 0) { uv.x = 1.0 - uv.x; }
	if ((flips & 2) != 0) { uv.y = 1.0 - uv.y; }
	vec4 t = texture(tex, (cell0 + uv) / grid);
	vec4 m = gs_mixed(t, COLOR);
	ALBEDO = blend == 2 ? -gs_taken(t, COLOR).rgb : blend == 1 ? m.rgb * m.a : gs_added(t, COLOR).rgb;
	ALPHA = blend == 1 ? m.a : 0.0;
}
"""
# the emitter's update (FUN_00266fd0)
const FADE_IN := 0.08333333               # x DAT_00398f70 a frame while attached
const FADE_OUT := 0.045454543             # a frame while dying
const DRAWN_MANY := 0x515                 # the frame before drew this many: the handover index / 64
const INDEX_SHIFT := 64
const DRAWN_FULL := 0x9c4                 # the frame before drew more: the detached emitter dies one reload on
const LIFE_RELOADS := 2
const TRAIL_WAIT := 4                     # k 0 for the first 3 frames of state 1
const TRAIL_STEP := 0.00125
const TRAIL_MAX := 0.0625
const BLEND_MIN := 0.125                  # FUN_00101938's weight of the old rows
const FREE_RISE := 0.96
const FACTOR_STEP := 0.03333333
# the particles (FUN_00266028 / FUN_002665c8)
const FRAMES := 64.0
const GRID := Vector2(8.0, 8.0)           # MOYA: 8 x 8 frames (the UV table B03 0x4d3390, entry = the frame)
const STEP_BASE := 0.5
const STEP_RAND := 0.125
const SPIN := 0.0009765625
const SPIN_SIGN := 0x10
const FLIP_SHIFT := 3
const JITTER := 0.29999998
const SPREAD_STEP := 0.25
const SPREAD_RAND := 0.6666666
const SIZE_RAND := 0.19999999
const EDGE := 0.9
const EDGE_FADE := 10.0
const MIN_ALPHA := 0.0078125
const CROWD := 0x5dc                      # past 1500 drawn the minimum alpha rises by 0.001 a particle
const CROWD_STEP := 0.0009999999
const DRAW_MAX := 0x9c5                   # from 2501 drawn none is
const DRIFT := 0.01
const DRIFT_CHOOSING := 0.0139999995      # while the preview's +0x52 is 0
const DRIFT_STATE := 3                    # the preview's states 3 / 4: the fighter is in
# the preview task's off-screen bones (B03 0x4d27b8) and its screen box (FUN_00267d68, the 640 x 448 frame of FUN_00120cc0)
const SCREEN_BONES := [9, 13, 14, 16, 15, 17, 20, 19, 21]
const SCREEN_MIN := Vector2(-32.0, -32.0)
const SCREEN_MAX := Vector2(672.0, 370.0)
const SCREEN := Vector2(640.0, 448.0)
const SLOTS := 32
const ALL_ON := 0xffffffff
const ZERO := Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), Vector3.ZERO)
const FLOATS := 20                        # a MultiMesh instance: 12 transform + 4 colour + 4 custom floats


class Emitter:
	var index := 0                        # the task priority +0x20: the record's index, the extras after the list
	var bone := 0                         # +0x68
	var start := 0                        # +0x70: the preview's reloads at the start
	var box := Vector4.ZERO               # +0xa0 (w: the record's s8, unused)
	var offset := Vector3.ZERO            # +0x90
	var centre := 0.0                     # +0x6c
	var point := Vector3.ZERO             # +0x80
	var mode := 0                         # the layers' +0xdc: 0 x longest, 1 y, 2 z
	var colours: Array = []               # +0x130: RGBA by kind
	var fade := 0.0                       # +0x58
	var strength := 0.0                   # +0x5c: the preview's +0x74 while attached
	var f := 0.0                          # +0x60
	var detached := false                 # +0x54
	var dying := false                    # +0x50
	var started := false                  # +0x160
	var frames := 0                       # +0x78
	var k := 0.0                          # +0x7c
	var factor := 0.0                     # +0x74 (nothing sets it: the detached box follows the bone when its z falls)
	var raw := ZERO                       # +0xf0: the bone's rows (engine rows = basis columns), row 3 the position
	var scaled := ZERO                    # +0xb0: the rows x the box
	var hidden := false                   # task flag 0x800 this frame
	var matrix := false                   # the port's: a bone matrix has been read (nothing is drawn before)
	var layers: Array = []                # [Layer] in creation order


class Layer:
	var kind := 0                         # +0xe0
	var count := 0                        # +0x58
	var size := 0.0                       # +0xc8
	var scroll := 0.0                     # +0xcc
	var phase := 0.0                      # +0xd0
	var spread := 0.0                     # +0xd8
	var mode := 0                         # +0xdc
	var ready := false                    # the particles are made (FUN_00266028 on the first update)
	var scale := 0.0                      # the draw entries' +0x40 / +0x44
	var local := PackedVector3Array()     # the particle's +0 .. +8 (w 1)
	var frame := PackedFloat32Array()     # +0x10
	var step := PackedFloat32Array()      # +0x14
	var spin := PackedFloat32Array()      # +0x18
	var a := PackedFloat32Array()         # +0x1c: the colour's A (layer 0: grown with the cell)
	var pos := PackedVector3Array()       # the draw entry's +0x00
	var offset := PackedVector3Array()    # +0x10
	var alpha := PackedFloat32Array()     # +0x2c
	var half := PackedFloat32Array()      # +0x30 / +0x34
	var turn := PackedFloat32Array()      # +0x3c
	var flips := PackedInt32Array()       # +0x4d
	var visible := PackedByteArray()      # +0x4c
	var colour := Color()
	var blocks := 0                       # the effect pool's blocks of the particle array (+0xd4)
	var tries := 0                        # +0xec: the pool's refusals
	var dead := false                     # +0x25 after the 51st refusal


class SideList:
	var records: Array = []               # the side's buffer 0x526c70 + 0x400 side: [{size, offset, bone}]
	var step := -1                        # the preview's +0x84
	var created := DONE                   # +0x88
	var reloads := -1                     # the preview's reloads the list started for
	var emitters: Array = []
	var mask := ALL_ON                    # the preview's +0x7c
	var bones: Array = []                 # the preview's 32 slots this frame, [] while the port has no rig of it
	var id := -1
	var resource := -1                    # the preview fighter's resource id (+0x2322)
	var hidden := false                   # the preview's task flag 0x800 (select byte 1 .. 5)


var rng: GameRng                          # the emitter's layer phases Park-Miller (FUN_00266a38), the particles TT800 / Park-Miller /
                                          # taus88 (FUN_00266028) [C: A10 FUN_00267030 / FUN_00266620]
var brown := false
var sides: Array = [SideList.new(), SideList.new()]
var drawn := 0                            # the P1 preview task's +0x90
var drawn_prev := 0                       # +0x94
var pool_free := POOL_BLOCKS              # the effect pool's free blocks (FUN_0020b8e8)
var pool_out := false                     # the P1 preview task's +0xa0: a layer found no memory this frame or the one before
var pool_out_next := false                # +0xa4: this frame's refusal, copied to +0xa0 at the task's next update
var mesh: MultiMeshInstance3D             # the particles in the ordering table's order
var _buf := PackedFloat32Array()
static var _loaded := false
static var _strings: Array = []
static var _body := PackedInt32Array()
static var _weapon := PackedInt32Array()
static var _rows := {}


## `game_mode`: DAT_0041971e (7, 8, 0xe take the brown colours).
func _init(seed_value := 0, game_mode := 1) -> void:
	rng = GameRng.seeded(seed_value)
	brown = game_mode in BROWN_MODES


## The host's generator from now on (the flow's: the game's one state).
func share(shared: GameRng) -> void:
	rng = shared


# ------------------------------------------------------------------------------------------------------------- the strings

## Takes `t` (DATA's format) as the tables, {} for none: the loader's and the tests'.
static func set_tables(t: Dictionary) -> void:
	_loaded = true
	_strings = t.get("strings", []).map(func(s: String) -> PackedByteArray: return s.hex_decode())
	_body = PackedInt32Array(t.get("body", []))
	_weapon = PackedInt32Array(t.get("weapon", []))
	_rows = {}
	var rows: Dictionary = t.get("rows", {})
	for id in rows:
		_rows[int(id)] = PackedInt32Array(rows[id])


## Reads DATA; without the file or with another format the smoke has no strings (no records), which it warns of.
static func load_tables() -> void:
	var t = JSON.parse_string(FileAccess.get_file_as_string(DATA)) if FileAccess.file_exists(DATA) else null
	var whole: bool = t is Dictionary and t.get("body", []).size() == BODY_IDS * BODY_VARIANTS \
			and t.get("weapon", []).size() == WEAPON_IDS * WEAPONS
	if not whole:
		push_warning("select_smoke: no emitter strings at %s (make import): the select's smoke has no bone boxes" % DATA)
	set_tables(t if whole else {})


## The string `table`[`i`] names; empty without the tables.
static func _string(table: PackedInt32Array, i: int) -> PackedByteArray:
	return PackedByteArray() if i >= table.size() else _strings[table[i]]


## FUN_001fc1a8 [B03]: an id from 0x50 (no roster fighter: the select never asks one) takes variant 0 of id 10 when its
## sc3_fighter_info record is female (+6 = 1, FighterInfo.female), else of id 0; a variant above 7 less 8, outside 0 .. 3 0.  A string
## whose first byte is not 'A' .. 'Z' falls back to entry 0: all 96 strings start with a capital, so the port has no fallback.
## [C code + data]
static func body_string(fid: int, variant: int) -> PackedByteArray:
	if fid >= BODY_IDS:
		fid = FEMALE_BODY if FighterInfo.female(fid) else 0
		variant = 0
	if fid < 0:
		fid = 0
	if variant > 7:
		variant -= VARIANT_FOLD
	if variant < 0 or variant >= BODY_VARIANTS:
		variant = 0
	if not _loaded:
		load_tables()
	return _string(_body, fid * BODY_VARIANTS + variant)


## FUN_001fc240: the ids 0 .. 0x27 by the table, the ids with a row by it, the others as id 0 weapon 0.
static func weapon_string(fid: int, w: int) -> PackedByteArray:
	if not _loaded:
		load_tables()
	if _rows.has(fid):
		return _string(_rows[fid], w if w >= 0 and w < ROW_WEAPONS else 0)
	if fid < 0 or fid >= WEAPON_IDS:
		fid = 0
		w = 0
	return _string(_weapon, fid * WEAPONS + (w if w >= 0 and w < WEAPONS else 0))


static func _s8(b: int) -> int:
	return b - 0x100 if b >= 0x80 else b


## FUN_001fc2f8: a string's records {size: Vector4 (w the s8, unused), offset, bone (folded: 87 -> 279)}.
static func decode(s: PackedByteArray) -> Array:
	if s.is_empty():
		return []
	var scale := StageAnim.fpu_add(StageAnim.chop((s[0] - LETTER) * LETTER_STEP), 1.0)
	var out := []
	for i in s[3]:
		var o := 4 + 8 * i
		var bone := _s8(s[o + 7])
		if absi(bone) >= BONE_FOLD:
			bone = bone + BONE_ADD if bone >= 0 else -(absi(bone) + BONE_ADD)
		out.append({size = Vector4(_hundredths(s[o], scale), _hundredths(s[o + 1], scale), _hundredths(s[o + 2], scale),
				float(_s8(s[o + 3]))), offset = Vector3(_hundredths(_s8(s[o + 4]), scale),
				_hundredths(_s8(s[o + 5]), scale), _hundredths(_s8(s[o + 6]), scale)), bone = bone})
	return out


static func _hundredths(v: int, scale: float) -> float:
	return StageAnim.chop(StageAnim.chop(v * HUNDREDTH) * scale)


## The side's records for fighter `fid` in variant `variant` with weapon `w` (FUN_002677e8 case 0): body, then weapon.
static func records(fid: int, variant: int, w: int) -> Array:
	var out := decode(body_string(fid, variant))
	if fid != NO_WEAPON_ID:
		out.append_array(decode(weapon_string(fid, w)))
	return out


## The emitter's bone index from a record's (FUN_00266a38): |bone|, less 0x100 above 0xff.
static func emitter_bone(record_bone: int) -> int:
	var b := absi(record_bone)
	return b - BONE_WRAP if b > 0xff else b


# ------------------------------------------------------------------------------------------------------------- the emitter

## FUN_00266a38's grid of a scaled box: [particles of the layers 2 / 0, of layer 1, particle size by kind, grown, mode].
static func grid(box: Vector4, bone: int) -> Array:
	var x := box.x
	var longest := box.y
	var small := box.z
	var mode := 1
	if not box.z < box.y:
		mode = 2
		longest = box.z
		small = box.y
	if longest < x:
		mode = 0
	var cell := StageAnim.chop(small * CELL)
	var n := int(StageAnim.chop(StageAnim.fpu_add(StageAnim.chop(longest / cell), ROUND_UP) * GROW)) \
			* int(StageAnim.chop(StageAnim.fpu_add(StageAnim.chop(x / cell), ROUND_UP) * GROW))
	n = maxi(n, GRID_MIN)
	var grown := n > GRID_MAX
	var steps := 0
	while n > GRID_MAX:
		cell = StageAnim.chop(cell * GROW)
		n = int(StageAnim.fpu_add(StageAnim.chop(longest / cell), ROUND_UP)) \
				* int(StageAnim.fpu_add(StageAnim.chop(x / cell), ROUND_UP))
		steps += 1
	var t := 4 if grown else 0
	var sizes := [0.0, 0.0, 0.0]
	for l in LAYERS:
		sizes[l[0]] = StageAnim.chop(cell * float(LAYER_SIZES[t + int(l[1])]))
	var dense := int(StageAnim.chop(n * (DENSE if bone in DENSE_BONES else 1.0)))
	return [n, dense, sizes, steps, mode]


## FUN_00266a38: an emitter for a record's (or an extra's) bone, size and offset, started at the preview's `reloads`.
func emitter(index: int, record_bone: int, size: Vector4, offset: Vector3, reloads: int) -> Emitter:
	var e := Emitter.new()
	e.index = index
	e.start = reloads
	e.box = Vector4(StageAnim.chop(size.x * BOX_SCALE), StageAnim.chop(size.y * BOX_SCALE), StageAnim.chop(size.z * BOX_SCALE),
			size.w)
	e.offset = offset
	e.centre = StageAnim.chop(e.box.x * CENTRE)
	e.point = Vector3(StageAnim.fpu_add(offset.x, e.centre), offset.y, offset.z)
	e.colours = (COLOURS_BROWN if brown else COLOURS).duplicate()
	e.bone = emitter_bone(record_bone)
	var g := grid(e.box, e.bone)
	e.mode = g[4]
	var a: float = (e.colours[0] as Color).a
	for i in int(g[3]):
		a = StageAnim.chop(a * GROW)
	e.colours[0] = Color((e.colours[0] as Color), a)
	for l in LAYERS:
		var kind: int = l[0]
		var phase := rng.pm_float()
		if kind == 1 and record_bone < 0:      # no SmokeS for a negative bone (case 1 makes none: it skips them)
			continue
		var y := Layer.new()
		y.kind = kind
		y.count = int(g[1]) if kind == 1 else int(g[0])
		y.size = g[2][kind]
		y.scroll = l[2]
		y.phase = phase
		y.spread = l[3]
		y.mode = e.mode
		e.layers.append(y)
	return e


## FUN_00102ef0: the point through the rows.
static func through(m: Transform3D, p: Vector3) -> Vector3:
	return m * p


## FUN_00103050: new + t (old - new).
static func toward(new: Vector3, old: Vector3, t: float) -> Vector3:
	return new + t * (old - new)


## FUN_00101938: the rows of `a` toward `b` by t (rows 0, 1 and 3 interpolated, then rebuilt orthonormal: row 0 normalised,
## row 2 = row 0 x row 1, row 1 = row 2 x row 0).
static func rows_toward(a: Transform3D, b: Transform3D, t: float) -> Transform3D:
	var r0 := a.basis.x.lerp(b.basis.x, t)
	var r1 := a.basis.y.lerp(b.basis.y, t)
	var r2 := r0.cross(r1)
	r0 = r0.normalized()
	r1 = r2.cross(r0).normalized()
	return Transform3D(Basis(r0, r1, r2.normalized()), a.origin.lerp(b.origin, t))


## The rows x the box (FUN_00266fd0's vmulbc): row i x box[i], row 3 kept.
static func scale_rows(m: Transform3D, box: Vector4) -> Transform3D:
	return Transform3D(Basis(m.basis.x * box.x, m.basis.y * box.y, m.basis.z * box.z), m.origin)


## The trail's k after `frames` frames of state 1 (FUN_00266fd0): 0 for 3 frames, then +0.00125 a frame up to 1/16.
static func trail_k(frames: int, k: float) -> float:
	return 0.0 if frames < TRAIL_WAIT else clampf(StageAnim.fpu_add(k, TRAIL_STEP), 0.0, TRAIL_MAX)


## One frame of FUN_00266fd0 for emitter `e` of side `sd` (preview `p`): false once it dies.
func emitter_step(e: Emitter, sd: SideList, p: SelectPreview, rate := 1.0) -> bool:
	e.hidden = sd.hidden
	if sd.hidden:                              # the preview's flag 0x800, inherited: the fade restarts
		e.fade = 0.0
	if p.reloads != e.start:
		e.detached = true
		var idx := e.index
		if drawn_prev >= DRAWN_MANY:
			idx = int(idx / float(INDEX_SHIFT))
		if not e.dying and (sd.created >= idx or pool_out):   # the new list is up to its index, or the pool ran out
			e.dying = true
	if not e.detached:
		if not sd.bones.is_empty():            # the port's: no fade before its fighter's rig is in (the game always has a pose)
			e.fade = clampf(StageAnim.fpu_add(e.fade, StageAnim.chop(rate * FADE_IN)), 0.0, 1.0)
		e.strength = p.smoke
	else:
		if p.reloads - e.start >= (1 if drawn_prev > DRAWN_FULL else LIFE_RELOADS):
			return false
		if e.dying:
			e.fade = clampf(StageAnim.fpu_add(e.fade, -StageAnim.chop(rate * FADE_OUT)), 0.0, 1.0)
			if e.fade <= 0.0:
				return false
	e.f = StageAnim.chop(e.strength * e.fade)
	rebuild(sd, e.bone)
	var bone: Variant = _bone(sd, e.bone)
	if bone != null:
		_box_step(e, sd, p, bone)
	e.started = true
	return true


func _bone(sd: SideList, b: int) -> Variant:
	return sd.bones[b] if b >= 0 and b < sd.bones.size() else null


## FUN_00266fd0 before it reads its bone, for a bone from 24: resource id 0x4a rebuilds the slot in the preview's array as slot
## 23 turned about its y by 0, -1/90, +1/90 or +1/45 turn (bone & 3: FUN_00100f08, FUN_00101638 (0, a, 0), FUN_00101098 =
## R x slot 23), and Setsuka's emitter on bone 26 copies slot 24 to slot 26.  The port writes the smoke's copy of the slots: the
## game writes the array the preview is drawn with, but no Setsuka body or weapon draws on slot 26 (bone 24, `buki_4`) and no
## select fighter has resource 0x4a (docs/04 2.2.2), so the drawing is the same.
func rebuild(sd: SideList, b: int) -> void:
	if b < REBUILT_FIRST or b >= sd.bones.size():
		return
	if sd.resource == REBUILT_ID:
		var turn := Transform3D(StageAnim.euler(0.0, REBUILT_TURNS[b & 3], 0.0), Vector3.ZERO)
		sd.bones[b] = StageAnim.chop_mul(sd.bones[REBUILT_BASE], turn)
	if sd.resource == SETSUKA and b == SETSUKA_BONES.x:
		sd.bones[b] = sd.bones[SETSUKA_BONES.y]


## The box on the bone (FUN_00266fd0): attached in the preview's states 0 / 1 (trailing in state 1), else the free path.
func _box_step(e: Emitter, sd: SideList, p: SelectPreview, bone: Transform3D) -> void:
	var old_raw := e.raw
	var old := e.scaled.origin
	if not e.detached and p.state <= SelectPreview.State.STAND:
		var raw := bone
		var at := through(raw, e.point)
		var t := 0.0
		if e.started and p.state == SelectPreview.State.STAND:
			e.frames += 1
			e.k = trail_k(e.frames, e.k)
			t = StageAnim.fpu_add(1.0, -e.k)
			at = toward(at, old, t)
		raw.origin = at
		e.raw = rows_toward(raw, old_raw, maxf(t, BLEND_MIN))
	elif p.settled:
		if not sd.mask & (1 << (e.bone & 0x1f)):
			e.hidden = true
		var raw := bone
		var at := through(raw, e.point)
		if old.z < at.z:
			at = toward(at, old, FREE_RISE)
		else:
			e.factor = clampf(StageAnim.fpu_add(e.factor, -FACTOR_STEP), 0.0, 1.0)
			at = toward(at, old, e.factor)
		raw.origin = at
		e.raw = raw
	else:
		return                                 # the preview's +0x52 clear: the detached box stays where it stood
	e.scaled = scale_rows(e.raw, e.box)
	e.matrix = true


# ------------------------------------------------------------------------------------------------------------- the particles

## FUN_00266028: layer `y`'s particles about emitter `e`.
func layer_init(y: Layer, e: Emitter) -> void:
	var n := y.count
	y.colour = e.colours[y.kind]
	y.local.resize(n)                          # packed arrays are values: each resized in place
	y.offset.resize(n)
	y.pos.resize(n)
	y.frame.resize(n)
	y.step.resize(n)
	y.spin.resize(n)
	y.a.resize(n)
	y.alpha.resize(n)
	y.half.resize(n)
	y.turn.resize(n)
	y.flips.resize(n)
	y.visible.resize(n)
	var sy := 2.0
	var sz := 2.0
	if y.mode == 1:
		sz = StageAnim.fpu_add(y.spread, y.spread)
	else:
		sy = StageAnim.fpu_add(y.spread, y.spread)
		if y.mode != 2:
			sz = sy
	var r1 := rng.tt_float()
	var r2 := rng.tt_float()
	var x := y.phase
	var inv := EeMem.f(1.0 / n) if n > 0 else 0.0
	for i in n:
		var rs := rng.pm_float()
		var rj := StageAnim.fpu_add(rng.pm_float(), -0.5)
		var ry := rng.pm_float()
		var rz := rng.pm_float()
		var turn := rng.pm_float()
		var bits := rng.pm_int()
		var sign := rng.pm_int()
		var rsize := rng.tt_float()
		y.local[i] = Vector3(StageAnim.chop(StageAnim.fpu_add(x, -0.5) * 2.0), StageAnim.chop(StageAnim.fpu_add(r1, -0.5) * sy),
				StageAnim.chop(StageAnim.fpu_add(r2, -0.5) * sz))
		y.frame[i] = StageAnim.chop(rng.taus_float() * FRAMES)
		y.step[i] = StageAnim.fpu_add(STEP_BASE, -StageAnim.chop(rs * STEP_RAND))
		y.a[i] = y.colour.a
		x = fposmod(y.phase + inv * (i + 1) + inv * rj * JITTER, 1.0)
		r1 = fposmod(r1 + SPREAD_STEP + ry * SPREAD_RAND, 1.0)
		r2 = fposmod(r2 + SPREAD_STEP + rz * SPREAD_RAND, 1.0)
		y.half[i] = StageAnim.chop(y.size * StageAnim.fpu_add(StageAnim.chop(rsize * SIZE_RAND), 1.0))
		y.turn[i] = turn
		y.flips[i] = (bits >> FLIP_SHIFT) & 3
		y.spin[i] = -SPIN if sign & SPIN_SIGN else SPIN
		y.offset[i] = Vector3.ZERO
		y.pos[i] = Vector3.ZERO
		y.alpha[i] = 0.0
		y.visible[i] = 0
	y.ready = true


## The minimum alpha drawn with `counted` particles drawn so far this frame before a layer of `count` (FUN_002665c8).
static func min_alpha(counted: int, count: int) -> float:
	if counted + count < CROWD + 1:
		return MIN_ALPHA
	return StageAnim.fpu_add(StageAnim.chop((counted - CROWD) * CROWD_STEP), MIN_ALPHA)


## A particle's alpha before the fade for local x `x` (the scroll's last 0.1 to the edges fades it).
static func edge_alpha(x: float, a: float) -> float:
	var ax := absf(x)
	return StageAnim.chop(StageAnim.chop(StageAnim.fpu_add(1.0, -ax) * EDGE_FADE) * a) if ax > EDGE else a


## FUN_00266028's request of layer `y`'s particle array: refused while the pool's free blocks less bytes / 2 KB fall below 41
## (both flags of the P1 preview task set, the 51st refusal ends the layer), else ceil(bytes / 2 KB) blocks taken.  The pool
## frees on every release and compacts (its flag 1, FUN_0020b2b0 -> FUN_0020b400), so its free blocks are one run.
func take(y: Layer) -> bool:
	var bytes := y.count * PARTICLE_BYTES
	if pool_free - (bytes >> 11) < POOL_RESERVE:
		pool_out = true
		pool_out_next = true
		y.tries += 1
		y.dead = y.tries >= POOL_TRIES
		return false
	y.blocks = ceili(bytes / float(POOL_BLOCK))
	pool_free -= y.blocks
	return true


## FUN_00265ff8 (the layer task's end) for every layer of emitter `e`: its blocks back to the pool.
func release(e: Emitter) -> void:
	for y in e.layers:
		pool_free += (y as Layer).blocks
		(y as Layer).blocks = 0


## One frame of FUN_002665c8 for layer `y` of emitter `e` (preview `p`); counts the drawn particles in `drawn`.
func layer_step(y: Layer, e: Emitter, p: SelectPreview) -> void:
	if y.dead:
		return
	if not y.ready:
		if not take(y):
			return
		layer_init(y, e)
	var f := e.f
	var fc := clampf(f, 0.0, 1.0)
	var pull := 0.0
	if StageAnim.fpu_add(1.0, -fc) != 0.0:
		pull = EeMem.f(exp(0.5 * log(StageAnim.fpu_add(1.0, -fc))))
	var drift := p.state >= DRIFT_STATE or e.dying
	var centre := e.scaled.origin
	var least := min_alpha(drawn, y.count)
	var room := drawn < DRAW_MAX
	var allowed := f > 0.0 and room
	var speed := DRIFT if p.settled else DRIFT_CHOOSING
	var fading := fc if y.kind == 2 else f
	y.scale = fading
	var m := e.scaled
	for i in y.count:
		var l := y.local[i]
		var at := m * l
		y.pos[i] = at
		var x := StageAnim.fpu_add(l.x, y.scroll)
		if x >= 1.0:
			x = StageAnim.fpu_add(x, -2.0)
		elif x < -1.0:
			x = StageAnim.fpu_add(x, 2.0)
		y.local[i] = Vector3(x, l.y, l.z)
		var a := clampf(StageAnim.chop(edge_alpha(x, y.a[i]) * fading), 0.0, 1.0)
		y.alpha[i] = a
		var vis := allowed and room and a >= least
		y.visible[i] = 1 if vis else 0
		drawn += 1 if vis else 0
		y.turn[i] = fposmod(y.turn[i] + y.spin[i], 1.0)
		y.frame[i] = fmod(y.frame[i] + y.step[i], FRAMES)
		if not drift:
			y.offset[i] = Vector3.ZERO if f >= 1.0 else (centre - at) * pull
		else:
			y.offset[i] = y.offset[i] + (at - centre).normalized() * speed
		room = drawn < DRAW_MAX


# ------------------------------------------------------------------------------------------------------------- the frame

## The preview task's +0x7c: every bit set but those of the SCREEN_BONES whose position leaves the screen box (FUN_00267d68).
static func screen_mask(bones: Array, camera: Camera3D) -> int:
	var mask := ALL_ON
	if camera == null or bones.size() < SLOTS or not camera.is_inside_tree():
		return mask
	var view := camera.get_viewport().get_visible_rect().size
	for b in SCREEN_BONES:
		var p: Vector3 = (bones[b] as Transform3D).origin
		var s := BoutCamera.gs_screen(camera, p, view)
		if camera.is_position_behind(p) or s.x < SCREEN_MIN.x or s.x > SCREEN_MAX.x or s.y < SCREEN_MIN.y or s.y > SCREEN_MAX.y:
			mask ^= 1 << b
	return mask


## One frame for both sides, after the previews' steps.  `inputs[side]` = {preview: SelectPreview, id (-1: its player object
## is off; from 0xf0, the RANDOM cell, its list is empty), variant, weapon, bones: the preview's 32 slot matrices (world, engine rows as basis columns; [] until the
## port has its rig: the reload's emitters wait, `emitter_step`)}; `camera`: for the off-screen bones.
func step(inputs: Array, camera: Camera3D = null, rate := 1.0) -> void:
	drawn_prev = drawn
	drawn = 0
	pool_out = pool_out_next                   # FUN_00267d68 on the P1 task: +0xa0 = +0xa4, +0xa4 = 0
	pool_out_next = false
	for s in 2:
		var inp: Dictionary = inputs[s]
		var sd: SideList = sides[s]
		var p: SelectPreview = inp.preview
		sd.bones = inp.get("bones", [])
		if int(inp.get("id", -1)) < 0:
			_clear(sd)
			sd.step = -1
			sd.created = DONE
			sd.reloads = p.reloads
			continue
		sd.id = int(inp.id)
		sd.resource = int(inp.get("resource", sd.id))
		sd.hidden = p.hidden
		sd.mask = screen_mask(sd.bones, camera)
		if p.smoke_gone:                       # FUN_00129118: the task's children die
			_clear(sd)
		if p.reloads != sd.reloads:
			sd.reloads = p.reloads
			sd.step = 0
		list_step(sd, p, int(inp.get("variant", 0)), int(inp.get("weapon", 0)))
	for s in 2:
		var sd: SideList = sides[s]
		var alive := []
		for e in sd.emitters:
			if emitter_step(e, sd, inputs[s].preview, rate):
				alive.append(e)
			else:
				release(e)
		sd.emitters = alive
	for kind in UPDATE_ORDER:
		for s in 2:
			var p: SelectPreview = inputs[s].preview
			for e in (sides[s] as SideList).emitters:
				for y in (e as Emitter).layers:
					if (y as Layer).kind == kind:
						layer_step(y, e, p)


## Side `s`'s list of its preview's reload `reloads` is built and every emitter of it stands on its bone at its full strength: the
## cloud the game's flare starts from (its loads take 35 / 45 frames in `smoke_select6.json`, the list's 21 and the fade's 12 fit in).
func gathered(s: int, reloads: int) -> bool:
	var sd: SideList = sides[s]
	return sd.reloads == reloads and sd.step < 0 \
			and sd.emitters.all(func(e: Emitter) -> bool: return e.start != reloads or (e.matrix and e.fade >= 1.0))


func _clear(sd: SideList) -> void:
	for e in sd.emitters:
		release(e)
	sd.emitters.clear()


## One frame of FUN_002677e8 on side `sd`.
func list_step(sd: SideList, p: SelectPreview, variant: int, weapon: int) -> void:
	match sd.step:
		0:
			if sd.id >= Roster.GRID_RANDOM:    # no list: the old emitters fade out
				sd.created = DONE
				sd.step = -1
				return
			sd.records = records(sd.id, variant, weapon)
			sd.created = 0
			sd.step = 1
		1:
			var n := sd.records.size()
			if sd.created < n:
				var r: Dictionary = sd.records[sd.created]
				if int(r.bone) > 0:
					sd.emitters.append(emitter(sd.created, r.bone, r.size, r.offset, p.reloads))
				sd.created += 1
			if sd.created >= n:
				sd.step = 2
		2, 3, 4:
			var x: Array = EXTRAS[sd.step - 2]
			sd.emitters.append(emitter(sd.created, x[0], x[1], x[2], p.reloads))
			sd.created += 1
			sd.step += 1
			if sd.step > 4:
				sd.created = DONE
				sd.step = -1


# ------------------------------------------------------------------------------------------------------------- the draw

## The billboard mesh under `parent`, over the MOYA sheet `moya`.
func bind(parent: Node, moya: Texture2D) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = QuadMesh.new()
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = GsDepth.with_funcs(SHADER)
	mat.shader = sh
	mat.set_shader_parameter("tex", moya)
	mat.set_shader_parameter("grid", GRID)
	mat.set_shader_parameter("z_scale", Vector3(FACTOR[0], FACTOR[1], FACTOR[2]))
	mat.render_priority = RENDER_PRIORITY
	mesh = MultiMeshInstance3D.new()
	mesh.multimesh = mm
	mesh.material_override = mat
	mesh.custom_aabb = AABB(Vector3(-1e4, -1e4, -1e4), Vector3(2e4, 2e4, 2e4))
	parent.add_child(mesh)


## FUN_0010d868's bucket of a particle of layer factor `factor` (+0x38) at the clip w `w`: int(min(1, 0.12 x factor / w) x
## DAT_004e4d34); -1 when it is not drawn (w not above 0.08 in FUN_00110d30, a key factor / w above 12.5).
static func ot_bucket(factor: float, w: float) -> int:
	if not w > NEAR_W:
		return -1
	var key := StageAnim.chop(factor * EeMem.f(1.0 / w))
	if key > KEY_MAX:
		return -1
	return int(StageAnim.chop(minf(StageAnim.chop(key * KEY_SCALE), 1.0) * OT_BUCKETS))


## The draw order of the entries with buckets `buckets` (in the order they are entered; -1: not drawn): the table goes out
## bucket by bucket from 0 (far) and every entry is linked in at its bucket's head, so in one bucket the last entered is first.
static func ot_order(buckets: PackedInt32Array) -> PackedInt32Array:
	var n := buckets.size()
	var keys := PackedInt64Array()
	for j in n:
		if buckets[j] >= 0:
			keys.append((buckets[j] << 32) | (n - 1 - j))
	keys.sort()
	var out := PackedInt32Array()
	out.resize(keys.size())
	for i in keys.size():
		out[i] = n - 1 - int(keys[i] & 0xffffffff)
	return out


## The visible particles into the mesh in the ordering table's order: entered layer by layer as the tasks run (SmokeS, SmokeL,
## SmokeD [L: the draw list's order]), each at its bucket by the view depth from `camera` (without one, all in bucket 0).
func draw(camera: Camera3D = null) -> void:
	if mesh == null:
		return
	var view := Transform3D.IDENTITY
	if camera:                                 # out of the tree (a test's) the camera's own transform
		view = (camera.global_transform if camera.is_inside_tree() else camera.transform).affine_inverse()
	var entries := []
	var buckets := PackedInt32Array()
	for kind in UPDATE_ORDER:
		for sd in sides:
			if (sd as SideList).hidden:
				continue
			for e in (sd as SideList).emitters:
				if (e as Emitter).hidden or not (e as Emitter).matrix:
					continue
				for y in (e as Emitter).layers:
					var ly: Layer = y
					if ly.kind != kind or not ly.ready:
						continue
					for i in ly.count:
						if ly.visible[i]:
							entries.append([ly, i])
							buckets.append(ot_bucket(FACTOR[kind], -(view * (ly.pos[i] + ly.offset[i])).z) if camera else 0)
	_fill(entries, ot_order(buckets))


## The entries `entries[order[j]]` into the instances j: position + offset, the colour with the alpha, the half size x the
## layer's scale, the turn and the code (the frame's cell, its flips, the blend).
func _fill(entries: Array, order: PackedInt32Array) -> void:
	var mm := mesh.multimesh
	var n := order.size()
	if mm.instance_count < n:
		mm.instance_count = maxi(maxi(n, mm.instance_count * 2), 256)
		_buf.resize(mm.instance_count * FLOATS)
	for j in n:
		var entry: Array = entries[order[j]]
		var y: Layer = entry[0]
		var i: int = entry[1]
		var at := y.pos[i] + y.offset[i]
		var h := y.half[i] * y.scale
		var o := j * FLOATS
		_buf[o] = 1.0; _buf[o + 1] = 0.0; _buf[o + 2] = 0.0; _buf[o + 3] = at.x
		_buf[o + 4] = 0.0; _buf[o + 5] = 1.0; _buf[o + 6] = 0.0; _buf[o + 7] = at.y
		_buf[o + 8] = 0.0; _buf[o + 9] = 0.0; _buf[o + 10] = 1.0; _buf[o + 11] = at.z
		_buf[o + 12] = y.colour.r; _buf[o + 13] = y.colour.g; _buf[o + 14] = y.colour.b; _buf[o + 15] = y.alpha[i]
		_buf[o + 16] = h; _buf[o + 17] = h; _buf[o + 18] = y.turn[i]
		_buf[o + 19] = float(int(y.frame[i]) + FLIP_CODE * y.flips[i] + BLEND_CODE * y.kind)
	if n > 0:
		mm.buffer = _buf
	mm.visible_instance_count = n


## The particles drawn last frame (both sides).
func count() -> int:
	return drawn
