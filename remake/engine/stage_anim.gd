class_name StageAnim
extends RefCounted
## Stage node animation: a port of the node streams of the stage model (docs/formats/stage-geometry.md 3.2; A10 addresses,
## identical in B03).  Every frame the transform stream (FUN_00104300) runs the stage animation (FUN_00105ae0) into float /
## vec4 / matrix channels, evaluates the occluder quads (FUN_00107120) and the modifier programs (FUN_00106af8), and stores a
## world matrix and a weight per node.  Before it, the instance motion (FUN_00162cc8, node record kind 5 on 13 stages) runs its
## own records and program on an identity matrix and writes the matrix pair {M, M^-1} that node programs read through pointer
## operands as M^-1 (and before that the kind-3 movers of 3.1 move their target matrices along spline paths): the deck of 0102 / the platform of 0428 stay put in the world and the ships, sea and sky around them
## (the 48 / 160 nodes that read it) move, as seen from a camera on the deck.  The fighters stay in the world frame.  The stage glb (tools/sc3_gltf.py) bakes each draw node at its rest matrix `R`, so the
## node moves by `R^-1 x world`; weight 0 hides it, a fraction fades its blended materials (the alpha of the node colour [L]).
##
## Source: `extras.sc3_stage_anim` of the stage root (a4_parse.stage_anim): the transform tuples, the file matrices by address,
## the modifier programs, the animation records (bytes; their state lives in place, as in the game) and the occluder quads.
## Inputs per frame: dt, the camera (world transform; the engine camera looks along its +z, Godot's along -z) and the target
## points of the occluders (the fighters [L]).  The objects draw their random numbers from the game's generators (GameRng), each
## in its function's order and form (stage-geometry.md 3.1 "Random numbers"); `share` hands over the host's.  Engine matrices
## are row vectors: `engine(A x B)` = `godot(B) * godot(A)`.

const FLAG_FULL := 8                    # instance flag: full weights (records 3 / 8, program op 0xc1)
const FLAG_FADE_OUT := 0x16             # instance flags that make record 0xd fade out
const FLAG_KICK := 0x40000000           # instance flag that kicks off record 0xc (bounce)
const OCC_QUAD := 0x50
const OCC_SCREEN := 1                   # occluder flag: screen test instead of the camera -> target line
const OCC_HEIGHT := 2                   # occluder flag: cap by the targets' height above the plane
const OCC_HALF := 0.5                   # the quad is the unit square |x|, |z| <= 0.5 of its frame
const SMOOTH := 0.049999997             # record 1: smoothing per frame
const BYTE_MIN := 0.007843137           # record 1: 2 / 255
const BYTE_NEG := -0.00039215683        # record 1: weight below 2 / 255 (negative: drawn in section 0 only)
const GRAVITY := 9.799999               # record 0xc
const ROCK_K: Array[float] = [0.01, 0.0009999999, 0.0009999999, 0.0019999999]   # record 9: phase rate factors (p0..p3)
const SKINNED_MESH := "sc3_skinned"     # mesh meta: a skinned node's mesh, rebuilt every frame (`_skin_mesh`)
const SKIN_MARGIN := 0.25               # m of slack around a skinned node's bounds (`skin_unseen`)
const ROCK_C: Array[float] = [0.0029999998, 0.005, 0.0009999999, 0.0009999999]  # record 9: phase drift per frame
const ROCK_LIFT := 0.14999999           # record 9: heave amplitude factor
const PROG_WEIGHT_END := 0x40           # modifier ops 1..0x3f are weight ops
const PROG_WEIGHT_START := 2.0          # the weight a program that starts with one of them starts from
const FPS := 60.0
const PAIR_INVERSE := 0x40              # instance-motion pair: M^-1 after M
const PLAYER_POSE := 7                  # gimmick clip poses: per stored frame and bone slot translation xyz, quaternion xyzw
const PLAYER_SCENE := 1                 # variants (record byte 5): element -1 := record matrix T x M^-1 (1), T x the matrix of
const PLAYER_MOVER := 2                 # a kind-3 mover (2), T x mover x M^-1 (3); played once (4)
const PLAYER_BOTH := 3
const PLAYER_ONCE := 4
const VIEW_COS := 0.82                  # FUN_0016c3f8: the view cone of the gimmick view test
const MOVER_FPS := 59.94                # DAT_00399570 = 1 per frame at 59.94 Hz: the movers step in frames
const MOVER_AXES := 0xf                 # mover flags: translation axes x / y / z (bits 0..2; 7 = all, with w := 1)
const MOVER_ALL := 7
const MOVER_TURN_MASK := 0xf0           # (flags & 0xf0) == 0x80: the matrix faces along the motion
const MOVER_TURN := 0x80
const MOVER_STILL := 9.9999997e-05      # no turn when the position moved less than this (float32 0.0001)
const SPRING_FLOOR := -1000.0           # DAT_004e4afc of the stage's springs (0xc47a0000): none
const BRANCH_LOOP := 0                  # next-path entries: by the loop count, random, fixed (stage-geometry.md 3.1)
const BRANCH_RANDOM := 1
const BRANCH_FIXED := -1

var stream: Array = []
var programs: Array = []
var anims: Array = []                   # [{channels: [floats, vec4s, matrices], rec: PackedByteArray}]
var motions: Array = []                 # [{channels, rec, program, pair}] instance motions (stage-geometry.md 3.2)
## Clip players of the gimmick objects (stage-geometry.md 3.1, type 0): [{array, base, end, buf, variant, rate, frame, clip,
## radius, word, matrix, bones: [[slot, parent]], clips: [{frames, flags, stored, slots, poses: PackedFloat32Array}], done}]
var players: Array = []
var movers: Array = []                  # kind-3 movers in registry order (FUN_00162608)
## Gimmick type 6 projectile groups by byte 5 (FUN_0015fc38 `factrl` + `traj`, stage-geometry.md 3.1): {slots: [{rec, slot (-1 =
## the record's element -1 / 0), state, src, k, path, stuck, wait, b, f, saved}], launchers: [{rec, k, timer, interval}]}
var launch_groups := {}
var waves := {}                         # 0102's cannon splashes (effect type 15 controller + gimmick type 5 records by slot)
var bats: Array = []
var breakables := {}                    # gimmick type 8: {groups: {id: {levels: [[pieces], [], []], rr: [0, 0, 0]}}, solid: [pieces], debris: []}
var marks: Array = []                   # gimmick type 9: [{array, pairs, height, words}]
var walls: StageWalls                   # gimmick types 1..4: the breakable walls (manager DAT_003dd40c), null without records
var springs: Array = []                 # [{array, buffers, slot, count, sim: SwingSystem}]: the stage's springs (3.2 "Springs")
var wind := Vector3.ZERO                # the wind root's at its default point (+0x100), set by the host each frame: the springs'
var flock: Array = []                   # gimmick type 10 animals, newest first (DAT_003dd34c list order)
var fighters: Array = []                # set by the host each frame: [{root: Vector3 (+0x4420), body: Vector3 (+0x4450), id, active,
										#   bones: [4 Transform3D]}], P1 first
var flock_frame := 0                    # DAT_00399590: frame counter (animals decide on alternate frames)                    # gimmick type 12 (FUN_00161688): flight state, baked wing poses, buffer flag
var stage_id := -1                     # DAT_00419c8c: the game's stage id (set by the host; some sounds and the debris' life depend on it)
var stage_layout := 0                  # DAT_00419c90: its layout (set by the host)
var sounds: Array = []                  # [[stage-bank entry, point]]: this step's FUN_0027c460 requests (the host plays and clears them)
var smokes: Array = []                  # [{s, life, p, v, colour}]: this step's FighterFx smokes (the animals'; the host adds the surface,
										#   spawns and clears them)
var sound_slots: Array = []             # StageSound.slots (the bats move slot 3), empty without
var bat_slots := [[0, 0, 0, 0], [0, 0, 0, 0]]   # the bat manager's two pools of 4 sound slots (+0x50 / +0x60, FUN_00161270)
var anim_pair := -1                     # the (0xd) matrix pair {M, M^-1} of the records 2 / 3 / 8 and the occluders, -1 = none
var consts := {}                        # address -> float / vec4 constants of pointer operands
var arrays := {}                        # matrix-array header address -> current-element address (other systems advance it)
var occluders: Array = []               # [{quads: [Transform3D], flags: [int], band: [Vector2], v: PackedFloat32Array}]
var nodes: Array = []                   # [{name, world, weight, section, rest_inv, mesh: GeometryInstance3D, layers, blended, skin}]
var _placed: Array[Transform3D] = []    # the world matrix and fade each node's instance holds (`apply`)
var _faded := PackedFloat32Array()
var mem := {}                           # matrix address -> Transform3D (file matrices, overwritten by (0x11) stores)
var world := {}                         # world-matrix address -> Transform3D
var weights := {}                       # weight-word address -> float
var stepped := false                    # the node records' tasks are made (the first `step`)
var hidden := false                     # the model of the last `step` is not shown yet (its `drawn`): ClipLights wait
var flags := 0
var rng: GameRng                        # the host's generators (`share`), the object's own until then
var warnings := 0
# this frame's channels and view
var ch_f := PackedFloat32Array()
var ch_v: Array[Vector4] = []
var ch_m: Array[Transform3D] = []
var cam_world := Transform3D.IDENTITY  # the camera's world transform
var cam_pos := Vector3.ZERO
var task_eye := Vector3.ZERO           # the eye the gimmicks sum themselves (FUN_00135d60, BoutCameras.weighted_eye: never shaken)
var cam_fwd := Vector3.FORWARD
var cam_up := Vector3.UP
var frustum: Array = []
var targets: Array = []
## The game's screen test (FUN_001086c8 / FUN_00108628) when known: the view matrix and the clip rows vf22..vf24 / vf21; without
## them (the viewer) the screen-test occluders use Godot's frustum planes.
var view := Transform3D.IDENTITY
var clip_rows: Array = []               # [Vector4 vf22, vf23, vf24]
var clip_c := Vector3.ZERO              # vf21
var occ_values := PackedFloat32Array()  # the float table record 1 reads (instance + 0x64), the last evaluated occluders
var rb := PackedByteArray()             # the records being evaluated (packed arrays are copied on assignment: written back)


func _init(extras: Dictionary, seed_value := 0) -> void:
	rng = GameRng.seeded(seed_value)
	stream = extras.get("stream", [])
	programs = extras.get("programs", []).duplicate(true)
	for key in extras.get("mats", {}):
		mem[int(key)] = engine_matrix(extras.mats[key])
	for key in extras.get("arrays", {}):
		arrays[int(key)] = int(extras.arrays[key])
	for key in extras.get("consts", {}):
		consts[int(key)] = (extras.consts[key] as Array).duplicate()
	for key in extras.get("round_weights", {}):    # the gimmick objects' weight words at a round start (3.1)
		if consts.has(int(key)):
			consts[int(key)][0] = float(extras.round_weights[key])
	for mo in extras.get("motions", []):
		rb = Marshalls.base64_to_raw(mo.records)
		_relocate()
		motions.append({"channels": mo.channels, "rec": rb, "program": int(mo.program), "pair": int(mo.pair)})
	for pl in extras.get("players", []):
		var clips := []
		for c in pl.clips:
			clips.append({"frames": int(c.frames), "flags": int(c.flags), "stored": int(c.stored), "slots": int(c.slots),
				"poses": Marshalls.base64_to_raw(c.poses).to_float32_array()})
		players.append({"array": int(pl.array), "base": int(pl.base), "end": int(pl.end), "buf": 0, "variant": int(pl.variant),
			"mover": int(pl.get("mover", 0)), "rate": float(pl.rate), "frame": float(pl.frame0), "clip": 0, "radius": float(pl.radius), "word": int(pl.weight_word),
			"matrix": engine_matrix(pl.matrix), "bones": pl.bones, "clips": clips, "done": false,
			"switched": bool(pl.get("switched", false)), "on": false, "lighted": bool(pl.get("lighted", false))})
	for mv in extras.get("movers", []):
		var paths := []
		for p in mv.paths:
			paths.append({"first": int(p.first), "segments": int(p.segments), "speed": float(p.speed), "words": p.words,
				"branches": p.branches, "points": _vec3s(p.points), "chords": _vec3s(p.chords), "curves": _vec3s(p.curves),
				"rates": _ws(p.points)})
		movers.append({"id": int(mv.id), "flags": int(mv.flags), "speed": float(mv.speed), "target": int(mv.target),
			"start": int(mv.start), "paths": paths, "path": 0, "seg": 0, "t": 0.0, "loops": 0, "prev": Vector3.ZERO})
	for mv in movers:                   # stage load: FUN_00162608 -> FUN_00162358 with the start path
		_start_mover(mv, int(mv.start))
	_init_launchers(extras.get("launchers", []))
	_init_bats(extras.get("bats", []))
	_init_flock(extras.get("flock", []))
	marks = extras.get("marks", [])
	_init_breakables(extras.get("breakables", []))
	if not extras.get("walls", []).is_empty():
		walls = StageWalls.new(self, extras.walls)
	if extras.get("waves") is Dictionary:
		_init_waves(extras.waves)
	for sp in extras.get("springs", []):            # FUN_00149320: built and stood at their rest at the stage's load
		var sim := SwingSystem.new(sp)
		sim.stage = true
		springs.append({"array": int(sp.array), "buffers": sp.buffers, "slot": 0, "count": int(sp.count), "sim": sim})
		_run_springs(springs.back())
	for a in extras.get("anims", []):
		rb = Marshalls.base64_to_raw(a.records)
		_relocate()
		anims.append({"channels": a.channels, "rec": rb})
	for o in extras.get("occluders", []):
		var raw := Marshalls.base64_to_raw(o.quads)
		var occ := {"quads": [], "flags": [], "band": [], "ride": []}
		var v := PackedFloat32Array()
		for i in int(o.n):
			var q := i * OCC_QUAD
			var m := []
			for k in 16:
				m.append(raw.decode_float(q + 4 * k))
			occ.quads.append(engine_matrix(m))
			occ.flags.append(raw[q + 0x40])
			occ.ride.append(raw[q + 0x41])
			occ.band.append(Vector2(raw.decode_float(q + 0x44), raw.decode_float(q + 0x48)))
			v.append(-1.0)
		occ.v = v
		occluders.append(occ)
	for n in extras.get("nodes", []):
		var skin = null
		if n.has("skin"):
			var surfaces := []
			for sf in n.skin.surfaces:
				surfaces.append({"counts": Marshalls.base64_to_raw(sf.counts), "slots": Marshalls.base64_to_raw(sf.slots),
					"infl": _influences(Marshalls.base64_to_raw(sf.infl)),
					"uv": Marshalls.base64_to_raw(sf.uv).to_float32_array(), "col": Marshalls.base64_to_raw(sf.col).to_float32_array(),
					"uv2": _dropped(Marshalls.base64_to_raw(sf.uv2).to_float32_array()),
					"nrm": Marshalls.base64_to_raw(sf.get("nrm", "")).to_vector3_array(),     # only where a draw reads it
					"env": bool(sf.get("env", false)),
					"tris": Marshalls.base64_to_raw(sf.tris).to_int32_array()})
			skin = {"array": int(n.skin.array), "palette": n.skin.palette, "surfaces": surfaces, "parts": [], "arrays": [],
				"materials": []}
		nodes.append({"name": n.name, "world": int(n.world), "weight": int(n.weight) if n.weight != null else -1,
			"section": int(n.get("section", 0)), "rest_inv": engine_matrix(n.rest).affine_inverse(), "mesh": null, "layers": [],
			"blended": false, "skin": skin})


## The host's generators (the bout's or the flow's GameRng: the game's one state of each) in place of the object's own;
## the walls draw through this object's.
func share(shared: GameRng) -> void:
	rng = shared


## The modifier op 0xc0 (FUN_00106af8, the billboard): the rows 0..2 of a node at `at` seen from `eye`, whose up is `up` (the
## view matrix's column 1, the camera's y): z = normalize(eye - at), x = normalize(up x z), y = normalize(z x x), all of unit
## length (the node's rotation and scale dropped).  The fighters' and weapons' billboard nodes run it on the GPU
## (FighterLight.BILLBOARD_GLSL, the same rows), the stages' here (`_run_program`).
static func billboard_basis(at: Vector3, eye: Vector3, up: Vector3) -> Basis:
	var z := (eye - at).normalized()
	var x := up.cross(z).normalized()
	return Basis(x, z.cross(x).normalized(), z)


## Row-vector 4x4 (16 floats, translation in row 3) -> Transform3D (basis columns = rows).
static func engine_matrix(m: Array) -> Transform3D:
	return Transform3D(Basis(Vector3(m[0], m[1], m[2]), Vector3(m[4], m[5], m[6]), Vector3(m[8], m[9], m[10])),
		Vector3(m[12], m[13], m[14]))


## The record state is float32 in the game; timers are rounded like it before they are compared (a reset or a ramp
## boundary one frame off flips a weight between 0 and dt / fade, and a weight of 0 skips the node's matrix ops).
static func f32(x: float) -> float:
	return PackedFloat32Array([x])[0]


const MIN_NORMAL := 1.1754943508222875e-38   # 2^-126: the EE has no denormals, a smaller result is a signed zero
const TWO_32 := 4294967296.0
const FLOAT_TOP := TWO_32 * TWO_32 * TWO_32 * TWO_32               # 2^128 (products: the parser rounds long literals)
const FLOAT_MOST := 16777215.0 * TWO_32 * TWO_32 * TWO_32 * 256.0  # the largest float32


static var _word: PackedByteArray = PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0])      # chop's double, fpu_add's two floats

