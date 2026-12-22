class_name FxDome
extends FxTask
## Command 5001's dome (B03 FUN_002e5d28: two of these tasks; FUN_002e0758, FUN_002e0a28, FUN_002e07f8, FUN_002e0ac0; [C code]):
## a half sphere of light that swells on the floor under a bone, 1 - (1 - t)^3 of its life, from white-hot to blue.  Its children: the
## shell (FUN_002e22b0, FUN_002e2490, FUN_002e2708: a quarter disc's sheet on a square folded on the floor, its back half square to the
## eye) and, for the outer dome, the dark disc on the floor (FUN_002e1880, FUN_002e1a58, FUN_002e1be8) and the rings (Rings).

const OUTER_TONE := [Color(1.0, 0.59999996, 0.29999998, 2.0), Color(0.0, 0.0, 1.0, 0.0)]   # x the command's colour (its alpha not)
const INNER_TONE := [Color(1.0, 0.59999996, 0.29999998, 1.5), Color(0.0, 0.0, 1.0, 0.0)]
const TONE := Color(0.0, 0.59999996, 1.0)  # without a colour argument
const EDGE := 0.84999996                  # +0xc0: the sheet's disc in the shell
const DEPTH := 1.05
const SHELL_SHEET := 0x27
const DISC_SHEET := 0x10 + (12 + 1) * FxDraw.PALETTE   # sprite 0x10 on its CLUT 12
const DISC_ALPHA := 0.5
const CORNER := 0.70710677
const SHELL_FAR := 1.0 - 1.4142135        # the corners' texture coordinate
const SHELL_HIDDEN := 2                   # the back's mirror, twice,
const HIDDEN_UV := Vector2(0.5, 0.5)      # whose UVs the game never writes: what its memory held, another pair in every state
const DISC_UVS := [Vector2(0.5, 0.5), Vector2(0, 0), Vector2(0, 1), Vector2(0, 0), Vector2(0, 1), Vector2(0, 0)]

var bone: Callable                        # () -> Transform3D
var life := 0.0                           # +0xa0
var from := 0.0                           # +0xa8, +0xac: the radius
var to := 0.0
var tones := []                           # +0x80, +0x90
var blend := FxDraw.ADD                   # +0xbc
var rings_height := 0.0                   # +0xb0
var outer := false                        # +0xd0: 1, else 2
var place := Vector3.ZERO
var radius := 0.0                         # +0xa4
var colour := Color.WHITE                 # +0x70
var age := 0.0


## FUN_002e5d28: the outer and the inner dome.
static func create(host: CommandFx, at: Callable, frames: float, size: float, height: float, tone: Color, mix: int) -> void:
	for k in 2:
		var d := FxDome.new()
		d.bone = at
		d.life = frames
		d.outer = k == 0
		d.from = size * (0.5 if d.outer else 0.25)
		d.to = size * (1.0 if d.outer else 0.5)
		d.rings_height = height
		d.blend = mix
		d.tones = INNER_TONE
		if d.outer:
			var a: Color = OUTER_TONE[0]
			d.tones = [Color(a.r * tone.r, a.g * tone.g, a.b * tone.b, a.a), Color(0.0, 0.0, tone.b, 0.0)]
		host.add(d)


## FUN_002e0658's curves 4 (the radius) and 1 (the colour).
static func swell(t: float) -> float:
	var k := 1.0 - t
	return 1.0 - k * k * k


func start(host: CommandFx) -> void:
	place = (bone.call() as Transform3D).origin
	place.y = host.floor_at(place)
	if outer:
		host.add(Rings.new(self, host.rng.libc_float()))
	from /= EDGE + EDGE
	to /= EDGE + EDGE


func step(_host: CommandFx, dt: float) -> void:
	var t := age / life
	var k := swell(t)
	radius = from * (1.0 - k) + to * k
	colour = (tones[0] as Color).lerp(tones[1], t * t)
	if life < age:
		dead = true
	else:
		age += dt


## The shell's corners about the floor point, x 2 the radius, for an eye `d` away: the centre, back, left, front, right, back.
static func shell(d: Vector3) -> PackedVector3Array:
	var h := Vector2(d.x, d.z)
	var e := Vector2(d.y, h.length()).normalized()
	h = (-h if d.y < 0.0 else h).normalized()
	var x := Vector3(h.y, 0.0, -h.x)
	var z := Vector3(h.x, 0.0, h.y)
	var back := Vector3(0.0, CORNER * e.y, 0.0) - z * (CORNER * absf(e.x))
	return PackedVector3Array([Vector3.ZERO, back, x * -CORNER, z * CORNER, x * CORNER, back])


