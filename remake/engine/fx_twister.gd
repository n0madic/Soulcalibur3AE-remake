class_name FxTwister
extends FxTask
## Command 5007's whirl (B03 FUN_002f17f8 [C code + capture commands_twister1]): the manager 'TwisterM' (DAT_00540970: `CommandFx.twister`, the last call's point,
## the active byte and the radius factor, which 5009 sets, FUN_002f18d8; it also pulls the drifting grass, StageGrass) and one of these
## tasks a call (FUN_002f19c8, FUN_002f19e8, FUN_002f1a10), which stays until the shared effects are cleared: each frame it throws five
## arcs along two spirals over its point.  No motion pack and no scene the arcade plays calls the commands.

const COUNT := 5
const REACH := 10.0                       # the arcs' heights
const COIL := 0.25                        # a spiral's turns a metre
const TURN := 0.01                        # its turn a frame
const WIDE := 0.099999994                 # its radius a metre of height
const LEAN := -0.19999999

var place := Vector3.ZERO                 # +0x50
var size := 1.0                           # +0x60
var on := true                            # +0x6c


func _init(at: Vector3) -> void:
	place = at


func step(host: CommandFx, _dt: float) -> void:
	if host.twister.get("changed", false):                    # 5009 in this frame alone (FUN_002f1cb8): a whirl made later starts afresh
		on = host.twister.active
		size = host.twister.radius
	if size <= 0.0 or not on:
		return
	var base := host.rng.libc_float() * size + size * 0.5
	host.twister_turn += Vector2(TURN, TURN)
	for i in COUNT:
		var up := host.rng.libc_float() * REACH
		var z := VuTrig.sincos(up * COIL + host.twister_turn.y)
		var x := VuTrig.sincos(up * COIL + host.twister_turn.x)
		var at := Vector3(x.x * up * WIDE + place.x, up + place.y, z.x * up * WIDE + place.z)
		var frame := Basis(Vector3(1, 1, 0), Vector3(1, x.y * LEAN, 0), Vector3(0, z.y * LEAN, 1))    # no rotation: the game's rows
		host.add(Arc.new(Transform3D(frame, at), base * 0.5 + at.y * size * 0.5, host.rng.libc_float()))


## An arc ('DOMEWAV', FUN_002e3db0, FUN_002e3f20, FUN_002e4150): the dome's jagged quarter ring (FxDome.Rings) with its axis along x,
## widening and turning about it while its light fades.
class Arc extends FxTask:
	const HEIGHT := 0.24999999
	const ALPHA := 0.5
	const FADE := 0.86999995
	const FAINT := 0.049999997
	const TURN := 0.049999997
	const GROW := 0.02
	var frame: Transform3D                  # +0xc0
	var radius := 0.0                       # +0x15c
	var phase := 0.0                        # +0x158
	var alphas := PackedFloat32Array()
	var points := PackedVector3Array()
	var uvs := PackedVector2Array()

	func _init(at: Transform3D, r: float, turn: float) -> void:
		frame = at
		radius = r
		phase = turn

	func start(_host: CommandFx) -> void:
		points = FxDome.Rings.arc_points(HEIGHT)
		for i in points.size():
			points[i] = Vector3(points[i].y, points[i].x, points[i].z)
		uvs = FxDome.Rings.arc_uvs()
		alphas.resize(points.size())
		alphas.fill(ALPHA)

	func step(_host: CommandFx, dt: float) -> void:
		for i in alphas.size():
			alphas[i] *= FADE
		for i: int in FxDome.Rings.ENDS:
			alphas[i] = 0.0
		dead = alphas[3] < FAINT
		phase -= dt * TURN
		radius += dt * GROW

	func world() -> Transform3D:
		return frame * Transform3D(Basis(Vector3.RIGHT, phase * TAU).scaled(Vector3.ONE * radius), Vector3.ZERO)

	func draw(out: FxDraw) -> void:
		var tones := PackedColorArray()
		for a in alphas:
			tones.append(Color(FxDome.Rings.TONE, a))
		out.strip(FxDome.DISC_SHEET, FxDraw.ADD, world() * points, uvs, tones, FxDome.DEPTH)