## The EE's FPU and VU0 round toward zero (stage-geometry.md 3.1, the movers): `x` is the exact result of an operation on
## float32 values, or the double nearest to it with `err` = exact - x; -> the float32 next to it toward zero (the double's low 29
## mantissa bits go).
static func chop(x: float, err := 0.0) -> float:
	if absf(x) < MIN_NORMAL:
		return x * 0.0
	if absf(x) >= FLOAT_TOP:
		return x if is_nan(x) else signf(x) * FLOAT_MOST
	_word.encode_double(0, x)
	_word.encode_u32(0, _word.decode_u32(0) & 0xe0000000)
	var f := _word.decode_double(0)
	if f == x and err != 0.0 and (err > 0.0) != (x > 0.0):
		var b := PackedFloat32Array([f]).to_byte_array()
		b.encode_u32(0, b.decode_u32(0) - 1)
		return b.decode_float(0)
	return f


## a + b of two float32 values rounded toward zero (the rest of the double sum, where there is one, by Knuth's two-sum).
static func chop_add(a: float, b: float) -> float:
	var s := a + b
	if s - a == b and s - b == a:
		return chop(s)
	var v := s - a
	return chop(s, (a - (s - v)) + (b - v))


## a + b on the EE's FPU (add.s / sub.s) as PCSX2 runs it (FPU_ADD_SUB, FPU_CORRECT_ADD_SUB): the operand with the smaller
## exponent keeps only its mantissa bits from (difference - 1) up (only its sign from a difference of 25), then the sum rounds
## toward zero.  It equals chop_add but where the dropped bits matter: a difference keeps the larger magnitude (the select
## preview's smoke 2.0833323 - 0.0952381 = 1.98809421, not chop_add's 1.98809409: smoke_select5.json, docs/04 2.2.2).
## Every sum of the FPU goes through fpu_add (the life rate and update, the Legend levels and EXP change, the AI's and the
## effects', the movers' t), those of its accumulator too (madda.s / madd.s: the floor's height, docs/06 8.0 "Its arithmetic"); VU0's
## (vadd / vmadd: no such step) through chop_add (the movers' splines FUN_001036a8, their d FUN_00102e18, the matrices).
static func fpu_add(a: float, b: float) -> float:
	_word.encode_float(0, a)                                   # many callers hand on a double (a constant, a product not cut yet)
	_word.encode_float(4, b)
	var x := _word.decode_u32(0)
	var y := _word.decode_u32(4)
	if (x ^ y) & 0x80000000 == 0:                            # no difference: the dropped bits lie below the sum's
		return chop_add(_word.decode_float(0), _word.decode_float(4))
	var d := ((x >> 23) & 0xff) - ((y >> 23) & 0xff)
	if d >= 25:
		return _word.decode_float(0)
	if d <= -25:
		return _word.decode_float(4)
	if d > 1:
		_word.encode_u32(4, y & (0xffffffff << (d - 1)))
	elif d < -1:
		_word.encode_u32(0, x & (0xffffffff << (-d - 1)))
	return chop(float(_word.decode_float(0)) + _word.decode_float(4))


## a . b through the FPU's accumulator (mula.s x, madda.s y, madd.s z).
static func fpu_dot(a: Vector3, b: Vector3) -> float:
	return fpu_add(fpu_add(chop(a.x * b.x), chop(a.y * b.y)), chop(a.z * b.z))


static func _chop_add3(a: Vector3, b: Vector3) -> Vector3:
	return Vector3(chop_add(a.x, b.x), chop_add(a.y, b.y), chop_add(a.z, b.z))


static func _chop_sub3(a: Vector3, b: Vector3) -> Vector3:
	return Vector3(chop_add(a.x, -b.x), chop_add(a.y, -b.y), chop_add(a.z, -b.z))


const BELOW := 1.0 - 1.0 / 16777216.0          # x BELOW, rounded to a float32: the float32 next to one toward zero


## The products x, y, z of float32 pairs (exact doubles) cut to float32, as chop does (no product below 2^-126 here).
static func _cut3(x: float, y: float, z: float) -> Vector3:
	var v := Vector3(x, y, z)                                  # to the nearest
	if absf(v.x) > absf(x):
		v.x *= BELOW
	if absf(v.y) > absf(y):
		v.y *= BELOW
	if absf(v.z) > absf(z):
		v.z *= BELOW
	return v


## _chop_add3 at a third of its time: chop_add only where the double sum is a float32 but not the exact sum.
static func _sum3(a: Vector3, b: Vector3) -> Vector3:
	var x := a.x + b.x
	var y := a.y + b.y
	var z := a.z + b.z
	var v := Vector3(x, y, z)
	if v.x != x:
		if absf(v.x) > absf(x):
			v.x *= BELOW
	elif x - a.x != b.x or x - b.x != a.x:
		v.x = chop_add(a.x, b.x)
	if v.y != y:
		if absf(v.y) > absf(y):
			v.y *= BELOW
	elif y - a.y != b.y or y - b.y != a.y:
		v.y = chop_add(a.y, b.y)
	if v.z != z:
		if absf(v.z) > absf(z):
			v.z *= BELOW
	elif z - a.z != b.z or z - b.z != a.z:
		v.z = chop_add(a.z, b.z)
	return v


## FUN_00102f28 (vmulax / vmadday / vmaddaz / vmaddw): the point p through the engine rows of t: ((r0 x + r1 y) + r2 z) + r3.
static func vu_point(t: Transform3D, p: Vector3) -> Vector3:
	return _sum3(vu_turn(t.basis, p), t.origin)


## FUN_00102f60: the same without the translation.
static func vu_turn(b: Basis, p: Vector3) -> Vector3:
	var r := b.x
	var s := b.y
	var u := b.z
	return _sum3(_sum3(_cut3(r.x * p.x, r.y * p.x, r.z * p.x), _cut3(s.x * p.y, s.y * p.y, s.z * p.y)), _cut3(u.x * p.z, u.y * p.z, u.z * p.z))


## FUN_00100ff0: the inverse of a rotation and translation (the rows' transpose, -((r.x t.x + r.y t.y) + r.z t.z)).
static func vu_inverse(t: Transform3D) -> Transform3D:
	var o := t.origin
	return Transform3D(t.basis.transposed(), -vu_turn(t.basis.transposed(), o))


static func _chop_scale3(a: Vector3, k: float) -> Vector3:
	return Vector3(chop(a.x * k), chop(a.y * k), chop(a.z * k))


## FUN_00102e90 (vopmula / vopmsub): a x b, each product and the difference rounded.
static func _chop_cross(a: Vector3, b: Vector3) -> Vector3:
	return _chop_sub3(Vector3(chop(a.y * b.z), chop(a.z * b.x), chop(a.x * b.y)),
		Vector3(chop(a.z * b.y), chop(a.x * b.z), chop(a.y * b.x)))


## FUN_00101098 (vmulax / vmadday / vmaddaz / vmaddw): the Godot product a * b (engine rows: b x a) rounded toward zero; row i
## of the result = ((a0 b_ix + a1 b_iy) + a2 b_iz) + a3 b_iw with the affine w column (0, 0, 0, 1) of b.
static func chop_mul(a: Transform3D, b: Transform3D) -> Transform3D:
	var ra := [a.basis.x, a.basis.y, a.basis.z]
	var rb := [b.basis.x, b.basis.y, b.basis.z, b.origin]
	var out := []
	for i in 4:
		var r: Vector3 = rb[i]
		var acc := _chop_add3(_chop_add3(_chop_scale3(ra[0], r.x), _chop_scale3(ra[1], r.y)), _chop_scale3(ra[2], r.z))
		out.append(_chop_add3(acc, a.origin) if i == 3 else acc)
	return Transform3D(Basis(out[0], out[1], out[2]), out[3])


## FUN_00103000: a x rsqrt.s(1, |a|^2).
static func _chop_normalized(a: Vector3) -> Vector3:
	return _chop_scale3(a, chop(1.0 / chop(sqrt(fpu_dot(a, a)))))


## FUN_001009b8: sine of an angle in turns.
static func sin_t(x: float) -> float:
	return sin(x * TAU)


## The steps of the animation records the fighters' and weapons' models share with the stages (FUN_00105ae0; FighterRig.step_model,
## FighterLight.step_flicker): record 4's angle (turns) after `dt`, record 6's value at its time `t` and its time after `dt`.
static func spin_angle(angle: float, speed: float, dt: float) -> float:
	return fmod(f32(angle + f32(speed * dt)), 1.0)


static func flicker(a: float, b: float, t: float) -> float:
	return maxf(0.0, a * sin_t(t * 10.0) + 1.0 + b * sin_t(t))


static func flicker_time(t: float, dt: float) -> float:
	return fmod(f32(t + dt), 1.0)


## FUN_00101638: Euler angles in turns -> rotation Rz(z) Ry(y) Rx(x) (formats/model.md 5.1).
static func euler(x: float, y: float, z: float) -> Basis:
	return Basis(Vector3.BACK, z * TAU) * Basis(Vector3.UP, y * TAU) * Basis(Vector3.RIGHT, x * TAU)


## FUN_001012b0: rotation about y by an angle in turns.
static func rot_y(a: float) -> Basis:
	return Basis(Vector3.UP, a * TAU)


## Load-time part of FUN_00149fc0: record 9 draws its phase rates unless byte 2 is set.
func _relocate() -> void:
	var q := 0
	while q < rb.size() and rb[q] != 0:
		if rb[q] == 9 and rb[q + 2] == 0:
			for k in 4:
				rb.encode_float(q + 0xc + 4 * k, rng.libc_float())
		q = _next_record(rb, q)


static func _next_record(rec: PackedByteArray, q: int) -> int:
	const SIZE := {1: 0x10, 2: 0x20, 3: 0x20, 4: 0x10, 5: 0x10, 6: 0x20, 7: 0x50, 9: 0x50, 10: 0x40, 0xb: 0x30, 0xc: 0x20,
		0xd: 0x10, 0xe: 0x10, 0xf: 0x10, 0x10: 0x10, 0x11: 0x20, 0x12: 0x30}
	if rec[q] == 8:
		return q + 0x10 + 0x40 * maxi(1, rec[q + 4])
	return q + SIZE.get(rec[q], rec.size())


## Resolve the glb nodes of the draw nodes under the stage root (`node_NNNN`).
## The scene's instance motion M^-1 (DAT_00398a08 + 0x414; identity when the stage has none).
## The instance motion M (the pair's first matrix; DAT_00398a08 + 0x414 [L]), identity without.
func scene_motion() -> Transform3D:
	return mem.get(int(motions[0].pair), Transform3D.IDENTITY) if not motions.is_empty() else Transform3D.IDENTITY


func scene_inverse() -> Transform3D:
	return mem.get(int(motions[0].pair) + PAIR_INVERSE, Transform3D.IDENTITY) if not motions.is_empty() else Transform3D.IDENTITY


## Tie the nodes to their instances under `stage_root` by name, each with its blended layers (DrawLayers: the instances
## BoutViewer.order_stage_nodes split off, which take the node's fade).
func bind(stage_root: Node) -> void:
	for n in nodes:
		var mi := stage_root.find_child(n.name, false, false) as GeometryInstance3D
		n.mesh = mi
		n.layers = mi.get_children().filter(func(c: Node) -> bool: return c is MeshInstance3D and c.has_meta(DrawLayers.META)) \
				if mi else []
		for part: Variant in [mi] + n.layers:
			var mesh_i := part as MeshInstance3D
			if mesh_i == null or mesh_i.mesh == null:
				continue
			for s in mesh_i.mesh.get_surface_count():
				var mat := mesh_i.mesh.surface_get_material(s) as BaseMaterial3D
				if mat and mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
					n.blended = true
		if n.skin != null and mi is MeshInstance3D and (mi as MeshInstance3D).mesh:
			_bind_skin(n, mi as MeshInstance3D)


## A skinned node keeps its imported meshes (baked at the file pose) for the rest view and draws meshes built from the extras
## (the importer reorders vertices) with the imported surfaces' materials, their vertices rebuilt every frame: one `part` per
## instance, the node's own with the surfaces DrawLayers left it and each of its layers with the one it took
## (DrawLayers.SURFACE_META; a node not split draws them all).
func _bind_skin(n: Dictionary, mesh_i: MeshInstance3D) -> void:
	var sk: Dictionary = n.skin
	var layers := []
	var taken := {}
	for layer: MeshInstance3D in n.layers:
		if layer.has_meta(DrawLayers.SURFACE_META):
			var s := int(layer.get_meta(DrawLayers.SURFACE_META))
			layers.append({mi = layer, surfaces = PackedInt32Array([s])})
			taken[s] = true
	var own := PackedInt32Array()
	for s in sk.surfaces.size():
		if not taken.has(s):
			own.append(s)
	var parts := [{mi = mesh_i, surfaces = own}] + layers
	for p: Dictionary in parts:
		var src: Mesh = (p.mi as MeshInstance3D).mesh
		var count := src.get_surface_count() if src else -1
		if count != (p.surfaces as PackedInt32Array).size() or Array(p.surfaces).any(func(s: int) -> bool: return s >= sk.surfaces.size()):
			push_warning("%s: %s holds %d surfaces, %d of the %d skinned" % [n.name, (p.mi as Node).name, count,
					(p.surfaces as PackedInt32Array).size(), sk.surfaces.size()])
			n.skin = null
			return
	sk.arrays.resize(sk.surfaces.size())
	sk.materials.resize(sk.surfaces.size())
	for p: Dictionary in parts:
		p.src = (p.mi as MeshInstance3D).mesh
		p.mesh = ArrayMesh.new()
		(p.mesh as ArrayMesh).set_meta(SKINNED_MESH, true)
		for j in (p.surfaces as PackedInt32Array).size():
			_skin_arrays(sk, p.surfaces[j], (p.src as Mesh).surface_get_material(j))
	sk.parts = parts
	sk.reach = _reaches(sk)


## How far the vertices of the skinned node `sk` can lie from the bones of its palette: {palette index: the largest |p_i| / w_i}.
static func _reaches(sk: Dictionary) -> Dictionary:
	var out := {}
	for sf in sk.surfaces:
		var slots: PackedByteArray = sf.slots
		var w: PackedFloat32Array = sf.infl.w
		var p: PackedVector3Array = sf.infl.p
		for j in slots.size():
			out[slots[j]] = maxf(out.get(slots[j], 0.0), p[j].length() / w[j] if w[j] > 0.0 else INF)
	return out


## Whether no vertex of the skinned node `i` can be in the view: a vertex, the weighted mean of its influences' points, lies in
## the hull of the balls of radius `_reaches` about the bones, so a plane of the frustum (`frustum`, their normals outward) with
## every ball before it hides them all.  False without a frustum.
func skin_unseen(i: int) -> bool:
	if frustum.is_empty():
		return false
	var sk: Dictionary = nodes[i].skin
	var cur := int(arrays.get(sk.array, 0))
	var at := PackedVector3Array()
	var radius := PackedFloat32Array()
	for k: int in sk.reach:
		var m: Transform3D = mem.get(cur + 0x40 * int(sk.palette[k]), Transform3D.IDENTITY)
		at.append(m.origin)
		radius.append(sk.reach[k] * sqrt(maxf(m.basis.x.length_squared(), maxf(m.basis.y.length_squared(), m.basis.z.length_squared()))) + SKIN_MARGIN)
	for pl: Plane in frustum:
		var before := true
		for k in at.size():
			if pl.distance_to(at[k]) <= radius[k]:
				before = false
				break
		if before:
			return true
	return false


## A skinned surface's influences {w: weights, p: their points x w} of the extras' rows (w, x, y, z).
static func _influences(raw: PackedByteArray) -> Dictionary:
	var f := raw.to_float32_array()
	var w := PackedFloat32Array()
	var p := PackedVector3Array()
	for o in range(0, f.size(), 4):
		w.append(f[o])
		p.append(Vector3(f[o + 1], f[o + 2], f[o + 3]))
	return {"w": w, "p": p}


## A skinned surface's UV2 pairs with the flag of the draws the EE does not cut at the frame's limits (GsDepth.CORNER_GLSL): op 5's.
static func _dropped(uv2: PackedFloat32Array) -> PackedFloat32Array:
	for i in range(1, uv2.size(), 2):
		uv2[i] = maxf(uv2[i], GsDepth.DROPPED)
	return uv2


## Skinned surface `s`'s arrays but the positions and normals, from the extras, and its imported material.  The triangles turn
## as Godot's importer turns the glb's (glTF's front is counter-clockwise, Godot's clockwise): StageShade drops the back faces of
## the draws whose micro-program culls them.
static func _skin_arrays(sk: Dictionary, s: int, material: Material) -> void:
	var sf: Dictionary = sk.surfaces[s]
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var col := PackedColorArray()
	var f: PackedFloat32Array = sf.uv
	var f2: PackedFloat32Array = sf.uv2
	var c: PackedFloat32Array = sf.col
	for v in (sf.counts as PackedByteArray).size():
		uv.append(Vector2(f[2 * v], f[2 * v + 1]))
		uv2.append(Vector2(f2[2 * v], f2[2 * v + 1]))
		col.append(Color(c[4 * v], c[4 * v + 1], c[4 * v + 2], c[4 * v + 3]))
	var tris: PackedInt32Array = (sf.tris as PackedInt32Array).duplicate()
	for t in range(0, tris.size(), 3):
		tris[t] = sf.tris[t + 2]
		tris[t + 2] = sf.tris[t]
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_TEX_UV2] = uv2
	arr[Mesh.ARRAY_COLOR] = col
	arr[Mesh.ARRAY_INDEX] = tris
	sk.arrays[s] = arr
	sk.materials[s] = material