func draw(out: FxDraw) -> void:
	var size := radius + radius
	var pts := PackedVector3Array()
	for v in shell(out.camera.origin - place):
		pts.append(place + v * size)
	var uvs := PackedVector2Array([Vector2(1, 1), Vector2(1, SHELL_FAR), Vector2(SHELL_FAR, 1), Vector2(1, SHELL_FAR),
			Vector2(SHELL_FAR, 1), Vector2(1, SHELL_FAR)])
	for i in SHELL_HIDDEN:                                    # it counts for the key and in a cut shell's triangles
		pts.append(place + place - pts[1])
		uvs.append(HIDDEN_UV)
	var tone := PackedColorArray()
	tone.resize(pts.size())
	tone.fill(colour)
	out.strip(SHELL_SHEET, blend, pts, uvs, tone, (size * EDGE - 1.0) * 0.25 + 1.1999999, true, true, SHELL_HIDDEN)
	if not outer:
		return
	var ground := size * EDGE                               # +0xc4: the sphere's circle on the floor, its centre on it
	pts = PackedVector3Array([place])
	for c: Vector3 in [Vector3(0, 0, -CORNER), Vector3(-CORNER, 0, 0), Vector3(0, 0, CORNER), Vector3(CORNER, 0, 0),
			Vector3(0, 0, -CORNER)]:
		pts.append(place + c * ground)
	tone.resize(pts.size())
	tone.fill(Color(colour.r, colour.g, colour.b, colour.a * DISC_ALPHA))
	out.strip(DISC_SHEET, FxDraw.ADD if blend == FxDraw.SUB else FxDraw.SUB, pts, PackedVector2Array(DISC_UVS), tone, DEPTH, true, true)


## The outer dome's rings (FUN_002e36e8, FUN_002e37d0, FUN_002e3b10; the ten 'DOUBLE' children FUN_002e3550, FUN_002e3680): a quarter of
## a jagged ring at the floor and ten more about the sphere, turning with it; after the dome they spread and fade.
class Rings extends FxTask:
	const COUNT := 10
	const PAIRS := 7
	const STEP := 0.041666664
	const TONE := Color(0.79999995, 0.79999995, 1.0)
	const INNER_UV := 0.024999999
	const ENDS := [0, 1, 12, 13]
	const FADE := 0.02
	const TURN := 0.049999997
	const WIDE := 1.1999999
	const HIGH := 0.79999995
	var dome: FxDome                        # +0x128, null after its end
	var phase := 0.0                        # +0x118
	var height := 0.0                       # +0x11c
	var wide := 0.0                         # +0x120
	var high := 0.0                         # +0x124
	var at := Vector3.ZERO
	var alphas := PackedFloat32Array()
	var points := PackedVector3Array()
	var uvs := PackedVector2Array()
	var others: Array[Transform3D] = []

	func _init(of: FxDome, turn: float) -> void:
		dome = of
		height = of.rings_height
		phase = turn

	func start(host: CommandFx) -> void:
		for i in COUNT:
			var turn := host.rng.libc_float()
			var lift := VuTrig.sincos(host.rng.libc_float() * 0.25)
			var k := lift.y + lift.y * host.rng.libc_float() * 0.099999994
			others.append(Transform3D(StageAnim.rot_y(turn).scaled(Vector3.ONE * k), Vector3(0.0, lift.x, 0.0)))
		points = arc_points(height * 0.25)
		uvs = arc_uvs()
		alphas.resize(points.size())
		alphas.fill(1.0)

	## The jagged quarter ring of radius 1, `h` its first tooth.
	static func arc_points(h: float) -> PackedVector3Array:
		var pts := PackedVector3Array()
		for i in PAIRS:
			var sc := VuTrig.sincos(i * STEP)
			var out := 1.0 + h / (i + 1)
			pts.append(Vector3(sc.x * out, h / (2 * i + 1), sc.y * out))
			pts.append(Vector3(sc.x, 0.0, sc.y))
		return pts

	static func arc_uvs() -> PackedVector2Array:
		var at := PackedVector2Array()
		for i in PAIRS:
			var sc := VuTrig.sincos(i * STEP)
			at.append(Vector2(sc.x, -sc.y) * 0.5 + Vector2(0.5, 0.5))
			at.append(Vector2(sc.x, -sc.y) * INNER_UV + Vector2(0.5, 0.5))
		return at

	func step(_host: CommandFx, dt: float) -> void:
		if dome == null:
			for i in alphas.size():
				alphas[i] -= dt * FADE
			var a := alphas[3]
			wide += wide * a * a * dt * 0.25
			phase += (1.0 - a) * 0.04 * (1.0 - a)
			dead = a <= 0.0
		elif dome.dead:                                       # its serial number (+0x34) no longer the one kept
			dome = null
		else:
			high = dome.radius * FxDome.EDGE * HIGH
			wide = dome.radius * FxDome.EDGE * WIDE
			at = dome.place
			alphas.fill(dome.colour.a * 0.25 + 0.5)
		for i: int in ENDS:
			alphas[i] = 0.0
		phase -= dt * TURN

	func draw(out: FxDraw) -> void:
		var tones := PackedColorArray()
		for a in alphas:
			tones.append(Color(TONE.r, TONE.g, TONE.b, a))
		var xf := Transform3D(StageAnim.rot_y(phase).scaled(Vector3(wide, high, wide)), at)
		out.strip(FxDome.DISC_SHEET, FxDraw.ADD, xf * points, uvs, tones, FxDome.DEPTH)
		for o in others:
			out.strip(FxDome.DISC_SHEET, FxDraw.ADD, xf * o * points, uvs, tones, FxDome.DEPTH)
