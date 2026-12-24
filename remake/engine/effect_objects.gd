class_name EffectObjects
extends RefCounted
## The hit effects' own task objects on the shared effect group 2 (docs/formats/motion-commands.md 5 "The shock wave" /
## "The spark mesh"; B03 addresses, A10 = B03 + 0x4e8; [C code] unless marked; the pieces' updates equal the attract's
## captures bit for bit, tests/test_effect_capture.gd):
## * The shock wave FUN_002ab300 (`wave_frame`, `wave`; task `SHEfShWa`, class 0x4b6228, life 10): the hit direction
##   turned into the frame that faces the opponent (`atan2(-d.z, d.x)` of d = opponent - fighter (+0x4420), the rows of the
##   turn about y by 1 - (yaw + 1/2), FUN_001012b0), its pitch `atan2(y, z)` kept off the horizontal (below -3/8 -> -3/8,
##   within +-1/8 -> 1/8, above 3/8 -> 3/8); the caller's point moves 1/4 along that turned direction (in place: the sparks,
##   the light and the burst of codes 1 / 9 start there [quirk]); the wave's matrix = Euler (pitch, yaw + 1/2, 0)
##   (FUN_00101638) at the moved point.  Parameters: white, alpha 1/2, ALPHA 0x48, radius 0.75, growth 0.2 a frame, speed
##   0.01 along its x axis, thickness 1/2 (clamped to [0, 0.75]), life 10, sprite 0x2a (HIT COLOR NORMAL) / 0x30 (MILD).
## * Its init FUN_002acd20 makes six pieces (`SHEfSWSO`): one of each draw class 0x4b6138 (the cone up) / 0x4b6048 (the
##   cone down) on the wave's matrix, then four whose rotation is the wave's after a turn of +-1/32 about x / z
##   (FUN_00101110: the tilt in the local frame) with radius and growth x 0.75 and half the alpha.
## * A piece's init FUN_002add58 takes 10 vertices of 0x40 bytes (st, position, colour, -) from the effect vertex pool
##   (FUN_0020b140; none: the piece ends), FUN_002adf58 sets st (1, 1), position (0, 0, 0, 1), the colour, then the UVs
##   (thickness >= 1/4: FUN_002ae198, else FUN_002ae0a8) and the alpha 0 of the back vertices 1, 2, 8, 9 (FUN_002ae8f8 /
##   FUN_002ae8d0).  Its update FUN_002ae2c8: life -= dt (none left: it ends), the translation += (speed, 0, 0) by the
##   rotation, radius += growth, then the shape (FUN_002ae600 / FUN_002aef20 by class; thin: FUN_002ae448) and the alpha
##   of vertices 0 and 3 .. 7 = alpha x (1 - sin(1/4 left / total + 1/4)) (FUN_002ae9b0 / FUN_002ae920).
## * The draw (task flags 0x309: draw type 9 = FUN_00113388): one triangle fan of the 10 vertices (record +0x5b = 0x0d: GS
##   PRIM 5 with Gouraud, +0x54 textured and blended), through the piece's matrix (+0x5d = 1, +0x60 -> +0x80) and the
##   view-projection; ALPHA 0x48 = Cs As + Cd.  The shape for thickness t >= 1/4 with k = tan(1/4 - t/2 turn) (0 for the
##   wave's 1/2) and r the radius: centre (0, 0.05, 0) (the cone down: -0.05, the rim's y +0.025), rim y -0.025 at
##   (-0.1 r, 0), (r k - 0.05 r, r), (r k, r), (r, r), (r, 0), (r, -r), (r k, -r), (r k - 0.05 r, -r), (-0.1 r, 0); UVs
##   (1, 1) at the centre and the two back points, (1 - k', 0) .. with k' = 1 - tan: (k', 0), (k', 0), (0, 0), (0, 1),
##   (0, 0), (k', 0), (k', 0): the sprite's quarter sheet (its (1, 1) corner the centre) mirrored over the front half
##   square, the back sliver fading to 0.  The vertex pool's other users and its exhaustion are not modelled [L].
## * The spark mesh FUN_002a5740 (`mesh`, task `SHEfSpMe`, class 0x4b5df8; from code 3, FUN_00212ed0): base velocity =
##   the caller's direction x -0.0005 (in place: the code's bursts 0x34 / 0x35 get the scaled direction [quirk]); sprite
##   0x2f, white, ALPHA 0x48, size 0.025, speed 0.1, life 40.  Its init FUN_002a5858 makes 15 pieces (`SHEfSMMe`, class
##   0x4b5dc8, task flags 0x305: draw type 5 world billboards on the UV table 0x43a020 = 2 x 2 cells): f = 0.25 r + 0.75,
##   the point + ((r - 0.5) 0.4) per axis, the velocity (sin, 3 r - 1, cos) of i / 15 turns normalised x speed x f + base,
##   size x f, turn rate (0.5 r + 0.5) x 0.1, life x (0.5 r + 0.5), cell rand & 3; the piece's init FUN_002a5f10 a random
##   turn.  Update FUN_002a5f50: life -= dt (none left: it ends), turn += rate, vy -= 0.003, position += velocity; below
##   the floor FUN_001c28b0 + size while falling: rate x 0.8, vy = -vy (0.875 r + 0.25), y = that floor.  r = libc `rand`
##   (FUN_00154d30 / FUN_00154740), the bout's generator in the viewer (`rng`: the game's one libc state).
## * FUN_00212490's own spark mesh for the defender's fighter id 0x31 (the same class with an owner: a bone of the set
##   0x43f2c0[contact], life 60, size 0.07, speed 0.051, ALPHA 0x44) has no arcade fighter (`docs/04` 2.2.1): logged in
##   `unreached`, not drawn.
## Timing [C code; C capture]: a request of the frame's dispatch is created when the viewer takes it; inits run at once and the first
## update in the same frame's step, after which the frame draws.