## One frame: dt in seconds, the camera's world transform, its frustum planes (Camera3D.get_frustum, for the screen-test
## occluders) and the occluder target points.  The node records' tasks run first; the transform stream (FUN_00104300, run by
## the model's draw FUN_00103cd8) only when the model is `drawn`: a battle load makes the tasks at its stage load's case 3 and
## draws the model from the frame the stage is shown (STG_MDL +0x69), 6 frames later (stage-geometry.md 3.1 "Every scene").
## `eye` = `task_eye`, the camera's own without a game camera's.
func step(dt: float, camera: Transform3D, view_frustum: Array = [], target_points: Array = [], drawn := true, eye := Vector3.INF) -> void:
	stepped = true
	hidden = not drawn
	cam_world = camera
	cam_pos = camera.origin
	task_eye = eye if eye.is_finite() else cam_pos
	cam_fwd = -camera.basis.z.normalized()
	cam_up = camera.basis.y.normalized()
	frustum = view_frustum
	targets = target_points
	for mv in movers:                   # task order: the movers (priority -0x7d01), the instance motion (-0x7d00), the gimmicks (0)
		_run_mover(mv, dt * MOVER_FPS)
	anim_pair = -1                      # FUN_00162cc8 runs its records without a pair; FUN_00104300 starts without one
	for mo in motions:                  # FUN_00162cc8
		_run_anim(mo, dt)
		var r := _run_program(mo.program, 1.0, Transform3D.IDENTITY, true)
		mem[mo.pair] = r[1]
		mem[mo.pair + PAIR_INVERSE] = (r[1] as Transform3D).affine_inverse()
	for pl in players:                  # gimmick tasks (FUN_0016c2a0 ..), then their view test (FUN_0016c3f8)
		if not pl.switched or pl.on:    # type 16 (FUN_0028ada8): only while switched on
			_run_player(pl, dt)
		if pl.radius > 0.0:
			consts[pl.word] = [_view_weight(pl)]
	var seen := Transform3D(camera.basis, task_eye)       # what looks along the drawn view from the tasks' eye
	_run_launchers(dt, camera)
	if not bats.is_empty() and bat_slots[1][0] == 0 and sound_slots.size() > BAT_SLOT:
		sound_slots[BAT_SLOT] = BAT_PARK        # FUN_00161208 (the manager before its bats [L])
	for bt in bats:
		_run_bat(bt, dt, camera)
	if not waves.is_empty():
		_run_waves(dt, seen)
	for mk in marks:
		_run_marks(mk)
	if not breakables.is_empty():
		_run_debris(dt, seen)
	if walls:
		walls.step(dt)
	flock_frame += 1
	for an in flock:
		_run_animal(an, camera)
	if drawn:
		_run_stream(dt)


## FUN_00104300 on the stage model's transform stream: weights, node matrices, animation records, programs and occluders.
func _run_stream(dt: float) -> void:
	var cur := Transform3D.IDENTITY
	var weight := 1.0
	for e in stream:
		match int(e[0]):            # match tests its branches in turn: the commonest tuples first (every drawn node's)
			10:
				weights[int(e[1])] = weight
			6:
				world[int(e[1])] = cur
			1:
				weight = 1.0
			19:
				var r := _run_program(int(e[2]), weight, cur, int(e[1]) != 0)
				weight = r[0]
				cur = r[1]
			3:
				cur = mem.get(int(e[1]), Transform3D.IDENTITY)
			12:
				cur = mem.get(_element(e), Transform3D.IDENTITY)
			17:
				mem[_element(e)] = cur
			4:
				cur = Transform3D.IDENTITY
			13:
				anim_pair = int(e[1])
			18:
				_run_anim(anims[int(e[1])], dt)
			2:
				_run_occluders(occluders[int(e[1])])
			15:                     # FUN_00104300 0xf: the array's next buffer, whose springs hold their matrices of the last turn
				if dt != 0.0:
					var sp: Dictionary = springs[int(e[1])]
					sp.slot = (int(sp.slot) + 1) % (sp.buffers as Array).size()
					arrays[sp.array] = int(sp.buffers[sp.slot])
			11:                     # 0xb, after the stores of the springs' parents
				if dt != 0.0:
					_run_springs(springs[int(e[1])])


## FUN_001d0958 on a spring set: the fighters' solver (SwingSystem) over the array's current buffer, element i = bone i, in the
## wind root's own wind, without a floor and without the centrifugal term (DAT_0055b714 = 0).
func _run_springs(sp: Dictionary) -> void:
	var cur := int(arrays[sp.array])
	var mats := []
	for i in int(sp.count):
		mats.append(mem[cur + 0x40 * i])
	var sim: SwingSystem = sp.sim
	sim.step(mats, wind, SPRING_FLOOR)
	for s: SwingSystem.Spring in sim.springs:
		mem[cur + 0x40 * s.bone] = mats[s.bone]


# ------------------------------------------------------------------------------------------------ FUN_0016c2a0
## One frame of a clip player: flip the array to its other buffer, rebuild element -1 (variants 1 / 3), wrap the frame at the
## clip end (stepping to the next clip), sample the clip into the buffer and advance the frame.  Variant 4 holds the last frame
## and stops (FUN_0016cbf0 ends its task).
func _run_player(pl: Dictionary, dt: float) -> void:
	var variant := 0 if pl.switched else int(pl.variant)    # type 16 runs the plain player FUN_0016c2a0; byte 5 is its id
	if pl.done:
		return
	pl.buf ^= 1
	var cur: int = pl.end if pl.buf else pl.base
	arrays[pl.array] = cur
	var base: Transform3D = pl.matrix
	if variant in [PLAYER_MOVER, PLAYER_BOTH]:     # FUN_0016c870 / 0016ca20: T x the mover's matrix (FUN_00162490)
		var target := _mover_target(int(pl.mover))
		if target >= 0:
			base = chop_mul(mem[target], base)
			if variant == PLAYER_MOVER:
				mem[cur - 0x40] = base
	if variant in [PLAYER_SCENE, PLAYER_BOTH] and not motions.is_empty():     # FUN_0016c670: x M^-1 of the scene
		mem[cur - 0x40] = chop_mul(mem[int(motions[0].pair) + PAIR_INVERSE], base)
	var c: Dictionary = pl.clips[pl.clip]
	var last := float(int(c.frames) - 1)
	if pl.frame >= last:
		if variant == PLAYER_ONCE:
			pl.frame = last
			pl.done = true
		else:
			while pl.frame >= last:
				pl.frame = f32(pl.frame - float(int((pl.clips[pl.clip] as Dictionary).frames) - 1))
			pl.clip = (pl.clip + 1) % pl.clips.size()
			c = pl.clips[pl.clip]
	_sample(c, pl.frame, cur, pl.bones)
	pl.frame = f32(pl.frame + f32(pl.rate * dt))


# ------------------------------------------------------------------------------------------------ FUN_00162718
## FUN_00162358: (re)start a mover on path `path`: segment `first`, t = 0, every path's weight words 0, then one step of a
## whole frame.
func _start_mover(mv: Dictionary, path: int) -> void:
	mv.path = path
	mv.seg = int(mv.paths[path].first)
	mv.t = 0.0
	mv.loops = 0
	for p in mv.paths:
		_set_words(p, 0.0)
	_run_mover(mv, 1.0)


## One step of a kind-3 mover: the target matrix := the spline position at (segment, t) (all axes or some, flags & 0xf) and,
## under flag 0x80, rows 0..2 := the frame (up x d, d x (up x d), d), d = previous position - new one; then t advances by
## speed x path speed x the segment's point rate (w) x frames.  Past the path's last segment the next path comes from its
## entries (loop count / random / fixed); the path's weight words are 1 while it runs and 0 once it is left.
func _run_mover(mv: Dictionary, frames: float) -> void:
	var p: Dictionary = mv.paths[mv.path]
	var s: int = mv.seg
	var pos := _spline(p, s, mv.t)
	var m: Transform3D = mem.get(int(mv.target), Transform3D.IDENTITY)
	var fl: int = mv.flags
	if (fl & MOVER_AXES) == MOVER_ALL:
		m.origin = pos
	else:
		for k in 3:
			if fl & (1 << k):
				m.origin[k] = pos[k]
	if (fl & MOVER_TURN_MASK) == MOVER_TURN:
		var d := _chop_sub3(mv.prev, pos)
		if chop(sqrt(fpu_dot(d, d))) > MOVER_STILL:            # FUN_001030b0
			var x := _chop_cross(Vector3.UP, d)
			m.basis = Basis(_chop_normalized(x), _chop_normalized(_chop_cross(d, x)), _chop_normalized(d))   # rows x, y, z
	mem[int(mv.target)] = m
	mv.prev = pos
	# the step x DAT_003dcfb0 (1.0: its setter, motion-script command 0xfba, is issued by no script)
	var t := fpu_add(mv.t, chop(chop(chop(mv.speed * p.speed) * p.rates[s]) * f32(frames)))   # add.s / sub.s (FUN_00162718)
	if t >= 1.0:
		t = fpu_add(t, -1.0)
		mv.seg = s + 1
		if mv.seg >= int(p.segments):
			var nxt := _next_path(mv, p)
			_set_words(p, 0.0)
			mv.path = nxt
			mv.seg = int(mv.paths[nxt].first)
			if nxt == int(mv.start):
				mv.loops += 1
	mv.t = t
	_set_words(mv.paths[mv.path], 1.0)


## FUN_001036a8: the cubic of segment i through points i, i + 1 (chord i + 1 = point i + 1 - point i, curves = the natural
## spline's second-derivative terms), one VU0 operation per step in the engine's order, each rounded toward zero.
static func _spline(p: Dictionary, i: int, t: float) -> Vector3:
	var b0: Vector3 = p.curves[i]
	var b1: Vector3 = p.curves[i + 1]
	var r := _chop_scale3(_chop_sub3(b1, b0), t)
	r = _chop_scale3(_chop_add3(r, _chop_scale3(b0, 3.0)), t)
	r = _chop_sub3(_chop_sub3(_chop_add3(r, p.chords[i + 1]), _chop_scale3(b0, 2.0)), b1)
	return _chop_add3(_chop_scale3(r, t), p.points[i])


func _next_path(mv: Dictionary, p: Dictionary) -> int:
	for b in p.branches:
		var to: Array = b.paths
		match int(b.kind):
			BRANCH_LOOP:
				return int(to[int(mv.loops) % to.size()])
			BRANCH_RANDOM:
				return int(to[rng.rand() % to.size()])
			BRANCH_FIXED:
				return int(to[0])
	return int(mv.path)                 # the game reads a null path here; no stage has one


func _set_words(p: Dictionary, v: float) -> void:
	for w in p.words:                   # the words node programs read (0074, 0310); the others have no reader here
		if consts.has(int(w)):
			consts[int(w)][0] = v


## FUN_00162490: the target matrix of the first registered mover with this id, -1 if none.
func _mover_target(id: int) -> int:
	for mv in movers:
		if int(mv.id) == id:
			return int(mv.target)
	return -1


static func _vec3s(a: Array) -> Array:
	var out := []
	for i in range(0, a.size(), 4):
		out.append(Vector3(a[i], a[i + 1], a[i + 2]))
	return out


static func _ws(a: Array) -> Array:
	var out := []
	for i in range(3, a.size(), 4):
		out.append(f32(a[i]))
	return out


## FUN_001c37b8 / FUN_001c39c8 with the gimmick channel table, then FUN_001c2c58: bone slot k of the buffer := (q_k | t_k) x
## parent (row vectors; parent -1 = the buffer's element -1), blending two stored frames (lerp, shortest-path slerp).
func _sample(c: Dictionary, frame: float, cur: int, bones: Array) -> void:
	var flags := int(c.flags)
	var n := float(int(c.frames) + (1 if flags & 0x10 else 0))
	var ft := frame
	if flags & 4:
		ft *= 0.5
		n = (n + 1.0) * 0.5
	elif flags & 8:
		ft *= 0.25
		n = (n + 3.0) * 0.25
	ft = clampf(ft, 0.0, n - 1.0)
	var i := int(ft)
	var frac := 0.0 if n - 1.0 < float(i + 1) else ft - float(i)
	var poses: PackedFloat32Array = c.poses
	var stride := int(c.slots) * PLAYER_POSE
	for b in bones:
		var slot := int(b[0])
		if slot >= int(c.slots):
			continue
		var t := _pose_t(poses, i * stride + slot * PLAYER_POSE)
		var q := _pose_q(poses, i * stride + slot * PLAYER_POSE)
		if frac > 0.0:
			var j := (i + 1) * stride + slot * PLAYER_POSE
			t = t.lerp(_pose_t(poses, j), frac)
			var q2 := _pose_q(poses, j)
			if q.length_squared() > 0.0 and q2.length_squared() > 0.0:
				q = q.slerp(q2, frac).normalized()
		var local := Transform3D(Basis(q) if q.length_squared() > 0.0 else Basis.IDENTITY, t)
		var parent: Transform3D = mem.get(cur + 0x40 * int(b[1]), Transform3D.IDENTITY)
		mem[cur + 0x40 * slot] = parent * local


static func _pose_t(p: PackedFloat32Array, o: int) -> Vector3:
	return Vector3(p[o], p[o + 1], p[o + 2])


static func _pose_q(p: PackedFloat32Array, o: int) -> Quaternion:
	return Quaternion(p[o + 3], p[o + 4], p[o + 5], p[o + 6])


## FUN_0016c3f8: weight 1 while `task_eye` is within `radius` of the object (row 3 of the buffer's element -1) or the sphere of
## that radius around it reaches into the view cone (cos 0.82), else 0.
func _view_weight(pl: Dictionary) -> float:
	var pos: Vector3 = (mem.get(int(arrays[pl.array]) - 0x40, Transform3D.IDENTITY) as Transform3D).origin
	var r: float = pl.radius
	var v := pos - task_eye
	var d := v.length()
	if d <= r:
		return 1.0
	var dot := (v / d).dot(cam_fwd)
	if dot < 0.0:
		return 0.0
	if dot < VIEW_COS:
		var edge := ((cam_fwd * d + task_eye - pos).normalized() * r + pos - task_eye).normalized()
		if edge.dot(cam_fwd) < VIEW_COS:
			return 0.0
	return 1.0


## Address of element k of the matrix array whose current-element pointer is at e[1] ([12 / 17, pp, k]).
func _element(e: Array) -> int:
	return int(arrays.get(int(e[1]), 0)) + 0x40 * int(e[2])


## Node i: transform relative to its baked rest pose, and weight.
func node_transform(i: int) -> Transform3D:
	var n: Dictionary = nodes[i]
	return _world_of(n) * n.rest_inv


## Node i: its world matrix this frame (the rest matrix while nothing writes it).
func node_world(i: int) -> Transform3D:
	return _world_of(nodes[i])


## Node `n`'s world matrix (node_world); its rest matrix is worked out only while nothing writes it.
func _world_of(n: Dictionary) -> Transform3D:
	var m: Variant = world.get(n.world)
	return m if m != null else (n.rest_inv as Transform3D).affine_inverse()


func node_weight(i: int) -> float:
	return weights.get(nodes[i].weight, 1.0)


## FUN_00104960 (draw tuple (4, w)): weight 0 skips the node; a negative weight is drawn as |w| in section 0 of the draw
## stream and skipped after (0xd, 1) / (0xd, 2) (the blended layers and the tail).
func node_drawn(i: int) -> bool:
	return _drawn(nodes[i], node_weight(i))


## node_drawn of node `n` at weight `w`.
static func _drawn(n: Dictionary, w: float) -> bool:
	return w > 0.0 or (w < 0.0 and int(n.section) == 0)


## Write this frame's transforms and weights to the bound nodes: a place or fade that changed only (each write goes to the
## renderer, and most of a stage stands still), and no skinned node's vertices out of the view (`skin_unseen`; hidden, as its
## mesh is an older frame's).
func apply() -> void:
	if _placed.size() != nodes.size():
		_placed.resize(nodes.size())
		_faded.resize(nodes.size())
		_forget()
	for i in nodes.size():
		var n: Dictionary = nodes[i]
		var mi: GeometryInstance3D = n.mesh
		if mi == null:
			continue
		var w: float = weights.get(n.weight, 1.0)          # node_weight
		mi.visible = _drawn(n, w)
		if n.skin != null and not (n.skin.parts as Array).is_empty():
			mi.transform = Transform3D.IDENTITY         # the skinned vertices are in world space (the layers' too, under it)
			if mi.visible:
				if skin_unseen(i):
					mi.visible = false
				else:
					_skin_mesh(i)
		else:
			var at := _world_of(n)
			if at != _placed[i]:
				_placed[i] = at
				mi.transform = at * n.rest_inv         # node_transform
		if n.blended:
			var t := 1.0 - clampf(absf(w), 0.0, 1.0)
			if t != _faded[i]:
				_faded[i] = t
				_fade(n, t)


## `apply` writes every node again.
func _forget() -> void:
	_placed.fill(Transform3D(Basis(), Vector3.INF))
	_faded.fill(-1.0)


## Put the bound nodes back at rest, fully visible.
func rest() -> void:
	_forget()
	for n in nodes:
		var mi: GeometryInstance3D = n.mesh
		if mi:
			mi.transform = Transform3D.IDENTITY
			mi.visible = true
			_fade(n, 0.0)
			if n.skin != null:
				for p: Dictionary in n.skin.parts:
					(p.mi as MeshInstance3D).mesh = p.src


## A node's fade (GeometryInstance3D.transparency) on its instance and its layers, which do not inherit it.
static func _fade(n: Dictionary, t: float) -> void:
	(n.mesh as GeometryInstance3D).transparency = t
	for layer: GeometryInstance3D in n.layers:
		layer.transparency = t


## Skinned packets (stage-geometry.md 2.1): vertex = sum (p_i, w_i) x A[palette[k_i]] over the array's current buffer, the
## packet's p_i already x w_i.  Regression (2026-12-22): the port weighed them twice, which pulled every vertex of more than one
## influence toward the bones' origins (0000's eagles, 0606's curtains, 0102's sails and splashes).
func skin_positions(i: int) -> Array:
	var sk: Dictionary = nodes[i].skin
	var cur := int(arrays.get(sk.array, 0))
	var mats: Array[Transform3D] = []
	for slot in sk.palette:
		mats.append(mem.get(cur + 0x40 * int(slot), Transform3D.IDENTITY))
	var out := []
	for sf in sk.surfaces:
		var counts: PackedByteArray = sf.counts
		var slots: PackedByteArray = sf.slots
		var w: PackedFloat32Array = sf.infl.w
		var at: PackedVector3Array = sf.infl.p
		var pos := PackedVector3Array()
		pos.resize(counts.size())
		var j := 0
		var v := 0
		for n in counts:
			var p := Vector3.ZERO
			for _k in n:
				var m := mats[slots[j]]
				p += m.basis * at[j] + m.origin * w[j]
				j += 1
			pos[v] = p
			v += 1
		out.append(pos)
	return out


## The skinned normals of node `i`'s surfaces, sum (n_i x A[palette[k_i]]) with the packet's n_i already x w_i (set B's programs 27
## and 840): per surface {nrm: their directions, uv2: the surface's TEXCOORD_1 with their lengths, which the programs light and map
## with as they are (docs/formats/model.md 5.4): an env pass's x (StageTex.ENV_UV_GLSL's `k`) the length, a lit draw's its light
## state + (length - 1) / StageShade.NORMAL_STEP}; both empty for a surface no lit draw or env pass reads.
func skin_normals(i: int) -> Array:
	var sk: Dictionary = nodes[i].skin
	var cur := int(arrays.get(sk.array, 0))
	var mats: Array[Basis] = []
	for slot in sk.palette:
		mats.append((mem.get(cur + 0x40 * int(slot), Transform3D.IDENTITY) as Transform3D).basis)
	var out := []
	for sf in sk.surfaces:
		var nrm := PackedVector3Array()
		var uv2 := PackedVector2Array()
		var f: PackedVector3Array = sf.nrm
		if not f.is_empty():
			var counts: PackedByteArray = sf.counts
			var slots: PackedByteArray = sf.slots
			var rest: PackedFloat32Array = sf.uv2
			var env: bool = sf.env
			nrm.resize(counts.size())
			uv2.resize(counts.size())
			var j := 0
			var v := 0
			for c in counts:
				var n := Vector3.ZERO
				for _k in c:
					n += mats[slots[j]] * f[j]
					j += 1
				var l := n.length()
				nrm[v] = n / l if l > 0.0 else Vector3.UP
				uv2[v] = Vector2(l if env else rest[2 * v] + (minf(l, StageShade.NORMAL_TOP) - 1.0) / StageShade.NORMAL_STEP, rest[2 * v + 1])
				v += 1
		out.append({nrm = nrm, uv2 = uv2})
	return out


## A skinned node's frame: every part's mesh rebuilt on the skinned vertices of its surfaces (a node whose surfaces all went to
## its layers keeps its own empty mesh).  The instance's surface overrides (StageShade's lit materials) are put back after it:
## MeshInstance3D cuts them to the surfaces the mesh it draws has as each one comes back.  Regression: from the second frame on
## every surface of a part but its first drew the glb's own material (98 surfaces of the stages, 0488's banner poles).
## The triangles of a section-2 node (0564's ropes) go in the order the effects' ordering table draws them (TableSort).
func _skin_mesh(i: int) -> void:
	var sk: Dictionary = nodes[i].skin
	var pos := skin_positions(i)
	var nrm := skin_normals(i)
	for p: Dictionary in sk.parts:
		var surfaces: PackedInt32Array = p.surfaces
		if surfaces.is_empty():
			continue
		var mi: MeshInstance3D = p.mi
		var overrides: Array[Material] = []              # of the surfaces past the first, whose own is never cut off
		for j in range(1, surfaces.size()):
			overrides.append(mi.get_surface_override_material(j))
		var dyn: ArrayMesh = p.mesh
		dyn.clear_surfaces()
		for j in surfaces.size():
			var arr: Array = sk.arrays[surfaces[j]]
			arr[Mesh.ARRAY_VERTEX] = pos[surfaces[j]]
			if int(nodes[i].section) == FighterLight.TABLE_SECTION:
				arr[Mesh.ARRAY_INDEX] = _table_order(pos[surfaces[j]], arr[Mesh.ARRAY_INDEX])
			var read: Dictionary = nrm[surfaces[j]]
			if not (read.nrm as PackedVector3Array).is_empty():
				arr[Mesh.ARRAY_NORMAL] = read.nrm
				arr[Mesh.ARRAY_TEX_UV2] = read.uv2
			dyn.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			dyn.surface_set_material(j, sk.materials[surfaces[j]])
		mi.mesh = dyn
		for j in overrides.size():
			mi.set_surface_override_material(j + 1, overrides[j])


## The triangles `tris` of the points `pos` as the ordering table draws them, seen from the frame's camera.
func _table_order(pos: PackedVector3Array, tris: PackedInt32Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	for t in TableSort.order_points(pos, tris, cam_world):
		out.append_array(tris.slice(3 * t, 3 * t + 3))
	return out


# ------------------------------------------------------------------------------------------------ FUN_00105ae0
func _run_anim(a: Dictionary, dt: float) -> void:
	var ch: Array = a.channels
	ch_f = PackedFloat32Array()
	ch_f.resize(int(ch[0]))
	ch_v.clear()
	ch_v.resize(int(ch[1]))
	ch_v.fill(Vector4.ZERO)
	ch_m.clear()
	ch_m.resize(int(ch[2]))
	ch_m.fill(Transform3D.IDENTITY)
	rb = a.rec
	_eval_records(dt)
	a.rec = rb


func _eval_records(dt: float) -> void:
	var q := 0
	while q < rb.size() and rb[q] != 0:
		var op := rb[q]
		var out := rb[q + 1]
		var b2 := rb[q + 2]
		var b3 := rb[q + 3]
		var nxt := _next_record(rb, q)
		match op:
			1:      # occluder switch
				var v := 1.0
				var hit := false
				if b2 == 0:
					for k in b3:
						var o := _occ(rb[q + 5 + k])
						if o >= 0.0:
							hit = true
							v = minf(v, o)
					if not hit:
						v = 0.0
					else:
						var s := rb[q + 4] / 255.0 + (v - rb[q + 4] / 255.0) * SMOOTH
						rb[q + 4] = int(s * 255.0) & 0xff
						v = BYTE_NEG if s < BYTE_MIN else s
				else:
					for k in b3:
						if _occ(rb[q + 5 + k]) >= 0.0:
							v = 0.0
				_set_f(out, v)
			2:      # camera distance window (the point x M^-1 of the pair)
				var pt := _vec3(rb, q + 0x10)
				if anim_pair >= 0:
					pt = (mem[anim_pair + PAIR_INVERSE] as Transform3D) * pt
				var d := cam_pos.distance_to(pt)
				var inside := d >= rb.decode_float(q + 4) and d <= rb.decode_float(q + 8)
				_set_f(out, 1.0 if inside != (b2 != 0) else 0.0)
			3:      # angle to the camera direction (the direction x M^-1 of the pair)
				var dir := _vec3(rb, q + 0x10)
				if anim_pair >= 0:
					dir = (mem[anim_pair + PAIR_INVERSE] as Transform3D).basis * dir
				var f := dir.dot(cam_fwd)
				if b3 != 0:
					f = absf(f)
				_set_f(out, 1.0 if flags & FLAG_FULL else _ramp(f, rb.decode_float(q + 8), rb.decode_float(q + 0xc), b2 != 0))
			4:      # rotation about y (+ jitter)
				var ang := spin_angle(rb.decode_float(q + 8), rb.decode_float(q + 4), dt)
				rb.encode_float(q + 8, ang)
				var t := Transform3D(rot_y(ang), Vector3.ZERO)
				if b3 != 0:
					var j := rb.decode_float(q + 0xc)
					t.origin = Vector3(rng.libc_float() * j, rng.libc_float() * j, rng.libc_float() * j)
				_set_m(out, t)
			6:      # flicker
				var t := rb.decode_float(q + 0xc)
				_set_f(out, flicker(rb.decode_float(q + 4), rb.decode_float(q + 8), t))
				rb.encode_float(q + 0xc, flicker_time(t, dt))
			7:      # drifting point
				var life := rb.decode_float(q + 4)
				var fade := rb.decode_float(q + 8)
				var age := rb.decode_float(q + 0xc)
				var pos := _vec4(rb, q + 0x30)
				_set_v(b2, pos)
				var v := 1.0
				if age < fade:
					v = age / fade
				elif life - fade < age:
					v = (life - age) / fade
				_set_f(out, maxf(v, 0.0))
				pos += _vec4(rb, q + 0x20) * dt
				age = f32(age + dt)
				if life < age:
					age = 0.0
					pos = _vec4(rb, q + 0x10)
				rb.encode_float(q + 0xc, age)
				_put_vec4(rb, q + 0x30, pos)
			8:      # camera zone
				if rb[q + 4] == 0:
					rb[q + 4] = 1
				var v0 := 1.0 if b2 != 0 else 0.0
				_set_f(out, v0)
				if not (flags & FLAG_FULL):
					var inverted := b3 != 0
					var c := cam_pos if anim_pair < 0 else (mem[anim_pair] as Transform3D) * cam_pos     # the camera x M
					for k in rb[q + 4]:
						var y := (_matrix(rb, q + 0x10 + 0x40 * k) * c).y
						if b3 == 0 and y < 0.0:
							inverted = true
							break
						if b3 != 0 and y > 0.0:
							inverted = false
							break
					if inverted:
						_set_f(out, 1.0 - v0)
			9:      # rocking: the matrix of the previous phases, then the phases advance
				var t := Transform3D(euler(rb.decode_float(q + 0x38), rb.decode_float(q + 0x3c), rb.decode_float(q + 0x40)),
					_vec3(rb, q + 0x2c))
				_set_m(out, t)
				if dt != 0.0:
					var f := dt * FPS * rb.decode_float(q + 4)
					var ph: Array[float] = [0.0, 0.0, 0.0, 0.0]
					for k in 4:
						var p: float = rb.decode_float(q + 0x1c + 4 * k) + rb.decode_float(q + 0xc + 4 * k) * ROCK_K[k] * f + ROCK_C[k]
						ph[k] = p - floorf(p)
						rb.encode_float(q + 0x1c + 4 * k, ph[k])
					rb.encode_float(q + 0x30, sin_t(ph[0]) * ROCK_LIFT * rb.decode_float(q + 8))
					for k in 3:
						rb.encode_float(q + 0x38 + 4 * k, sin_t(ph[k + 1]) * rb.decode_float(q + 0x44 + 4 * k))
			10:     # pulse
				_set_m(out, Transform3D(Basis.from_scale(_vec3(rb, q + 0x18)), Vector3.ZERO))
				var t := f32(rb.decode_float(q + 0x24) + dt)
				rb.encode_float(q + 0x24, t)
				rb.encode_float(q + 0x28, rb.decode_float(q + 0x28) + dt)
				var interval := rb.decode_float(q + 4)
				if interval < t:
					var period := rb.decode_float(q + 8)
					var total := interval + period
					var ph := rb.decode_float(q + 0x2c) + dt * 0.5 / period    # (b2 > 0 also plays sound b2 - 1 here)
					rb.encode_float(q + 0x2c, ph)
					if total < t:
						rb.encode_float(q + 0x2c, 0.0)
						rb.encode_float(q + 0x24, t - total)
				var s := sin_t(rb.decode_float(q + 0x2c))
				for k in 3:
					rb.encode_float(q + 0x18 + 4 * k, s * rb.decode_float(q + 0xc + 4 * k) + 1.0)
				var c := rb.decode_float(q + 0x28)
				rb.encode_float(q + 0x28, c - floorf(c))
			0xb:    # spin about an axis through a pivot
				var ang := fmod(f32(rb.decode_float(q + 0x14) + f32(rb.decode_float(q + 0x10) * dt)), 1.0)
				rb.encode_float(q + 0x14, ang)
				var piv := _vec3(rb, q + 0x20)
				var e := Transform3D(euler(0.0, rb.decode_float(q + 0x18), rb.decode_float(q + 0x1c)), piv)
				var m := Transform3D(euler(ang, rb.decode_float(q + 0x18), rb.decode_float(q + 0x1c)), piv)
				_set_m(out, m * e.affine_inverse())          # engine E^-1 x M
			0xc:    # bounce
				var vi := out
				_set_v(vi, Vector4.ZERO)
				var h := rb.decode_float(q + 0xc)
				var vel := rb.decode_float(q + 0x10)
				var go := h != 0.0 or vel != 0.0
				if h == 0.0 and flags & FLAG_KICK:
					rb[q + 3] = 0
					vel = ((rng.libc_float() * 50.0 + 100.0) / rb.decode_float(q + 4)) * (1.0 / FPS) * rb.decode_float(q + 8)
					go = true
				if go:
					vel -= dt * GRAVITY * rb.decode_float(q + 4)
					rb.encode_float(q + 0x10, vel)
					var stop := false
					if h < 0.0:
						rb.encode_float(q + 0xc, 0.0)
						rb[q + 3] = rb[q + 3] + 1
						rb.encode_float(q + 0x10, -vel * 0.5)
						if rb[q + 3] > 5:
							rb.encode_float(q + 0x10, 0.0)
							stop = true
						h = 0.0
					if not stop:
						h += rb.decode_float(q + 0x10) * dt
						rb.encode_float(q + 0xc, h)
						_set_v(vi, Vector4(0.0, h, 0.0, 0.0))
			0xd:    # fade by instance flags
				var v := rb.decode_float(q + 0xc)
				if b2 == 0:
					if flags & FLAG_FADE_OUT:
						v = maxf(0.0, v - dt / _nonzero(rb.decode_float(q + 4)))
					else:
						v = minf(1.0, v + dt / _nonzero(rb.decode_float(q + 8)))
				rb.encode_float(q + 0xc, v)
				_set_f(out, v)
			0x11:   # ticking hand
				_set_m(out, Transform3D(rot_y(_tick(q, dt)), Vector3.ZERO))
			0x12:   # timed float
				var t := rb.decode_float(q + 8)
				_set_f(out, _timed(rb, q, t))
				t = f32(t + dt)
				if rb.decode_float(q + 0xc) <= t:
					t = t - rb.decode_float(q + 0xc) if b2 == 0 else 0.0
				rb.encode_float(q + 8, t)
			_:      # 5, 0xe..0x10 and unknown records disable themselves and end the frame's evaluation
				rb[q] = 0
				warnings += 1
				return
		q = nxt


## Record 3 / program op 0xc1 ramp: `hi` = +8, `lo` = +0xc (record) / +4, +8 (op 0xc1); invert = byte 2 / byte 1.
static func _ramp(f: float, hi: float, lo: float, invert: bool) -> float:
	if not invert:
		if f >= hi:
			return 1.0
		return 0.0 if f < lo else (f - lo) / (hi - lo)
	if f >= hi:
		return 0.0
	return 1.0 if f < lo else (hi - f) / (hi - lo)


## Record 0x11: the hand angle of this frame (state: +0x18 timer, +0x1c phase).
func _tick(q: int, dt: float) -> float:
	var r := rb
	var period := r.decode_float(q + 0xc)
	var e1 := r.decode_float(q + 0x14)
	var e0 := r.decode_float(q + 0x10)
	var t := f32(r.decode_float(q + 0x18) + dt)
	var step := r.decode_float(q + 8)
	var ph := r.decode_float(q + 0x1c)
	var mid := e1 + (period - e1) * 0.5
	if period <= t:
		ph += step
		t -= period
		ph -= floorf(ph)
	var f := step
	if r[q + 2] & 1:
		if e0 > t:
			f = 0.0
		elif e1 != period and e1 != e0:
			var k := 1.0 / (mid - e0)
			var a := (sin_t((e1 - e0) * 0.5 * k + 0.75) + 1.0) * 0.5
			f = step * (sin_t((t - e0) * 0.5 * k + 0.75) + 1.0) * 0.5 / a
	else:
		if e0 > t:
			f = 0.0
		elif e0 != e1:
			var k := 1.0 / (e1 - e0)
			if t < e0 or e1 <= t:
				f = k * ((period - t) if mid <= t else (t - e1)) * step + step
			else:
				f = k * step * (t - e0)
	rb.encode_float(q + 0x18, t)
	rb.encode_float(q + 0x1c, ph)
	return (ph + f + 1.0) if r[q + 2] & 2 else 1.0 - (ph + f)


## Record 0x12: value at time t.
static func _timed(r: PackedByteArray, q: int, t: float) -> float:
	var a := r.decode_float(q + 0x10)
	var b := r.decode_float(q + 0x14)
	var t0 := r.decode_float(q + 0x20)
	var t1 := r.decode_float(q + 0x24)
	var t2 := r.decode_float(q + 0x28)
	var t3 := r.decode_float(q + 0x2c)
	var half := (b - a) * 0.5
	if t < t0:
		return a
	if t < t1:
		return sin_t((t - t0) * 0.5 / (t1 - t0) - 0.25) * half + half + a
	if t < t2:
		return b
	if t < t3:
		return sin_t((t - t2) * 0.5 / (t3 - t2) + 0.25) * half + half + a
	return a


static func _nonzero(x: float) -> float:
	return x if x != 0.0 else 1e-06


func _occ(i: int) -> float:
	return occ_values[i] if i < occ_values.size() else -1.0


func _set_f(i: int, v: float) -> void:
	if i < ch_f.size():
		ch_f[i] = v


func _set_v(i: int, v: Vector4) -> void:
	if i < ch_v.size():
		ch_v[i] = v


func _set_m(i: int, m: Transform3D) -> void:
	if i < ch_m.size():
		ch_m[i] = m


static func _vec3(r: PackedByteArray, o: int) -> Vector3:
	return Vector3(r.decode_float(o), r.decode_float(o + 4), r.decode_float(o + 8))


static func _vec4(r: PackedByteArray, o: int) -> Vector4:
	return Vector4(r.decode_float(o), r.decode_float(o + 4), r.decode_float(o + 8), r.decode_float(o + 12))


static func _put_vec4(r: PackedByteArray, o: int, v: Vector4) -> void:
	for k in 4:
		r.encode_float(o + 4 * k, v[k])


static func _matrix(r: PackedByteArray, o: int) -> Transform3D:
	var m := []
	for k in 16:
		m.append(r.decode_float(o + 4 * k))
	return engine_matrix(m)


# ------------------------------------------------------------------------------------------------ FUN_00106af8
## Returns [weight, current matrix].
func _run_program(i: int, weight: float, cur: Transform3D, force: bool) -> Array:
	var prog: Array = programs[i]
	var e := 0
	if not prog.is_empty() and int(prog[0][0]) > 0 and int(prog[0][0]) < PROG_WEIGHT_END:
		weight = PROG_WEIGHT_START
	var neg := false
	while e < prog.size() and int(prog[e][0]) > 0 and int(prog[e][0]) < PROG_WEIGHT_END:
		var en: Array = prog[e]
		var v: float = (ch_f[int(en[2])] if int(en[2]) < ch_f.size() else 0.0) if int(en[1]) == 0 else _const(en, 0)
		if v < 0.0:
			v = -v
			neg = true
		match int(en[0]):
			1:
				weight = v
			2:
				weight += v
			3:
				weight = minf(weight, v)
			_:
				prog.resize(e)
				warnings += 1
				return [weight, cur]
		e += 1
	if not force and weight == 0.0:
		return [weight, cur]
	if neg:
		weight = -weight
	while e < prog.size():
		var en: Array = prog[e]
		var op := int(en[0])
		var chan := int(en[1]) == 0
		match op:
			0x80, 0x81:
				var v: Vector4 = (ch_v[int(en[2])] if int(en[2]) < ch_v.size() else Vector4.ZERO) if chan \
					else Vector4(_const(en, 0), _const(en, 1), _const(en, 2), _const(en, 3))
				cur.origin = Vector3(v.x, v.y, v.z) + (cur.origin if op == 0x81 else Vector3.ZERO)
			0x41, 0x42:
				var m: Transform3D = (ch_m[int(en[2])] if int(en[2]) < ch_m.size() else Transform3D.IDENTITY) if chan \
					else mem.get(int(en[4]), Transform3D.IDENTITY)
				cur = cur * m if op == 0x41 else m * cur     # engine M x current / current x M
			0xc0:
				cur.basis = billboard_basis(cur.origin, cam_pos, cam_up)
			0xc1:
				var p := cur.origin - cam_pos
				var f := cam_fwd
				if int(en[2]) & 2:
					p.y = 0.0
					f.y = 0.0
				p = p.normalized()
				f = f.normalized()
				var d := p.dot(f)
				if int(en[2]) & 1:
					d = absf(d)
				weight *= 1.0 if flags & FLAG_FULL else _ramp(d, en[4], en[5], int(en[1]) != 0)
			0xc2:
				var d := cam_pos.distance_to(cur.origin)
				var a: float = en[4] if int(en[1]) == 0 else en[5]
				var b: float = en[5] if int(en[1]) == 0 else en[4]
				var d0: float = en[6]
				var d1: float = en[7]
				var d2: float = en[8]
				var d3: float = en[9]
				var v := a
				if d >= d0 and d < d1:
					v = a + (b - a) * (d - d0) / (d1 - d0)
				elif d >= d1 and d < d2:
					v = b
				elif d >= d2 and d < d3:
					v = a + (b - a) * (d - d3) / (d2 - d3)
				weight = minf(weight, v)
			_:
				prog.resize(e)
				warnings += 1
				return [weight, cur]
		e += 1
	return [weight, cur]


## Float k at the address of a pointer operand ([op, 1, 0, flags, addr]).
func _const(en: Array, k: int) -> float:
	var c: Array = consts.get(int(en[4]), [])
	return c[k] if k < c.size() else 0.0


# ------------------------------------------------------------------------------------------------ FUN_00107120
func _run_occluders(occ: Dictionary) -> void:
	var v: PackedFloat32Array = occ.v
	for i in v.size():
		var q: Transform3D = occ.quads[i]
		var fl: int = occ.flags[i]
		var ride := anim_pair >= 0 and int(occ.ride[i]) != 0      # quad byte +0x41: the quad rides the pair
		v[i] = -1.0
		if fl & OCC_SCREEN:
			if ride:
				q = (mem[anim_pair + PAIR_INVERSE] as Transform3D) * q   # corners x Q x M^-1
			if _off_screen(q):
				v[i] = 0.0
			continue
		if ride:
			q = q * (mem[anim_pair] as Transform3D)     # M x Q
		var c := _to_quad(q, cam_pos)   # the camera in the quad's frame (p x Q)
		if c.y > 0.0:
			continue
		for t in targets:
			var d := _dir_to_quad(q, (t as Vector3) - cam_pos)
			if d.y <= 0.0:
				continue
			d = d.normalized()
			var tp := _to_quad(q, t)
			var hit := false
			if tp.y == 0.0:
				hit = absf(tp.x) <= OCC_HALF and absf(tp.z) <= OCC_HALF
			elif tp.y > 0.0 or (absf(tp.x) <= OCC_HALF and absf(tp.z) <= OCC_HALF):
				var h := tp + d * (-tp.y / d.y)
				hit = absf(h.x) <= OCC_HALF and absf(h.z) <= OCC_HALF
			if hit:
				var band: Vector2 = occ.band[i]
				v[i] = 1.0
				if band.x < c.y:
					v[i] = 0.0 if band.y < c.y else (c.y - band.y) / (band.x - band.y)
				break
		if v[i] != -1.0 and fl & OCC_HEIGHT and not targets.is_empty():
			var m := 0.0
			for t in targets:
				var y := _to_quad(q, t).y
				if y >= 0.0:
					m += y / targets.size()
			var cap := 1.0
			if m >= 2.0:
				cap = 0.0 if m >= 3.0 else 3.0 - m
			v[i] = minf(v[i], cap)
	occ.v = v
	occ_values = v


## FUN_00102ef0 with the quad matrix: the engine transforms a world point by the quad's matrix itself (p x Q).
static func _to_quad(q: Transform3D, p: Vector3) -> Vector3:
	return q * p


## FUN_00102f60: a direction by the rotation part of the quad matrix.
static func _dir_to_quad(q: Transform3D, d: Vector3) -> Vector3:
	return q.basis * d


## Screen-test quad: off screen when all four corners of the unit square lie outside one clip plane.  The engine (FUN_00108628)
## takes p = corner x Q x view with w := 0 (FUN_00107120 clears it), s = p.x vf22 + p.y vf23 + p.z vf24 and the outside bits
## (mask 0xaa8 of two VCLIPs against |w| = 0) s.x, s.y, s.z, s.w < 0 and p.z - vf21.z < 0.
func _off_screen(q: Transform3D) -> bool:
	var corners := [q * Vector3(-0.5, 0, -0.5), q * Vector3(-0.5, 0, 0.5), q * Vector3(0.5, 0, 0.5), q * Vector3(0.5, 0, -0.5)]
	if clip_rows.size() == 3:
		var common := 0x1f
		for c in corners:
			var p: Vector3 = view * (c as Vector3)
			var s: Vector4 = clip_rows[0] * p.x + clip_rows[1] * p.y + clip_rows[2] * p.z
			var bits := (1 if s.x < 0.0 else 0) | (2 if s.y < 0.0 else 0) | (4 if s.z < 0.0 else 0) \
				| (8 if s.w < 0.0 else 0) | (16 if p.z - clip_c.z < 0.0 else 0)
			common &= bits
		return common != 0
	for pl in frustum:
		var outside := true
		for c in corners:
			if not (pl as Plane).is_point_over(c):
				outside = false
				break
		if outside:
			return true
	return false


# ------------------------------------------------------------------------------------------------ gimmick type 6
const LAUNCH_SLOTS := 0x19              # FUN_0015fde0: at most 25 slots a group
const LAUNCH_POINTS := 0x14             # FUN_001600c0: at most 20 launch points a group
const DEG360 := 360.0
const STUCK_END := 4                    # state 5 lasts 4 frames
const ARROW_PASS := 0xca                # a single record's arrow within 6 m of the eye in flight (once a flight)
const ARROW_PASS_NEAR := 6.0
const ARROW_HIT := 0xcc                 # ... and where it sticks (flag != 2)
const SINGLE_NEAR := 2.5                # element -1 records fade in from 2.5 to 3 m view depth
const SINGLE_FAR := 3.0
const AHEAD := 0.5                      # stuck pieces count down only while their direction from the camera has view z < 0.5
const FLAME_STUCK_SCALE := 0.59999996   # 0x3f199999
const FLAME_STUCK_TURN := 0.25
const ZERO_MATRIX := Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), Vector3.ZERO)