const TICK := 1.0
# the shock wave (FUN_002ab300)
const PITCH_MAX := 0.375
const PITCH_FLAT := 0.125
const SHIFT := 0.25                         # the point's move along the turned direction (0x3e800000)
const SPRITE_NORMAL := 0x2a
const SPRITE_MILD := 0x30
const WAVE_ALPHA := 0.5
const RADIUS := 0.75                        # 0x3f400000
const GROWTH := 0.19999999                  # 0x3e4ccccc
const SPEED := 0.01                         # 0x3c23d70a
const THICK := 0.5
const THICK_MAX := 0.75
const LIFE := 10.0                          # 0x41200000
const TILT := 0.03125                       # 0x3d000000
const TILT_SCALE := 0.75
const TILT_ALPHA := 0.5
const THIN := 0.25                          # below: the thin path (FUN_002ae448 / FUN_002ae0a8), which the hits never take
const FAN := 10
const TIP := 0.05                           # 0x3d4ccccc
const RIM := -0.025                         # 0xbccccccc
const BACK := 0.099999994                   # the back points at -0.1 r, the edge points 0.05 r behind the front ones
const BACK_VERTS := [1, 2, 8, 9]            # FUN_002ae8f8: alpha 0
const FADE_VERTS := [0, 3, 4, 5, 6, 7]      # FUN_002ae9b0
# the spark mesh (FUN_002a5740)
const MESH_SCALE := -0.0005                 # 0xba03126e
const MESH_SPRITE := 0x2f
const MESH_SIZE := 0.025                    # 0x3ccccccc
const MESH_SPEED := 0.099999994             # 0x3dcccccc
const MESH_LIFE := 40.0                     # 0x42200000
const MESH_PIECES := 15
const MESH_STEP := 0.06666666               # 1 / 15 turn
const MESH_SPREAD := 0.39999998
const MESH_RATE := 0.099999994
const MESH_GRAVITY := 0.0029999998
const MESH_DAMP := 0.79999995
const MESH_GRID := Vector2(2, 2)            # UV table 0x43a020 [0x43a620]: four cells of a 2 x 2 sheet
const MESH_LIMIT := 64                      # the billboards' instances (four meshes at once)
const OWNER_FIGHTER := 0x31