## FUN_0015fc38 / FUN_0015fde0 (slots, weight words) and FUN_001600c0 (launch points with their timers), at stage load.
## FUN_0015fde0 zeroes the arrow and flame matrices of every slot pair (FUN_0012f820 on both buffers; the port keeps the
## launchers' arrays on one): an idle slot's skinned arrow collapses to a point instead of standing at its file pose.
func _init_launchers(list: Array) -> void:
	for r in list:
		var pts := []
		for p in r.points:
			pts.append({pos = Vector3(p[0], p[1], p[2]), s = Vector3(p[4], p[5], p[6])})
		var rec := {array = int(r.array), flag = int(r.flag), points = pts, bones = r.bones, word = int(r.weight_word)}
		var g: Dictionary = launch_groups.get_or_add(int(r.group), {slots = [], launchers = []})
		var nb := int(r.nbones)
		consts[rec.word] = [0.0 if nb < 2 else 1.0]
		if nb < 2:
			if g.slots.size() < LAUNCH_SLOTS:
				g.slots.append({rec = rec, slot = -1, state = 0})
		else:
			var cur: int = arrays.get(rec.array, 0)
			for k in range(0, nb, 2):
				if g.slots.size() < LAUNCH_SLOTS:
					mem[cur + 0x40 * k] = ZERO_MATRIX
					mem[cur + 0x40 * (k + 1)] = ZERO_MATRIX
					g.slots.append({rec = rec, slot = k, state = 0})
		for k in range(0, pts.size() - 2, 3):
			if g.launchers.size() < LAUNCH_POINTS:
				var iv := _launch_interval(rec, k)
				g.launchers.append({rec = rec, k = k, interval = iv, timer = rng.tt_float() * iv})


## FUN_001602e0: seconds to the next launch from point k: (s_k.y + s_k+1.y (r - 0.5)) x 360.
func _launch_interval(rec: Dictionary, k: int) -> float:
	var a: float = rec.points[k].s.y
	var b: float = rec.points[k + 1].s.y
	return (a + b * (rng.tt_float() - 0.5)) * DEG360


## FUN_00160200 (launch timers) and FUN_00160498 (every projectile slot), one frame.
func _run_launchers(dt: float, camera: Transform3D) -> void:
	for g in launch_groups.values():
		for l in g.launchers:
			l.timer += dt
			if l.interval <= l.timer:
				for sl in g.slots:                                  # FUN_0015fff0: the first free slot
					if sl.state == 0:
						sl.state = 1
						sl.src = l.rec
						sl.k = l.k
						break
				l.timer -= l.interval
				l.interval = _launch_interval(l.rec, l.k)
		for sl in g.slots:
			if sl.state != 0:
				_run_projectile(sl, dt, camera)


## FUN_00160498: one projectile (an arrow at slot s with its flame at s + 1; a single record uses its elements -1 / 0 and its
## weight word).  States: 1 launch, 2 flight, 3 landed, 4 stuck, 5 gone (4 frames).
func _run_projectile(sl: Dictionary, dt: float, camera: Transform3D) -> void:
	var rec: Dictionary = sl.rec
	var cur: int = arrays.get(rec.array, 0)
	var single: bool = sl.slot < 0
	var arrow_at := cur - 0x40 if single else cur + 0x40 * int(sl.slot)
	var flame_at := arrow_at + 0x40
	var motion_inv := scene_inverse()
	var moving := not motions.is_empty()
	var arrow := Transform3D.IDENTITY
	var flame := Transform3D.IDENTITY
	var shown := true
	var wrote := false
	if sl.state == 1:
		sl.path = _launch_path(sl.src, sl.k, motion_inv if (rec.flag == 0 and moving) else Transform3D.IDENTITY)
		sl.b = Basis.IDENTITY if single else _bone_basis(rec.bones[sl.slot])
		var fb: Array = rec.bones[0] if single else rec.bones[sl.slot + 1]
		sl.f = Transform3D(_bone_basis(fb), Vector3(fb[4], fb[5], fb[6]))
		sl.state = 2
		sl.heard = 0                        # +0x64: bit 0 the pass sound played, bit 1 the hit sound due
	match int(sl.state):
		2:
			var t := _path_step(sl.path, dt)
			arrow = t * Transform3D(sl.b, Vector3.ZERO)
			if sl.path.count != 0 and sl.path.dur <= sl.path.t:
				sl.state = 3
				sl.saved = arrow
			if rec.flag != 0 and moving:
				arrow = motion_inv * arrow
			flame = arrow * (sl.f as Transform3D)
			wrote = true
		3, 4:
			if sl.state == 3:
				if rec.flag != 2:
					sl.stuck = sl.src.points[sl.k].s.z * DEG360 + rng.tt_float() * 0.29999998
					sl.state = 4
					sl.heard = int(sl.get("heard", 0)) | 2
				else:
					sl.state = 5
					sl.wait = STUCK_END
			if sl.state == 4:
				arrow = sl.saved
				if rec.flag != 0 and moving:
					arrow = motion_inv * arrow
				arrow = arrow * Transform3D(sl.b, Vector3.ZERO)
				flame = Transform3D(Basis(Vector3.RIGHT, FLAME_STUCK_TURN * TAU).scaled(Vector3.ONE * FLAME_STUCK_SCALE), arrow.origin)
				wrote = true
			else:
				shown = false
		5:
			shown = false
			sl.wait -= 1
			if sl.wait == 0:
				sl.state = 0
	var fade := 1.0
	if shown:
		var v := camera.affine_inverse() * arrow.origin
		var depth := -v.z
		if single and depth <= SINGLE_FAR:
			fade = 0.0 if depth < SINGLE_NEAR else (depth - SINGLE_NEAR) / (SINGLE_FAR - SINGLE_NEAR)
		if v.length() > 0.0 and depth / v.length() < AHEAD:
			if sl.state == 4:
				sl.stuck -= dt
				if sl.stuck < 0.0:
					sl.state = 5
					sl.wait = STUCK_END
			shown = false
	if wrote:
		mem[arrow_at] = arrow
		mem[flame_at] = flame
	if single and sl.state != 5:            # FUN_00160498's sounds (a single record only), at the arrow's position
		var heard := int(sl.get("heard", 0))
		if heard & 1 == 0 and sl.state == 2 and camera.origin.distance_to(arrow.origin) < ARROW_PASS_NEAR:
			sounds.append([ARROW_PASS, arrow.origin])
			heard |= 1
		if heard & 2:
			sounds.append([ARROW_HIT, arrow.origin])
		sl.heard = heard & ~2
	if single:
		consts[rec.word] = [fade if shown else 0.0]
	elif not shown:
		mem[arrow_at] = ZERO_MATRIX
		mem[flame_at] = ZERO_MATRIX


## The arrow model's orientation of a bone entry: Euler a then Euler b (turns; FUN_00101638 x2 and FUN_00101110).
static func _bone_basis(b: Array) -> Basis:
	return euler(b[8], b[9], b[10]) * euler(b[0], b[1], b[2])


## FUN_00155a38: the 3-point path from launch point k (start, mid, target with a random offset in the target's frame) and
## its natural spline (curves 0, (c1 - c0) / 4, 0); duration = |target - start| / 2 / speed.
func _launch_path(src: Dictionary, k: int, start_frame: Transform3D) -> Dictionary:
	var p: Array = src.points
	var start: Vector3 = start_frame * (p[k].pos as Vector3)
	var mid: Vector3 = p[k + 1].pos
	var tgt: Vector3 = p[k + 2].pos
	var e := euler(p[k + 2].s.x, p[k + 2].s.y, p[k + 2].s.z)
	var s0: Vector3 = p[k].s * DEG360
	var s1: Vector3 = p[k + 1].s * DEG360
	var speed := s0.x + (rng.tt_float() - 0.5) * s1.x
	var span := tgt - start
	var f := span.normalized().dot(mid - start) / span.length()
	var jx := (rng.tt_float() - 0.5) * s1.z
	var jy := (rng.tt_float() - 0.5) * s1.z
	mid += e * Vector3(jx * f, jy * f, 0.0)
	tgt += e * Vector3(jx, jy, 0.0)
	var c0 := mid - start
	var c1 := tgt - mid
	return {pts = [start, mid, tgt], chords = [c0, c1], curves = [Vector3.ZERO, (c1 - c0) * 0.25, Vector3.ZERO],
			dur = (tgt - start).length() * 0.5 / speed, t = 0.0, count = 0, prev = start}


## FUN_001561b0: advance the path by dt (the first segment wraps into the second, which stops at its end) -> its matrix,
## facing the motion with y up (FUN_00155988).
static func _path_step(pa: Dictionary, dt: float) -> Transform3D:
	if not (pa.count != 0 and pa.dur <= pa.t):
		pa.t += dt
	if pa.dur < pa.t:
		if pa.count < 1:
			pa.t -= pa.dur
			pa.count += 1
		else:
			pa.t = pa.dur
	var i: int = pa.count
	var u: float = pa.t / pa.dur
	var b0: Vector3 = pa.curves[i]
	var b1: Vector3 = pa.curves[i + 1]
	var pos: Vector3 = (pa.pts[i] as Vector3) + u * ((pa.chords[i] as Vector3) - 2.0 * b0 - b1 + u * (3.0 * b0 + u * (b1 - b0)))
	var z: Vector3 = (pos - (pa.prev as Vector3)).normalized()
	var x := Vector3.UP.cross(z)
	var y := z.cross(x)
	if dt > 0.0:
		pa.prev = pos
	return Transform3D(Basis(x, y, z), pos)


# ------------------------------------------------------------------------------------------------ gimmick type 12
const BAT_FAN := 1.0 / 12.0             # the two candidate directions, 30 degrees either side of the flat view direction
const BAT_NEAR := 5.0
const BAT_FAR := 15.0
const BAT_STEP := 2.0                   # FUN_001620b0: a candidate range must be longer than this
const BAT_LOOK := 0.79999995            # past its end a bat flies on while the camera looks at it (cos > 0.8)
const BAT_HOLD := 8                     # frames between two looks
const BAT_RISE := 0.59999996            # the heading takes 0.6 of the vertical motion
const BAT_SMOOTH := 0.03                # 0x3cf5c28f: roll speed smoothing
const BAT_SLOT := 3                    # a bat with a pool-1 slot puts stage sound slot 3 at itself
const BAT_PARK := Vector3(100.0, 100.0, 100.0)
const BAT_CRY := 0xce                   # a bat with a pool-0 slot cries at most every 0.75 s, 9 times in 10
const BAT_CRY_GAP := 0.75
const BAT_CRY_SKIP := 0.099999994


## FUN_00161328 (the wing poses: the first clip sampled at K = (64 n + 240) / (16 n) evenly spaced times, n bones) and
## FUN_00161480 (the flight parameters from the points: radius, two height ranges, wobble period / amplitude / roll speed).
func _init_bats(list: Array) -> void:
	for r in list:
		var c0: Dictionary = r.clips[0]
		var clip := {"frames": int(c0.frames), "flags": int(c0.flags), "stored": int(c0.stored), "slots": int(c0.slots),
				"poses": Marshalls.base64_to_raw(c0.poses).to_float32_array()}
		var n := int(r.nbones)
		var k := (n * 0x100 + 0x3c0) / (n << 6)
		var step := float(clip.frames) / float(k)
		var baked := []
		var scratch := -0x1000000
		for i in k:
			mem[scratch - 0x40] = Transform3D.IDENTITY
			_sample(clip, step * i, scratch, r.bones)
			var pose := []
			for j in n:
				pose.append(mem.get(scratch + 0x40 * j, Transform3D.IDENTITY))
				mem.erase(scratch + 0x40 * j)
			baked.append(pose)
		mem.erase(scratch - 0x40)
		var pts: Array = r.points
		var p0: Array = pts[0] if pts.size() > 0 else [8.0, 3.5, 1.0]
		var p1: Array = pts[1] if pts.size() > 1 else [0.0, 3.0, 0.5]
		var p2: Array = pts[2] if pts.size() > 2 else [0.5, 0.25, 0.7]
		bats.append({array = int(r.array), base = int(r.base), end = int(r.end), word = int(r.weight_word), n = n,
				speed = float(r.a), speed_r = float(r.b), rate = float(r.rate), radius = float(p0[0]), h1 = Vector2(p0[1], p0[2]),
				h2 = Vector2(p1[1], p1[2]), period = float(p2[0]), amp = float(p2[1]), roll_to = float(p2[2]), baked = baked,
				step = step, clip_frames = float(clip.frames), state = 0, t = 0.0, dur = 1.0, hold = 0, flip = 0, anim = 0.0,
				frame = Transform3D.IDENTITY, pos = Vector3.ZERO, prev = Vector3.ZERO, phase = 0.0, roll = 0.0, roll_v = 0.0,
				roll_t = 0.0})
		consts[int(r.weight_word)] = [0.0]


## FUN_00161270: the first free slot of pool `k` (taken), -1 when all 4 are.
func _bat_slot(k: int) -> int:
	for i in 4:
		if bat_slots[k][i] == 0:
			bat_slots[k][i] = 1
			return i
	return -1


## FUN_001620b0: shrink [lo, hi] along camera-frame direction `d` until both ends lie within `radius` of the origin; false when
## less than BAT_STEP remains.
static func bat_range(cam: Transform3D, d: Vector3, radius: float, lo: float, hi: float) -> Array:
	while hi > lo + BAT_STEP:
		if (cam * (d * hi)).length() < radius:
			while lo + BAT_STEP < hi:
				if (cam * (d * lo)).length() < radius:
					return [true, lo, hi]
				lo += 1.0
			return [false, lo, hi]
		hi -= 1.0
	return [false, lo, hi]


## FUN_00161688: one frame of a bat.
func _run_bat(bt: Dictionary, dt: float, camera: Transform3D) -> void:
	var flying := true
	if bt.hold > 0:                                         # the task runner counts the task's +0x26 down after each update
		bt.hold -= 1
	if bt.state == 0:
		flying = false
		var f := -camera.basis.z
		f.y = 0.0
		f = f.normalized()
		var x := Vector3.UP.cross(f)
		var cam := Transform3D(Basis(x, f.cross(x), f), camera.origin)
		var d1 := Vector3(sin(BAT_FAN * TAU), 0.0, cos(BAT_FAN * TAU))
		var r1 := bat_range(cam, d1, bt.radius, BAT_NEAR, BAT_FAR)
		if r1[0]:
			var p1: Vector3 = cam * (d1 * ((r1[2] - r1[1]) * rng.tt_float() + r1[1]))
			var d2 := Vector3(sin(-BAT_FAN * TAU), 0.0, cos(-BAT_FAN * TAU))
			var r2 := bat_range(cam, d2, bt.radius, BAT_NEAR, BAT_FAR)
			if r2[0]:
				var p2: Vector3 = cam * (d2 * ((r2[2] - r2[1]) * rng.tt_float() + r2[1]))
				var ha: float = bt.h1.x + bt.h1.y * rng.tt_float()
				var hb: float = bt.h2.x + bt.h2.y * rng.tt_float()
				var hi := maxf(ha, hb)
				var lo := minf(ha, hb)
				var a: Vector3 = p1
				var b: Vector3 = p2
				if rng.tt_int() & 1 == 0:
					a = p2
					b = p1
				a.y = hi
				b.y = hi
				var half: Vector3 = (b - a) * 0.5
				var side: Vector3 = half.cross(Vector3(0, (hi - lo) / hi, 0)).normalized()
				var up: Vector3 = side.cross(half).normalized()
				bt.frame = Transform3D(Basis(half, up, side), Vector3(a.x + half.x, lo, a.z + half.z))
				var v: float = bt.speed + bt.speed_r * rng.tt_float()
				bt.dur = (b - a).length() * 0.5 / v
				bt.t = -bt.dur
				bt.state = 1
				flying = true
				bt.slot1 = _bat_slot(1)             # FUN_00161270: the sound slots of the flight
				bt.slot0 = _bat_slot(0)
				bt.cried = bt.t
	else:
		bt.t += dt
		if bt.dur < bt.t and bt.hold < 1:
			var dir: Vector3 = (bt.pos - task_eye).normalized()
			if (-camera.basis.z).dot(dir) > BAT_LOOK:
				bt.hold = BAT_HOLD
			else:
				bt.state = 0
				flying = false
				for k in 2:                         # FUN_001612d8: give the slots back
					var sl: int = bt.get("slot%d" % k, -1)
					if sl >= 0:
						bat_slots[k][sl] = 0
				bt.slot0 = -1
				bt.slot1 = -1
	if not flying:
		consts[bt.word] = [0.0]
		return
	consts[bt.word] = [1.0]
	var u: float = bt.t / bt.dur
	bt.prev = bt.pos
	bt.pos = (bt.frame as Transform3D) * Vector3(u, u * u, 0.0)
	var h: Vector3 = bt.pos - bt.prev
	h.y *= BAT_RISE
	h = h.normalized()
	var bx := Vector3.UP.cross(h)
	var basis := Basis(bx, h.cross(bx), h)
	var w := 0.0
	if bt.period > 0.0:
		bt.phase += dt
		if bt.period < bt.phase:
			bt.phase -= bt.period
		w = bt.amp * sin_t(bt.phase / bt.period)
	bt.roll_t -= dt
	bt.roll_v += (bt.roll_to - bt.roll_v) * BAT_SMOOTH
	bt.roll += bt.roll_v * dt
	if bt.roll_t < 0.0:
		bt.roll_t = rng.tt_float() + 1.5
		bt.roll_to = -bt.roll_to
	var at: Vector3 = bt.pos + basis * Vector3(w * cos(bt.roll * TAU), w * sin(bt.roll * TAU), 0.0)
	if int(bt.get("slot1", -1)) >= 0 and sound_slots.size() > BAT_SLOT:
		sound_slots[BAT_SLOT] = at
	if int(bt.get("slot0", -1)) >= 0 and bt.t - bt.cried > BAT_CRY_GAP:
		if rng.libc_float() > BAT_CRY_SKIP:
			sounds.append([BAT_CRY, at])
		bt.cried = bt.t
	var m := Transform3D(basis, at)
	bt.flip ^= 1
	var cur: int = bt.end if bt.flip else bt.base
	arrays[bt.array] = cur
	var pose: Array = bt.baked[int(bt.anim / bt.step)]
	for j in bt.n:
		mem[cur + 0x40 * j] = m * (pose[j] as Transform3D)
	bt.anim += bt.rate * dt * MOVER_FPS
	if bt.clip_frames <= bt.anim:
		bt.anim = 0.0


# ------------------------------------------------------------------------------------------------ gimmick type 5 / effect type 15
const SPLASH_SOUND := 0xce             # FUN_00168350 at the landing point
const SPLASH_NEAR := 20.0               # FUN_00168350: a shot's target is farther than 20 m from the eye
const SPLASH_FRAMES := 155.99998        # the splash runs 1 / (156 + 1.6 (size - 1)) a frame, x 0.875 past its middle
const SPLASH_SIZE_STEP := 1.5999999     # (size - 1) x 0.4 x 4
const SPLASH_LATE := 0.875
const RING_SPIN := 0.0020366597         # FUN_00165ff0: the slot-0 ring turns this much every frame
const RING_COUNT := 7.0                 # FUN_00166010: seven rings over a splash
const RING_STEP := 0.32999998
const RING_RISE := 0.049999997          # each ring: weight up in 1/20 of its half, down in the rest
const COLUMN_SPIN := [0.0020366597, -0.0020533879]   # slots 1 and 2 (sign flipped together at random)
const COLUMN_DELAY := [0.14139999, 0.5]
const COLUMN_END := [1.3299999, 1.5]    # radius factor at the end
const COLUMN_WEIGHT := [1.0, 0.65399998]
const COLUMN_SIZE := [[1.0, 1.0], [0.765, 0.7]]      # (height, radius) x the splash size
const COLUMN_TOP := 16.0                # FUN_00166970: element heights 16 and 10 x the height size
const COLUMN_MID := 10.0
const RINGS_SPIN := 0.0015847860        # slot 3, sign at random
const RINGS_DELAY := 0.0765
const RINGS_WOBBLE := [0.0013908205, 0.0016313213]   # FUN_00167200: phases of the x / z tilts a frame
const RINGS_TILT := 0.005555555         # 2 degrees
const RINGS_KNEE := 0.122999996         # FUN_001672b0: rise until 0.123, then fall over the rest
## FUN_001674c8: per element 4..0 (exponent, height, start radius, end radius); element 0 has radius 0 and 0.473 of the third's
## height
const RINGS := [[3.0, 24.0, 2.4599998, 6.0], [1.5, 11.5, 1.3529997, 4.5], [1.0, 5.0, 1.0418097, 2.9699998],
		[1.0, 0.0, 0.91679245, 1.9601997], [1.0, 2.3649998, 0.0, 0.0]]


## FUN_00168ba0 / FUN_00168c50 / FUN_00168220: the controller with its records by slot and the effect object's shot triples.
func _init_waves(w: Dictionary) -> void:
	var slots: Array = [null, null, null, null]
	for r in w.records:
		var rec := {array = int(r.array), base = int(r.base), end = int(r.end), word = int(r.weight_word), n = int(r.nbones),
				a = float(r.a), b = float(r.b), points = r.points, flip = 0, level = int(r.get("level", 0)),
				bind = _bone_basis(r.bones[0]) if r.bones.size() > 0 else Basis.IDENTITY,
				bind_t = Vector3(r.bones[0][4], r.bones[0][5], r.bones[0][6]) if r.bones.size() > 0 else Vector3.ZERO}
		slots[int(r.slot)] = rec
		consts[rec.word] = [0.0]
		arrays[rec.array] = rec.base
	if slots[0] == null:
		return
	var pts := []
	for p in w.points:
		pts.append({pos = Vector3(p[0], p[1], p[2]), s = Vector3(p[4], p[5], p[6])})
	waves = {slots = slots, src = {points = pts}, count = pts.size() / 3, state = 0, timer = 0.0,
			t0 = slots[0].a * MOVER_FPS_INT, t1 = slots[0].b * MOVER_FPS_INT, shot = null, landed = false,
			at = Vector3.ZERO, splash = Transform3D.IDENTITY, prog = 0.0, speed = 0.0, tasks = [],
			shot_pos = Vector3.ZERO, events = []}   # events for StageFx's sprites: shot, land, spray, end


const MOVER_FPS_INT := 60.0             # FUN_00168220: the interval floats x 60 (frames)


## FUN_00168350 (the controller), the shot (FUN_00167ff0) and the splash pieces it starts, one frame.
func _run_waves(dt: float, camera: Transform3D) -> void:
	var w := waves
	if w.state == 0:
		if w.timer > 0.0:
			w.timer -= 1.0
		else:
			var k := _splash_target(w, camera)
			if k >= 0:
				w.shot = _launch_path(w.src, k - 2, Transform3D.IDENTITY)   # FUN_00155de0 with no instance motion
				w.shot_pos = (w.shot.pts[0] as Vector3)
				w.events.append({kind = "shot"})
				w.landed = false
				w.prog = 0.0
				w.state = 1
				w.timer = w.t0 + (w.t1 - w.t0) * rng.mrg_float()
	if w.shot != null:
		var pa: Dictionary = w.shot
		var t := _path_step(pa, dt)
		w.shot_pos = t.origin
		if pa.count != 0 and pa.dur <= pa.t:
			w.at = t.origin
			w.landed = true
			w.shot = null
			w.events.append({kind = "land"})
	if w.state == 1 and w.landed:
		_splash_start(w)
	elif w.state == 2:
		if w.prog < 1.0:
			w.prog = minf(w.prog + w.speed * (SPLASH_LATE if w.prog >= 0.5 else 1.0), 1.0)
		else:
			w.tasks.clear()
			w.state = 0
			w.events.append({kind = "end"})
	var splash: Transform3D = scene_inverse() * (w.splash as Transform3D)   # FUN_001682a8: x M^-1 of the instance motion
	for tk in w.tasks:
		match int(tk.kind):
			0: _ring_step(tk, w.prog, splash)
			1: _column_step(tk, w.prog, splash)
			3: _rings_step(tk, w.prog, splash)


## The target point (index 3 i + 2) of the shot: among the triples whose target is farther than 20 m from the eye, the two that lie
## nearest the view direction; one of them at random.  -1 without an effect object.
func _splash_target(w: Dictionary, camera: Transform3D) -> int:
	var best := [-1.0, -1.0]
	var idx := [-1, -1]
	var n := 0
	var fwd := -camera.basis.z
	for i in int(w.count):
		var p: Vector3 = w.src.points[3 * i + 2].pos
		if (p - camera.origin).length() <= SPLASH_NEAR:
			continue
		var z := fwd.dot((p - camera.origin).normalized())
		if best[0] < z:
			best = [z, best[0]]
			idx = [3 * i + 2, idx[0]]
			n += 1
		elif best[1] < z:
			best[1] = z
			idx[1] = 3 * i + 2
			n += 1
	if n == 0:
		return -1
	var k: int = idx[int(rng.taus_float() * mini(n, 2))]
	rng.taus_float()                    # the target's jitter, x and z: the shot overwrites it where it lands (FUN_00167ff0)
	rng.taus_float()
	return k


## FUN_00168350 state 1: the splash frame at the landing point, its size and speed, and the pieces on the records of slots 0..3.
func _splash_start(w: Dictionary) -> void:
	sounds.append([SPLASH_SOUND, w.at])
	w.splash = Transform3D(Basis.IDENTITY, w.at)
	var flip := 1.0 if rng.mrg_float() < 0.5 else -1.0
	var size := rng.mrg_float() * 0.29999998 + 0.75
	w.speed = 1.0 / ((size - 1.0) * SPLASH_SIZE_STEP + SPLASH_FRAMES)
	w.prog = 0.0
	w.tasks.clear()
	var s: Array = w.slots
	if s[0] != null:
		w.tasks.append({kind = 0, rec = s[0], size = size, spin = 0.0})
	for c in 2:
		if s[c + 1] != null:
			w.tasks.append({kind = 1, rec = s[c + 1], height = size * COLUMN_SIZE[c][0], radius = size * COLUMN_SIZE[c][1],
					spin = COLUMN_SPIN[c] * flip, delay = COLUMN_DELAY[c], end = COLUMN_END[c], weight = COLUMN_WEIGHT[c],
					angle = rng.mrg_float(), pd = 0.0, sprayed = false})
	if s[1] != null and s[3] != null:
		w.tasks.append({kind = 3, rec = s[3], spin = RINGS_SPIN * (1.0 if rng.libc_float() >= 0.5 else -1.0), delay = RINGS_DELAY,
				angle = rng.mrg_float(), tilt_x = rng.mrg_float(), tilt_z = rng.mrg_float()})
	w.state = 2


## The progress of a piece that starts at `delay` of the splash.
static func splash_delayed(p: float, delay: float) -> float:
	if delay <= 0.0:
		return p
	return 0.0 if p < delay else (p - delay) / (1.0 - delay)


## FUN_00165ff0 / FUN_00166010 (slot 0): ring k = int(7 p) turned k x 0.33 + its spin, x / z scaled by 7 p x 0.33 x size,
## weight 2 sqrt(pulse(2 p) cos(frac(7 p) / 4 turn)); element -1, no buffer flip.
func _ring_step(tk: Dictionary, p: float, splash: Transform3D) -> void:
	tk.spin += RING_SPIN
	var rec: Dictionary = tk.rec
	consts[rec.word] = [ring_weight(p)]
	var r7 := p * RING_COUNT
	var m := splash * Transform3D(rot_y(float(int(r7)) * RING_STEP + tk.spin), Vector3.ZERO)
	var k: float = r7 * RING_STEP * tk.size
	m.basis.x *= k
	m.basis.z *= k
	mem[int(arrays[rec.array]) - 0x40] = m