const WAVE_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
uniform sampler2D tex : filter_linear, repeat_disable;
varying vec4 tint_w;                      // the vertex colour x its w, and that w (GsDepth.funcs)
varying float over_w;
GS_DEPTH_FUNCS
void vertex() {
	over_w = gs_clip_w(PROJECTION_MATRIX, MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	tint_w = gs_colour(COLOR) * over_w;
}
void fragment() {
	ALBEDO = gs_added(texture(tex, UV), tint_w / over_w).rgb;
	ALPHA = 1.0;
}
"""


## One shock wave piece (`SHEfSWSO`).
class Piece:
	var xf := Transform3D.IDENTITY           # +0x80: the rotation (engine rows = basis columns) and the translation +0xb0
	var colour := Color(1, 1, 1, WAVE_ALPHA)  # +0xc0
	var radius := RADIUS                    # +0xd8
	var growth := GROWTH                    # +0xdc
	var speed := SPEED                      # +0xe0
	var thick := THICK                      # +0xe4
	var left := LIFE                        # +0x2c
	var total := LIFE                       # +0xe8
	var down := false                       # classes 0x4b6048 / 0x4b60c0: the cone down
	var whole := false                      # classes 0x4b61b0 / 0x4b60c0 (command 6000's): the back vertices too take the alpha
	var sprite := SPRITE_NORMAL
	var pos := PackedVector3Array()         # the fan's vertices in the piece's frame
	var uv := PackedVector2Array()
	var alpha := PackedFloat32Array()
	var dead := false


## One spark mesh piece (`SHEfSMMe`).
class Spark:
	var pos := Vector3.ZERO                 # the sprite's +0x00
	var vel := Vector3.ZERO                 # +0xc0
	var size := MESH_SIZE                   # +0xe0 (the half width / height)
	var rate := 0.0                         # +0xe4
	var turn := 0.0                         # the sprite's +0x3c
	var left := 0.0                         # +0x2c
	var cell := 0                           # +0xec
	var colour := Color(1, 1, 1, 1)
	var sprite := MESH_SPRITE
	var dead := false


var pieces: Array[Piece] = []
var sparks: Array[Spark] = []
var rng := GameRng.seeded(0)                # libc rand (FUN_00154d30 / FUN_00154740): the host's (BoutViewer)
var on_mesh := Callable()                   # a spark mesh starts: the host's camera root (BoutCameras.shake_blend)
var unreached: Array[String] = []
var _meshes := {}                           # sprite id -> MeshInstance3D of the fans
var _billboards: MultiMeshInstance3D


## FUN_002ab300's frame: [the point moved 1/4 along the turned direction, the wave's rotation] for the fighter at `own`, its
## opponent at `opp` and the hit's point and direction.
static func wave_frame(own: Vector3, opp: Vector3, point: Vector3, dir: Vector3) -> Array:
	var d := opp - own
	var yaw := VuTrig.atan_t(-d.z, d.x)
	var rows := VuTrig.yaw_rows(1.0 - (yaw + 0.5))
	var v: Vector3 = rows[0] * dir.x + rows[1] * dir.y + rows[2] * dir.z          # FUN_00102f60: dir x M
	var pitch := VuTrig.atan_t(v.y, v.z)
	if pitch < -PITCH_MAX:
		pitch = -PITCH_MAX
	elif -PITCH_FLAT < pitch and pitch < PITCH_FLAT:
		pitch = PITCH_FLAT
	elif PITCH_MAX < pitch:
		pitch = PITCH_MAX
	var moved := point
	if v.length_squared() > 0.0:
		moved = point + v.normalized() * SHIFT                                       # FUN_00103000, FUN_00102ed0, FUN_00102df0
	return [moved, StageAnim.euler(pitch, yaw + 0.5, 0.0)]


## FUN_002a5740's scale of the caller's direction (the base velocity, and the code's bursts after it).
static func mesh_dir(dir: Vector3) -> Vector3:
	return dir * MESH_SCALE


## The shock wave at `point` with the rotation `basis` (wave_frame): FUN_002acd20's six pieces, each through its init.
func wave(point: Vector3, basis: Basis, mild: bool) -> void:
	var p := Piece.new()
	p.xf = Transform3D(basis, point)
	p.sprite = SPRITE_MILD if mild else SPRITE_NORMAL
	pieces.append_array(wave_pieces(p))


## FUN_002acd20 / FUN_002abcc0: the six pieces of a wave with `like`'s frame, colour, radius, growth, speed, thickness, life, sprite
## and class (`whole`), each through its init: the cone up and down, then the same smaller, tilted about x and z.
static func wave_pieces(like: Piece) -> Array[Piece]:
	var out: Array[Piece] = []
	for t: Array in [[Vector3.ZERO, false], [Vector3.ZERO, true], [Vector3(TILT, 0, 0), false], [Vector3(-TILT, 0, 0), true],
			[Vector3(0, 0, TILT), false], [Vector3(0, 0, -TILT), true]]:
		var e: Vector3 = t[0]
		var p := Piece.new()
		p.xf = like.xf
		p.colour = like.colour
		p.radius = like.radius
		p.growth = like.growth
		if e != Vector3.ZERO:
			p.xf.basis = like.xf.basis * StageAnim.euler(e.x, e.y, e.z)        # FUN_00101110: the tilt first
			p.colour.a *= TILT_ALPHA
			p.radius = StageAnim.chop(like.radius * TILT_SCALE)              # mul.s toward zero: 0x3e199999
			p.growth = StageAnim.chop(like.growth * TILT_SCALE)
		p.speed = like.speed
		p.thick = clampf(like.thick, 0.0, THICK_MAX)
		p.total = like.total
		p.down = t[1]
		p.whole = like.whole
		p.sprite = like.sprite
		piece_init(p)
		out.append(p)
	return out


## FUN_002add58 / FUN_002adf58: the life, the vertices' st, position and colour, the UVs and the back vertices' alpha 0.
static func piece_init(p: Piece) -> void:
	p.left = p.total
	p.pos.resize(FAN)
	p.uv.resize(FAN)
	p.alpha.resize(FAN)
	for i in FAN:
		p.pos[i] = Vector3.ZERO
		p.uv[i] = Vector2.ONE
		p.alpha[i] = p.colour.a
	if p.thick < THIN:                                    # FUN_002ae0a8
		var sc := VuTrig.sincos(p.thick * 0.5)
		if sc.y != 0.0:
			var k := 1.0 - sc.x / sc.y
			for i in [2, 3, 4, 6, 7, 8]:
				p.uv[i] = Vector2(0.0, k)
			p.uv[5] = Vector2(0.0, 1.0)
	else:                                                 # FUN_002ae198
		var sc := VuTrig.sincos(0.25 - p.thick * 0.5)
		if sc.y != 0.0:
			var k := 1.0 - sc.x / sc.y
			for i in [2, 3, 7, 8]:
				p.uv[i] = Vector2(k, 0.0)
			p.uv[4] = Vector2.ZERO
			p.uv[6] = Vector2.ZERO
			p.uv[5] = Vector2(0.0, 1.0)
	if not p.whole:
		for i in BACK_VERTS:                                 # FUN_002ae8f8 / FUN_002ae8d0
			p.alpha[i] = 0.0


## FUN_002ae2c8: one frame of a piece.
static func piece_step(p: Piece, dt := TICK) -> void:
	if 0.0 < p.left:
		p.left -= dt
	else:
		p.dead = true
	p.xf.origin += p.xf.basis * Vector3(p.speed, 0.0, 0.0)
	p.radius = StageAnim.fpu_add(p.radius, p.growth)      # add.s toward zero: the capture's 2.349999, not 2.35
	shape(p)
	var a := p.colour.a * (1.0 - VuTrig.sin_t(p.left / p.total * 0.25 + 0.25))
	if p.whole:                                           # FUN_002ae7c8 / FUN_002ae848
		p.alpha.fill(a)
		return
	for i in FADE_VERTS:
		p.alpha[i] = a


## FUN_002ae600 / FUN_002aef20 (thickness >= 1/4) or FUN_002ae448: the fan's vertices for the radius.
static func shape(p: Piece) -> void:
	var r := p.radius
	var thin := p.thick < THIN
	var sc := VuTrig.sincos(p.thick * 0.5 if thin else 0.25 - p.thick * 0.5)
	if sc.y == 0.0:
		return
	var k := sc.x / sc.y
	var edge := r * BACK * 0.5
	var flip := p.down and not thin                       # both classes share the thin FUN_002ae448
	var tip := -TIP if flip else TIP
	var rim := -RIM if flip else RIM
	if thin:                                              # the wedge (r, +-r k)
		p.pos[3] = Vector3(r, rim, r * k)
		p.pos[4] = p.pos[3]
		p.pos[6] = Vector3(r, rim, -r * k)
		p.pos[7] = p.pos[6]
	else:                                                 # the square (r k .. r, +-r)
		p.pos[3] = Vector3(r * k, rim, r)
		p.pos[4] = Vector3(r, rim, r)
		p.pos[6] = Vector3(r, rim, -r)
		p.pos[7] = Vector3(r * k, rim, -r)
	p.pos[0] = Vector3(0.0, tip, 0.0)
	p.pos[5] = Vector3(r, rim, 0.0)
	p.pos[2] = Vector3(p.pos[3].x - edge, rim, p.pos[3].z)
	p.pos[8] = Vector3(p.pos[7].x - edge, rim, p.pos[7].z)
	p.pos[1] = Vector3(-r * BACK, rim, 0.0)
	p.pos[9] = p.pos[1]


## FUN_002a5740 + FUN_002a5858: the spark mesh at `point` for the hit direction `dir` (unscaled).
func mesh(point: Vector3, dir: Vector3) -> void:
	sparks.append_array(mesh_sparks(rng, point, mesh_dir(dir), Color.WHITE, MESH_SIZE, MESH_SPEED, MESH_LIFE))
	if on_mesh.is_valid():
		on_mesh.call()


## FUN_002a5858: the 15 pieces of a mesh with the base velocity `base`, and FUN_002a5f10: their inits, after the loop.
static func mesh_sparks(rand: GameRng, point: Vector3, base: Vector3, colour: Color, size: float, speed: float,
		life: float) -> Array[Spark]:
	var out: Array[Spark] = []
	var angle := 0.0
	for i in MESH_PIECES:
		var f := rand.libc_float() * 0.25 + 0.75
		var ox := rand.libc_float() - 0.5
		var oy := rand.libc_float() - 0.5
		var oz := rand.libc_float() - 0.5
		var s := Spark.new()
		s.pos = Vector3(ox * MESH_SPREAD, oy * MESH_SPREAD, oz * MESH_SPREAD) + point
		var sc := VuTrig.sincos(angle)
		angle += MESH_STEP
		var v := Vector3(sc.x, rand.libc_float() * 3.0 - 1.0, sc.y)
		s.vel = v.normalized() * (speed * f) + base
		s.size = size * f
		s.colour = colour
		s.rate = (rand.libc_float() * 0.5 + 0.5) * MESH_RATE
		s.left = life * (rand.libc_float() * 0.5 + 0.5)
		s.cell = rand.rand() & 3
		out.append(s)
	for s in out:
		s.turn = rand.libc_float()
	return out


## FUN_00212490's fighter-0x31 mesh on a bone of the set 0x43f2c0[contact]: no arcade fighter has that id.
func owner_mesh(contact: int) -> void:
	unreached.append("spark mesh of fighter 0x31, contact %d" % contact)


## FUN_002a5f50: one frame of a spark; `ground` (x, z) -> Vector2 whose x is the floor's height (FUN_001c28b0).
func spark_step(s: Spark, ground: Callable, dt := TICK) -> void:
	step_spark(rng, s, ground, dt)


static func step_spark(rand: GameRng, s: Spark, ground: Callable, dt := TICK) -> void:
	if 0.0 < s.left:
		s.left -= dt
	else:
		s.dead = true
	s.turn += s.rate
	s.vel.y -= MESH_GRAVITY
	s.pos += s.vel
	var h := (ground.call(s.pos.x, s.pos.z) as Vector2).x if ground.is_valid() else 0.0
	var fl := s.size + h
	if s.pos.y < fl and s.vel.y <= 0.0:
		s.rate *= MESH_DAMP
		s.vel.y = -s.vel.y * (rand.libc_float() * 0.875 + 0.25)
		s.pos.y = fl


## One frame of every object (their updates), then the dead ones leave.
func step(ground: Callable, dt := TICK) -> void:
	for p in pieces:
		piece_step(p, dt)
	for s in sparks:
		spark_step(s, ground, dt)
	var live: Array[Piece] = []
	for p in pieces:
		if not p.dead:
			live.append(p)
	pieces = live
	var left: Array[Spark] = []
	for s in sparks:
		if not s.dead:
			left.append(s)
	sparks = left


func clear() -> void:
	pieces.clear()
	sparks.clear()


## The triangles of a fan (GS PRIM 5: about vertex 0) whose vertices lie at `seen` in the camera's frame, `lim` GsDepth.reach (none: all).  A
## vertex off the GS's coordinates takes the triangles that end on it and on the two after it (FUN_00113388's ADC).  The others of a fan
## about a lost vertex 0 stay, about the point its 16 bits give (GsDepth.wrapped); about one behind the near plane, whose point the game does not
## compute (FxDraw.strip), they are left out.
static func fan_indices(seen: PackedVector3Array, lim: Vector2) -> PackedInt32Array:
	var lost := PackedByteArray()
	lost.resize(FAN)
	for i in seen.size():
		lost[i] = 0 if GsDepth.on_frame(seen[i], lim) else 1
	var out := PackedInt32Array()
	if not seen.is_empty() and -seen[0].z < GsDepth.NEAR:
		return out
	for t in range(1, FAN - 1):
		if not (lost[t - 1] or lost[t] or lost[t + 1]):
			out.append_array([0, t, t + 1])
	return out


## The frame's fans (draw type 9) and billboards (draw type 5) under `parent` with the effect set's `sprites`.
func draw(host: StageFx, parent: Node, sprites: Dictionary) -> void:
	if host == null or parent == null:
		return
	var fans := {}
	var camera := parent.get_viewport().get_camera_3d() if parent.is_inside_tree() else null
	var view := camera.global_transform.affine_inverse() if camera else Transform3D.IDENTITY
	var lim := GsDepth.reach(tan(deg_to_rad(camera.fov) * 0.5)) if camera else Vector2.ZERO
	for p in pieces:
		# A packed array read out of an Array is a copy: append to locals, then store them back.
		var arr: Array = fans.get(p.sprite, [PackedVector3Array(), PackedVector2Array(), PackedColorArray()])
		var verts: PackedVector3Array = arr[0]
		var uvs: PackedVector2Array = arr[1]
		var cols: PackedColorArray = arr[2]
		var seen := view * p.xf * p.pos if camera else PackedVector3Array()
		var at := p.xf * p.pos
		if camera and not GsDepth.on_frame(seen[0], lim):
			at[0] = camera.global_transform * GsDepth.wrapped(seen[0], lim)
		for i in fan_indices(seen, lim):
			verts.append(at[i])
			uvs.append(p.uv[i])
			cols.append(GsDepth.stored(Color(p.colour, p.alpha[i])))
		if not verts.is_empty():                       # nothing on the frame: no surface (regression: an empty one is an engine error)
			fans[p.sprite] = [verts, uvs, cols]
	for id in _meshes.keys():
		if not fans.has(id):
			((_meshes[id] as MeshInstance3D).mesh as ArrayMesh).clear_surfaces()
	for id in fans.keys():
		var tex: Texture2D = sprites.get(int(id))
		if tex == null:
			continue
		var mi: MeshInstance3D = _meshes.get(id)
		if mi == null:
			mi = _fan_mesh(parent, tex)
			_meshes[id] = mi
		var am := mi.mesh as ArrayMesh
		am.clear_surfaces()
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = fans[id][0]
		arrays[Mesh.ARRAY_TEX_UV] = fans[id][1]
		arrays[Mesh.ARRAY_COLOR] = fans[id][2]
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var tex: Texture2D = sprites.get(MESH_SPRITE)
	if tex == null:
		return
	if _billboards == null:
		if sparks.is_empty():
			return
		_billboards = host.billboards(parent, tex, MESH_LIMIT, false, MESH_GRID)
	var mm := _billboards.multimesh
	var n := mini(sparks.size(), MESH_LIMIT)
	for i in n:
		var s: Spark = sparks[i]
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, s.pos))
		mm.set_instance_color(i, s.colour)
		mm.set_instance_custom_data(i, Color(s.size, s.size, s.turn, s.cell))
	for i in range(n, MESH_LIMIT):
		mm.set_instance_color(i, Color(1, 1, 1, 0))


func _fan_mesh(parent: Node, tex: Texture2D) -> MeshInstance3D:
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = GsDepth.with_funcs(WAVE_SHADER)
	mat.shader = sh
	mat.render_priority = StageFx.EFFECT_PRIORITY
	mat.set_shader_parameter("tex", tex)
	var mi := MeshInstance3D.new()
	mi.mesh = ArrayMesh.new()
	mi.material_override = mat
	mi.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
	parent.add_child(mi)
	return mi