static func ring_weight(p: float) -> float:
	var f := fmod(p + p, 1.0)
	var env := f * 20.0 if f < RING_RISE else 1.0 - (f - RING_RISE) * 1.0526315
	var c := sin_t(fmod(p * RING_COUNT, 1.0) * 0.25 + 0.25)
	return 2.0 * sqrt(env * c) if env * c > 0.0 else 0.0


## FUN_00166af8 / FUN_00166b18 (slots 1, 2): a water column of three elements (bone 0's orientation, heights 16 / 10 / 0 x size,
## each scaled along the column and across), weight `(1 + cos)^1.5` in its second half; writes the current buffer, then flips.
func _column_step(tk: Dictionary, p: float, splash: Transform3D) -> void:
	tk.angle += tk.spin
	var rec: Dictionary = tk.rec
	var cur: int = arrays[rec.array]
	var root := splash * Transform3D(rot_y(tk.angle), Vector3.ZERO)
	var pd := splash_delayed(p, tk.delay)
	if pd > 0.0 and tk.pd == 0.0 and not tk.sprayed:     # FUN_00166b18: the spray task (0x4b2340) starts with the column
		tk.sprayed = true
		waves.events.append({kind = "spray", column = tk, origin = (waves.splash as Transform3D).origin})
	tk.pd = pd
	var c := column_curves(pd, tk.end, tk.radius)
	consts[rec.word] = [c.weight * tk.weight]
	mem[cur - 0x40] = root
	mem[cur + 0x80] = _scaled(root * Transform3D(rec.bind, Vector3(0, tk.height * COLUMN_TOP * c.f14, 0)), c.f14, c.r)
	mem[cur + 0x40] = _scaled(root * Transform3D(rec.bind, Vector3(0, tk.height * COLUMN_MID * c.f17, 0)), c.f17,
			c.s * 0.099999994 + c.r * 0.9)
	mem[cur] = _scaled(root * Transform3D(rec.bind, rec.bind_t), c.a * c.a, c.s * 0.25 + c.r * 0.75)
	_flip(rec)


## FUN_00166b18's curves of the delayed progress t: q (twice as fast in the first quarter), radius factor s (1, then down to
## `end`), a = sin(q / 2 turn), f14 / f17 the heights of the top and middle elements, weight.
static func column_curves(t: float, end: float, radius: float) -> Dictionary:
	var q := t + t if t < 0.25 else (t - 0.25) * 0.6666666 + 0.5
	var s := 1.0
	if q >= 0.5:
		s = end + sin_t((q - 0.5) * 0.5 + 0.25) * (1.0 - end)
	var a := sin_t(q * 0.5)
	var f14 := a
	var f17 := 0.0
	if q < 0.5:
		f17 = a * a * a
		f14 = sqrt(a) if a > 0.0 else 0.0
	elif a > 0.0:
		f17 = pow(a, 0.75)
	var weight := f14
	if q >= 0.5:
		var c := sin_t(q * 0.5 + 0.25) + 1.0
		weight = pow(c, 1.5) if c > 0.0 else 0.0
	return {q = q, s = s, r = s * radius, a = a, f14 = f14, f17 = f17, weight = weight}


## FUN_00167200 / FUN_001674c8 (slot 3): five rings (FUN_001672b0 curves) under a slowly tilting, turning root.
func _rings_step(tk: Dictionary, p: float, splash: Transform3D) -> void:
	tk.angle += tk.spin
	tk.tilt_z = fmod(tk.tilt_z + RINGS_WOBBLE[1], 1.0)
	tk.tilt_x = fmod(tk.tilt_x + RINGS_WOBBLE[0], 1.0)
	var rec: Dictionary = tk.rec
	var cur: int = arrays[rec.array]
	var r := Basis(Vector3.RIGHT, sin_t(tk.tilt_x) * RINGS_TILT * TAU) * Basis(Vector3.BACK, sin_t(tk.tilt_z) * RINGS_TILT * TAU) \
			* rot_y(tk.angle)
	var root := splash * Transform3D(r, Vector3.ZERO)
	mem[cur - 0x40] = root
	var t := splash_delayed(p, tk.delay)
	for e in 5:
		var c: Array = RINGS[e]
		var o := rings_curve(t, c[0], c[1], c[2], c[3])
		if e == 0:
			consts[rec.word] = [o.weight]
		mem[cur + 0x40 * (4 - e)] = _scaled(root * Transform3D(rec.bind, Vector3(0, o.h, 0)), 1.0, o.s)
	_flip(rec)


## FUN_001672b0(t, exponent, height, start radius, end radius) -> {h, s, weight}: up to t = 0.123 the ring rises (half a sine)
## and widens to 0.25..1 x start; then it sinks (exponent) and widens toward the end radius; weight only for exponent != 1.
static func rings_curve(t: float, ex: float, height: float, s0: float, s1: float) -> Dictionary:
	if t < RINGS_KNEE:
		var f := (sin_t(t * 4.0650406 - 0.25) + 1.0) * 0.5
		return {h = height * f, s = (f * 0.75 + 0.25) * s0, weight = pow(f, 0.765) if ex != 1.0 and f > 0.0 else 0.0}
	var u := (t - RINGS_KNEE) * 1.1402508
	var g := (sin_t(u * 0.5 + 0.25) + 1.0) * 0.5
	var h := height * g
	var wt := 0.0
	if ex != 1.0:
		h = height * pow(g, ex) if g > 0.0 else 0.0
		wt = pow(g, 4.321012) if g > 0.0 else 0.0
	return {h = h, s = s0 + (s1 - s0) * sin_t(u * 0.25), weight = wt}


## FUN_00102440: scale the matrix's rows 0, 1, 2 (the local axes) by (sx, sr, sr).
static func _scaled(m: Transform3D, sx: float, sr: float) -> Transform3D:
	m.basis.x *= sx
	m.basis.y *= sr
	m.basis.z *= sr
	return m


## The double buffer of a splash piece: the matrices go to `current`, which then moves to the other buffer (drawn a frame late).
func _flip(rec: Dictionary) -> void:
	rec.flip ^= 1
	arrays[rec.array] = rec.end if rec.flip else rec.base


# ------------------------------------------------------------------------------------------------ gimmick type 10
const FLOCK_SPEED := [0.039999999, 0.030999998, 0.054999996, 0.026999997, 0.035999995]    # DAT_003dd350 (m / frame)
const FLOCK_TURN := [0.024999999, 0.036111109, 0.016666666, 0.047222219, 0.0083333328]     # DAT_003dd368 (turns / frame)
const FLOCK_RADIUS := 7.0               # FUN_00168d60: centre (0, 0, 0) and radius 7 without points
const FLOCK_START := 0.95
const FLOCK_GAIT := 1.4705882           # 25 / 17: gait phase rate per speed
const FLOCK_RETARGET := 0.0027777774    # chance of a new wander target per frame x turn speed^-1
const FLOCK_CRY := 0xca
const FLOCK_CRY_D := 0xd0
const FLOCK_CRY_STAGE := 0xd
const FLOCK_BUMP := 0.24                # two animals nearer than this push each other
const FLOCK_SEE := 0.78                 # cos: another animal ahead
const FLOCK_FIGHTER_SEE := 0.75
const FLOCK_PECK := [15, 19, 21, 22]    # 0x4c0230: fighter bone slots that scare an animal within ...
const FLOCK_PECK_R := [0.32999998, 0.32999998, 0.49999997, 0.49999997]   # ... these radii (0x4c0238)
const FLOCK_VOLDO := 5                  # FUN_001690f0 prefers fighter id 5
# FUN_00169918's smokes (FUN_0029f158 [B03 FUN_0029eba0]; the third argument 1.0 = the sprite's +0x38, unused by the billboard):
const FLOCK_DUST_LIFE := 60.0           # the bump's dust (FUN_0029ee28 [B03 FUN_0029e870](0.1, 1.0): life 60, white) and the
const FLOCK_BUMP_DUST := 0.099999994    #   way back's (0x3da3d70a, colour DAT_00522a80)
const FLOCK_OUT_DUST := 0.079999998
const FLOCK_OUT_COLOUR := Color(1.0, 1.0, 1.0, 0.59999996)
const FLOCK_PECK_LIFE := 90.0           # a scare's puff: feet 0x3d8f5c28, weapons 0x3db851eb, colour DAT_00522a70
const FLOCK_PECK_DUST := [0.069999993, 0.069999993, 0.089999996, 0.089999996]
const FLOCK_PECK_COLOUR := Color(1.0, 0.75, 0.75, 0.59999996)
## FUN_001698f0 pose scripts (pose = clip frame, frames to reach it); a byte >= 0x80 restarts at byte 1 with pose
## `byte 0 + (b - 255) x 2` (0xff: the first pose, 0xfd: pose 0 for these scripts)
const SCRIPT_IDLE := [4, 4, 5, 5, 0xff]                                 # 0x3dd318
const SCRIPT_WALK := [4, 13, 5, 5, 4, 4, 5, 5, 0xfd]                    # 0x3dd320
const SCRIPT_TROT := [1, 11, 2, 20, 1, 16, 2, 10, 1, 10, 0xff]          # 0x3dd330
const SCRIPT_RUN := [1, 11, 2, 6, 1, 6, 2, 6, 0xfd]                     # 0x3dd340


## FUN_00168d60 per record (load order; the game's list is newest first, +0x13c = the number of older animals).
func _init_flock(list: Array) -> void:
	var k := 0
	for r in list:
		var c0: Dictionary = r.clips[0]
		var clip := {"frames": int(c0.frames), "flags": int(c0.flags), "stored": int(c0.stored), "slots": int(c0.slots),
				"poses": Marshalls.base64_to_raw(c0.poses).to_float32_array()}
		var pts: Array = r.points
		var centre := Vector3.ZERO
		var radius := FLOCK_RADIUS
		if pts.size() >= 2:
			centre = Vector3(pts[0][0], pts[0][1], pts[0][2])
			radius = float(pts[1][0])
		var a := rng.pm_float()
		var d := radius * FLOCK_START * rng.pm_float()
		var heading := rng.taus_float()
		var speed: float = r.a
		var turn: float = r.b
		if speed == 0.0 or turn == 0.0:
			speed = FLOCK_SPEED[k % 5]
			turn = FLOCK_TURN[k % 5]
		var gait := speed * FLOCK_GAIT
		var an := {array = int(r.array), base = int(r.base), end = int(r.end), n = int(r.nbones), bones = r.bones, clip = clip,
				index = k, centre = centre, radius = radius, pos = centre + Vector3(sin_t(a) * d, 0.0, cos_t(a) * d),
				heading = heading, dir = Vector3.ZERO, step = Vector3.ZERO, push = Vector3.ZERO, push_y = 0.0, bump = 0.0,
				speed = speed, base_speed = speed, turn = turn, gait_rate = gait * 0.5, gait_rand = gait, retarget = FLOCK_RETARGET / turn,
				state = 0, moving = false, target = Vector3.ZERO, twist = 0.0, last = 0.0, wander = 0.0, follow = -1.0,
				follow_f = null, gait_t = -1.0, counter = 0, script = SCRIPT_IDLE, sp = 0, t = 1.0, rate = 0.0625,
				pose = 0, pose_old = 0, flip = 0, sel = 0, buf = [-0x2000000 - 0x10000 * k, -0x2008000 - 0x10000 * k]}
		flock.push_front(an)
		k += 1


static func cos_t(x: float) -> float:
	return cos(x * TAU)


## FUN_00169918's smoke at the animal's position with its last step (+0xa0) as the velocity; the host adds the floor's surface
## class under it (FUN_001bf6f8 [B03]) and spawns it (FighterFx.spawn).
func _flock_smoke(an: Dictionary, s: float, life: float, colour: Color) -> void:
	smokes.append({s = s, life = life, p = an.pos, v = an.step, colour = colour})


## FUN_00169918's sound (+0x154: 0xd0 on stage 0xd, else 0xca; FUN_00169e70) at the animal.
func _flock_cry(an: Dictionary) -> void:
	sounds.append([FLOCK_CRY_D if stage_id == FLOCK_CRY_STAGE else FLOCK_CRY, an.pos])


## FUN_00169918: one frame of an animal.
func _run_animal(an: Dictionary, camera: Transform3D) -> void:
	var base: float = an.base_speed
	var pecked := false
	var puffed := false                 # one smoke a frame (iStack_c8): the bump's or the scare's (with the sound), else the way back's
	var seen := false
	var outside := false
	if (flock_frame & 1) == (an.index & 1):
		_wander_target(an, camera, false)
		if an.state == 0:
			for o in flock:
				if o == an:
					continue
				var d: Vector3 = o.pos - an.pos
				var n: Vector3 = d.normalized()
				var facing: float = n.dot(an.dir)
				var dist: float = d.length()
				if an.bump <= 0.0 and dist < FLOCK_BUMP and facing > 0.0:
					var k: float = (0.48 - dist) * (-2.0 - rng.pm_float()) * 0.049999997
					an.push = an.dir * k
					an.push_y = 0.029999999 * k
					an.bump = 1.0
					an.speed *= 0.32999998
					if o.bump <= 0.0:
						o.push = an.push * -1.125
						o.push_y = an.push_y * -1.125
						o.bump = 1.0
						o.speed *= 0.5
						if not puffed:
							puffed = true
							_flock_smoke(an, FLOCK_BUMP_DUST, FLOCK_DUST_LIFE, Color.WHITE)
							_flock_cry(an)
				if facing > FLOCK_SEE and dist < base * 40.0:
					seen = true
					if an.state == 0:
						an.target = o.pos
						an.state = 3
						if rng.pm_float() > 0.32999998:
							_script(an, SCRIPT_TROT)
					break
		if an.bump <= 0.0 and an.state == 0 and not seen:
			for f in fighters:
				if seen:
					break
				if not f.active:
					continue
				var body: Vector3 = f.body
				var d: Vector3 = Vector3(body.x, 0.0, body.z) - an.pos
				var n: Vector3 = d.normalized()
				var dist: float = d.length()
				if dist < 3.0 or (dist < 4.0 and rng.taus_float() < 0.125):
					base = 0.059999999
					if n.dot(an.dir) > FLOCK_FIGHTER_SEE:
						seen = true
						if an.state == 0:
							an.target = body
							an.state = 3
							if rng.pm_float() > 0.32999998:
								_script(an, SCRIPT_TROT)
				if dist < 2.0 and an.bump <= 0.0 and not pecked and f.bones.size() == FLOCK_PECK.size():
					for k in FLOCK_PECK.size():
						var bm: Transform3D = f.bones[k]
						var p := bm.origin if k < 2 else bm * Vector3(0.5, 0, 0)
						var lim := 0.64 if k < 2 else 0.99999994
						var d2: Vector3 = p - an.pos
						var dd: float = d2.length()
						if dd < FLOCK_PECK_R[k]:
							var away := Vector3(-d2.x, 0.0, -d2.z).normalized()
							seen = true
							an.target = Vector3(p.x - 4.0 * away.x, 0.0, p.z - 4.0 * away.z)
							an.push = away * ((lim - dd) * -0.099999994)
							an.push_y = 0.079999998 * ((lim - dd) * -0.099999994)
							an.bump = 1.0
							an.state = 4
							_script(an, SCRIPT_RUN)
							an.twist = 1.0
							pecked = true
							if not puffed:
								puffed = true
								_flock_smoke(an, FLOCK_PECK_DUST[k], FLOCK_PECK_LIFE, FLOCK_PECK_COLOUR)
								_flock_cry(an)
							break
	if (an.pos - an.centre).length() > an.radius:
		outside = true
		if an.state != 1:
			var a := rng.taus_float()
			var k: float = rng.taus_float() * an.radius * 0.5
			an.target = an.centre + Vector3(sin_t(a) * k, 0.0, cos_t(a) * k)
			an.state = 1
			_script(an, SCRIPT_TROT)
			if not puffed:
				_flock_smoke(an, FLOCK_OUT_DUST, FLOCK_DUST_LIFE, FLOCK_OUT_COLOUR)
	if an.bump > 0.0:
		an.pos += an.push
		an.pos.y = an.push_y
		an.push *= 0.95
		an.push_y *= 0.95
		an.bump -= 0.049999997
		if an.bump <= 0.0:
			an.pos.y = 0.0
	if an.twist > 0.0:
		an.twist = maxf(an.twist - (0.043478258 - rng.libc_float() * 0.043478258), 0.0)
	var to: Vector3 = (an.target - an.pos).normalized()
	var ang: float = atan2(to.x, to.z) / TAU - an.heading
	var step := 0.0
	var a_abs := 0.0
	var turn: float = an.turn
	match int(an.state):
		1:
			a_abs = absf(ang)
			step = a_abs * 0.125
			if a_abs > 0.083333328:
				step += rng.taus_float() * turn
				an.speed = base * 0.19999999
			else:
				an.speed = base * 0.3333333
			an.moving = true
			if (ang > 0.0 and an.last < 0.0) or (ang < 0.0 and an.last > 0.0) or a_abs < turn * 1.25:
				an.state = 2
				_script(an, SCRIPT_WALK)
		3, 4:
			ang += -0.32999998 if ang > 0.0 else 0.32999998
			a_abs = absf(ang)
			if an.state == 4:
				step = turn * 3.0 + 0.027777776
			elif not seen or an.speed <= 0.010999999:
				step = (turn + rng.taus_float() * turn) * 0.25
			else:
				an.speed *= 0.86999995
				step = a_abs * 0.125 + rng.taus_float() * turn
			if not seen:
				an.wander += rng.libc_float()
				if an.speed < base:
					an.speed += 0.00049999997
				if an.wander > 3.0:
					an.state = 0
					_script(an, SCRIPT_WALK)
					_wander_target(an, camera, true)
			else:
				an.wander = 0.0
				an.moving = true
		_:
			if an.state != 0 and not outside:
				an.state = 0
			an.moving = false
			step = turn * 0.14999999
			step += step * rng.taus_float()
			if base <= an.speed:
				an.speed = base
			else:
				an.speed = base * 0.5 + an.speed * 0.5
			a_abs = absf(ang)
	if turn < a_abs:
		an.moving = true
		ang = clampf(ang, -step, step)
	an.last = ang
	an.heading += ang
	an.gait_t = fmod(an.gait_t + an.gait_rate + an.gait_rand * rng.pm_float(), 1.0)
	if an.gait_t < 0.0:
		an.gait_t += 1.0
	var g: float = an.gait_t * 0.5
	if g < 0.25 and g > 0.0:
		g = sqrt(g)
	an.dir = Vector3(sin_t(an.heading), 0.0, cos_t(an.heading))
	an.step = an.dir * (an.speed * (sin_t(g) * 0.59999996 + 0.39999998))   # +0xa0 (FUN_00102ed0)
	an.pos += an.step
	_animal_pose(an)


## FUN_001692a8: the wander target (state 0: follow a chosen fighter for a while, or now and then a point 4..20 m ahead of the
## camera within the circle, else a point in the circle; between, a small jitter every 8 frames); other states jitter it.
func _wander_target(an: Dictionary, camera: Transform3D, force: bool) -> void:
	if an.state == 0:
		if an.follow_f != null:
			var b: Vector3 = an.follow_f.body
			an.target = Vector3(b.x, 0.0, b.z)
			an.follow -= an.speed * 0.015625
			if an.follow < 0.0:
				an.follow_f = null
			return
		if rng.taus_float() < 0.01:
			_pick_fighter(an)
		if force or rng.taus_float() < an.retarget:
			var p := Vector3.ZERO
			for i in 5:
				var d := rng.pm_float() * 16.0 + 4.0
				var a := rng.pm_float() * 0.111111104 - 0.055555552
				p = camera * Vector3(-sin_t(a) * d, 0.0, -cos_t(a) * d)  # engine view (x, z) = Godot view (-x, -z)
				p.y = 0.0
				an.target = p
				if (p - an.centre).length() <= an.radius:
					return
			var b: float = rng.pm_float() * an.radius
			var c := rng.pm_float()
			an.target = an.centre + Vector3(sin_t(c) * b, 0.0, cos_t(c) * b)
			return
		an.counter = (an.counter + 1) & 7
		if an.counter != an.index:
			return
		an.target.x += rng.pm_float() * 0.5 - 0.25
		an.target.z += rng.pm_float() * 0.5 - 0.25
	elif rng.taus_float() < an.retarget:
		an.target.x += rng.pm_float() * 0.25 - 0.125
		an.target.z += rng.pm_float() * 0.25 - 0.125


## FUN_001690f0: follow a fighter: half the time one of the Voldos (not the one followed last, at even odds), else half the time
## any fighter on screen.
func _pick_fighter(an: Dictionary) -> void:
	var all := []
	var voldo := []
	for f in fighters:
		if not f.active:
			continue
		all.append(f)
		if int(f.id) == FLOCK_VOLDO and not (f == an.follow_f and rng.mrg_float() >= 0.5):
			voldo.append(f)
	if not voldo.is_empty() and rng.mrg_float() < 0.5:
		an.follow = 1.0
		an.follow_f = voldo[int(voldo.size() * rng.mrg_float())]
	elif not all.is_empty() and rng.mrg_float() < 0.5:
		an.follow = 1.0
		an.follow_f = all[int(all.size() * rng.mrg_float())]
	else:
		an.follow_f = null


func _script(an: Dictionary, sc: Array) -> void:
	an.script = sc
	an.sp = 0


## FUN_001695d0: at each key of the pose script the new pose (clip frame) is sampled into one buffer under the root turn
## (and, while moving, the old pose again under the new turn into the other); between keys the output blends from the new pose
## (t = 0) to the old one (t = 1; FUN_00101938) and stands at the animal's position.
func _animal_pose(an: Dictionary) -> void:
	var resample: bool = an.moving
	if an.t >= 1.0:
		an.t -= float(int(an.t))
		var sc: Array = an.script
		var pose: int = sc[an.sp]
		an.sp += 1
		if pose & 0x80:
			pose = int(sc[0]) + (pose - 0xff) * 2
			an.sp = 1
		var frames: int = sc[an.sp]
		an.sp += 1
		if pose < 0 or pose >= int(an.clip.frames):
			pose = 0
		an.pose_old = an.pose
		an.pose = pose
		an.sel ^= 1
		an.rate = 1.0 / float(frames)
		resample = true
	var p: int = an.buf[an.sel]
	var q: int = an.buf[an.sel ^ 1]
	if resample:
		var root := Transform3D(rot_y(an.heading + an.twist), Vector3.ZERO)
		mem[p] = root
		_sample(an.clip, float(an.pose), p + 0x40, an.bones)
		if an.moving:
			mem[q] = root
			_sample(an.clip, float(an.pose_old), q + 0x40, an.bones)
	an.flip ^= 1
	var cur: int = an.end if an.flip else an.base
	arrays[an.array] = cur
	for j in an.n:
		var m := mat_blend(an.t, mem.get(p + 0x40 * (j + 1), Transform3D.IDENTITY), mem.get(q + 0x40 * (j + 1), Transform3D.IDENTITY))
		m.origin += an.pos
		mem[cur + 0x40 * j] = m
	an.t += an.rate


## FUN_00101938: rows 0, 1 and the translation blended from a (t = 0) to b (t = 1); row 2 = row 0 x row 1, row 1 rebuilt as
## row 2 x row 0, all three normalised.
static func mat_blend(t: float, a: Transform3D, b: Transform3D) -> Transform3D:
	var x := a.basis.x.lerp(b.basis.x, t)
	var y := a.basis.y.lerp(b.basis.y, t)
	var z := x.cross(y)
	var xn := x.normalized()
	return Transform3D(Basis(xn, z.cross(xn).normalized(), z.normalized()), a.origin.lerp(b.origin, t))


# ------------------------------------------------------------------------------------------------ gimmick type 16
## FUN_0028add8 / FUN_0028ae20 (motion-script commands 0x1395 / 0x1396 in context 2): switch the type 16 players of id `id`
## (record byte 5) on or off.  No fighter's script issues either command, so in a bout they keep their file pose [C data].
func switch_players(id: int, on: bool) -> void:
	for pl in players:
		if pl.switched and int(pl.variant) == id:
			pl.on = on


## FUN_0028ae68: set the frame of the type 16 players of `id`; a negative or too large frame selects the first clip's frame count.
func seek_players(id: int, frame: float) -> void:
	for pl in players:
		if pl.switched and int(pl.variant) == id:
			var n := float(int((pl.clips[0] as Dictionary).frames))
			pl.frame = n if frame < 0.0 or frame > n else frame


# ------------------------------------------------------------------------------------------------ gimmick type 9
## FUN_00170fd0: element 2k at fighter 1's root (x, z) and the record's height, 2k + 1 at fighter 2's; the diagonal is 1 while the
## fighter takes part (+0x2340 and +0x2334), else 0, and so are the model table's words 2 / 3 (draw weights).
func _run_marks(mk: Dictionary) -> void:
	var cur: int = arrays.get(int(mk.array), 0)
	var words: Array = mk.words
	var at := []
	var s := []
	for k in 2:
		var f: Dictionary = fighters[k] if k < fighters.size() else {}
		var on: bool = f.get("active", false)
		s.append(1.0 if on else 0.0)
		var r: Vector3 = f.get("root", Vector3.ZERO)
		at.append(Vector3(r.x, float(mk.height), r.z))
		if k < words.size():
			consts[int(words[k])] = [s[k]]
	for i in int(mk.pairs):
		for k in 2:
			var a := cur + 0x40 * (2 * i + k)
			var m: Transform3D = mem.get(a, Transform3D.IDENTITY)
			m.basis.x.x = s[k]
			m.basis.y.y = s[k]
			m.basis.z.z = s[k]
			m.origin = at[k]
			mem[a] = m


# ------------------------------------------------------------------------------------------------ gimmick type 8 (debris)
const BREAK_GROUPS := 4                 # FUN_00170628: four groups of up to 3 pieces per level 0..2
const BREAK_PER_LEVEL := 3
const BREAK_SOLID := 0x28               # FUN_00170528: up to 40 pieces of level >= 3
const DEBRIS_SPIN := 0.0019999999       # FUN_0016f648: spin = speed x power x 0.002 (turns a frame)
const DEBRIS_STAY := 120                # FUN_001700e8: a level-2 mark counts 120 frames down while far (> 15 m) or out of view
const DEBRIS_FAR := 225.0
const DEBRIS_VIEW := 0.79999995
const DEBRIS_BOUNCES := 2
const DEBRIS_BOUNCE_SPIN := 0.79999995   # FUN_0016fda0: the spin angle after a bounce over the one before


## FUN_00170570 / FUN_00170480 / FUN_00170528: pieces of levels 0..2 join their group (weight 0), level >= 3 weight a.
func _init_breakables(list: Array) -> void:
	var groups := {}
	var solid := []
	for r in list:
		var pc := {array = int(r.array), base = int(r.base), end = int(r.end), word = int(r.weight_word), n = int(r.nbones),
				a = float(r.a), b = float(r.b), pos = Vector3(r.pos[0], r.pos[1], r.pos[2]), time = float(r.time),
				speed = float(r.speed), points = r.points, bones = r.bones, group = int(r.group), level = int(r.level), task = null}
		if pc.level < 3:
			if not groups.has(pc.group) and groups.size() >= BREAK_GROUPS:
				continue
			var g: Dictionary = groups.get_or_add(pc.group, {levels = [[], [], []], rr = [0, 0, 0]})
			if g.levels[pc.level].size() < BREAK_PER_LEVEL:
				g.levels[pc.level].append(pc)
				consts[pc.word] = [0.0]
		elif solid.size() < BREAK_SOLID:
			solid.append(pc)
			consts[pc.word] = [pc.a]
	if not groups.is_empty() or not solid.is_empty():
		breakables = {groups = groups, solid = solid, debris = []}


## FUN_00170760: a hit of `power` at `at` on group `group`: the next piece of each level breaks (a new debris task replaces the
## one it had), level >= 3 pieces of the group within their radius take weight b. -> true when something broke (sound 0x10).
func break_group(group: int, at: Vector3, power := 1.0, camera := Transform3D.IDENTITY) -> bool:
	if breakables.is_empty():
		return false
	var hit := false
	var g: Dictionary = breakables.groups.get(group, {})
	if not g.is_empty():
		for lv in 3:
			var ps: Array = g.levels[lv]
			if ps.is_empty():
				continue
			var pc: Dictionary = ps[g.rr[lv]]
			if pc.task != null:
				breakables.debris.erase(pc.task)
			pc.task = _debris_start(pc, at, power, camera)
			breakables.debris.append(pc.task)
			g.rr[lv] = (g.rr[lv] + 1) % ps.size()
			hit = true
	for pc in breakables.solid:
		if pc.group == group and consts[pc.word][0] != pc.b and (pc.pos as Vector3).distance_squared_to(at) <= pc.speed * pc.speed:
			consts[pc.word] = [pc.b]
			hit = true
	return hit


## FUN_00170bd0 (round start): every debris task ends, pieces of levels 0..2 hide, level >= 3 back to weight a.
func reset_breakables() -> void:
	if breakables.is_empty():
		return
	breakables.debris.clear()
	for g in breakables.groups.values():
		g.rr = [0, 0, 0]
		for ps in g.levels:
			for pc in ps:
				pc.task = null
				consts[pc.word] = [0.0]
	for pc in breakables.solid:
		consts[pc.word] = [pc.a]


## FUN_0016f5c0: the stage's factor on the life and the delay of its flying pieces (levels 0 and 1).
static func debris_life(id: int, layout: int) -> float:
	match id:
		9:
			return 0.59999996
		0xa:
			return 0.79999995 if layout == 0 else 0.75
		0x11, 0x12, 0x19:
			return 0.75
	return 1.0


## FUN_0016f648 (levels 0, 1; FUN_0016fd48 adds the floor) and FUN_001700e8 (level 2): the task of a breaking piece.
func _debris_start(pc: Dictionary, at: Vector3, power: float, camera: Transform3D) -> Dictionary:
	var t := {piece = pc, level = pc.level, alpha = 1.0, delay = 0.0, flip = 0, time = 0.0, done = false}
	consts[pc.word] = [1.0]
	if pc.level == 2:                   # a mark at the hit, turned at random about y, scaled by the power
		t.stay = DEBRIS_STAY
		t.at = at
		var cur: int = arrays.get(pc.array, pc.base)
		mem[cur - 0x40] = Transform3D(euler(0.0, rng.mt_float(), 0.0).scaled(Vector3.ONE * power), at)
		return t
	var dt := 1.0 / 59.94
	var life := debris_life(stage_id, stage_layout)
	var time: float = pc.time * life * power
	t.rate = dt / time if time != 0.0 else 1.0
	t.gravity = pc.b
	t.floor = pc.a * power
	t.power = power
	var spin: float = pc.speed * power * DEBRIS_SPIN
	var up := Vector3.UP
	var face := Basis.IDENTITY
	var pts: Array = pc.points
	if pts.size() > 0:
		up = Vector3(pts[0][0], pts[0][1], pts[0][2]) - (pc.pos as Vector3)
		if pts.size() > 1:
			t.delay = float(pts[1][0]) * life * power
			if float(pts[1][1]) >= 1.0:   # the pieces' offsets turned toward the eye
				var e := camera.origin - at
				face = rot_y(-atan2(e.z, e.x) / TAU)
	t.bones = []
	for b in pc.bones:
		var bind := _bone_basis(b)
		var off := face * Vector3(b[4], b[5], b[6])
		var axis := Vector3(rng.mt_float() - 0.5, rng.mt_float() - 0.5, rng.mt_float() - 0.5).normalized()
		var a: float = spin * (rng.mt_float() * 0.19999999 + 0.9) * (1.0 if rng.mt_float() > 0.5 else -1.0)
		var dir := (off - (pc.pos as Vector3) + up).normalized()
		t.bones.append({q = bind.get_rotation_quaternion(), spin = Quaternion(axis, a * TAU), spin_a = absf(a),
				start = off + at, v = dir * (pc.speed * power * (rng.mt_float() * 0.39999998 + 0.79999995)), bounces = 0, tb = 0.0})
	return t


## A piece's quaternion as the game's rows (FUN_00101dd0), which do not normalise it.
static func _quat_rows(q: Quaternion) -> Basis:
	return HelperBones.quat_basis(Vector4(q.x, q.y, q.z, q.w), false)


## The turn a bounce leaves a piece with (FUN_0016fda0 on FUN_001009b8, FUN_00102ed0 and FUN_00100438), `angle` in turns the one before
## and `next` the one after it.  The game takes the old turn's own xyz x the sine of its half angle for the axis, where the unit axis
## would be xyz / sine: xyz comes out tiny and w stays below 1, so a piece all but stops turning at its first bounce, and its
## quaternion shrinks from then on [C capture].
static func bounce_spin(spin: Quaternion, angle: float, next: float) -> Quaternion:
	var k := sin(angle * PI) * sin(next * PI)
	return Quaternion(spin.x * k, spin.y * k, spin.z * k, cos(next * PI))


## FUN_0016fb48 (level 0), FUN_0016fda0 (level 1: bounces on the floor, at most twice, the spin by `bounce_spin`) and
## FUN_00170208 (level 2: stays while near and in view, then fades over a second), every debris task, one frame.
func _run_debris(dt: float, camera: Transform3D) -> void:
	for t in breakables.debris.duplicate():
		var pc: Dictionary = t.piece
		if t.level == 2:
			if t.stay > 0:
				if (t.at as Vector3).distance_squared_to(camera.origin) > DEBRIS_FAR:
					t.stay -= 1
				if (-camera.basis.z).dot(((t.at as Vector3) - camera.origin).normalized()) < DEBRIS_VIEW:
					t.stay -= 1
			if t.stay <= 0:
				t.alpha -= 1.0 / 60.0
				if t.alpha <= 0.0:
					t.alpha = 0.0
					t.done = true
			consts[pc.word] = [t.alpha]
		else:
			t.flip ^= 1
			var cur: int = pc.end if t.flip else pc.base
			var prev: int = pc.base if t.flip else pc.end
			arrays[pc.array] = cur
			for j in t.bones.size():
				var b: Dictionary = t.bones[j]
				var tm: float = t.time if t.level == 0 else b.tb
				if t.level == 1 and b.bounces >= DEBRIS_BOUNCES:
					mem[cur + 0x40 * j] = mem.get(prev + 0x40 * j, Transform3D.IDENTITY)
					continue
				var p: Vector3 = (b.v as Vector3) * tm + (b.start as Vector3) - Vector3(0, t.gravity * 0.5 * tm * tm, 0)
				b.q = (b.q as Quaternion) * (b.spin as Quaternion)
				if t.level == 1:
					if b.v.y < t.gravity * tm and p.y < t.floor:
						b.v.y = t.gravity * tm - b.v.y
						b.v *= 0.5
						b.bounces += 1
						p.y = t.floor
						b.start = p
						b.tb = 0.0
						var angle: float = b.spin_a
						b.spin_a *= DEBRIS_BOUNCE_SPIN
						b.spin = bounce_spin(b.spin, angle, b.spin_a)
					mem[cur + 0x40 * j] = Transform3D(_quat_rows(b.q).scaled(Vector3.ONE * t.power), p)
					b.tb += dt
				else:
					mem[cur + 0x40 * j] = Transform3D(_quat_rows(b.q), p)
			if t.delay > 0.0:
				t.delay -= dt
			else:
				t.alpha -= t.rate
				if t.alpha <= 0.0:
					t.alpha = 0.0
					t.done = true
			consts[pc.word] = [t.alpha * t.alpha if t.level == 0 else t.alpha]
			t.time += dt
		if t.done:
			breakables.debris.erase(t)
			pc.task = null
