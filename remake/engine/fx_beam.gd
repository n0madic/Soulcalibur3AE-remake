class_name FxBeam
extends FxTask
## Command 5017's beam (B03 FUN_002e65f8 -> FUN_002f7b10, FUN_002f7da8, FUN_002f7e80; [C code]): a band from a bone's place to the point
## that runs from it at the beam's speed, turned to the camera, its ends round; seen end on (the far end inside the near one)
## a disc.  After its time the half width falls by 0.05 a frame.  A strip of 8, sheet 7, Z scale 1.05.

const FOLLOW := 1                         # flags +0x110: the origin stays on the bone
const TURN := 2                           # and the direction in its frame
const SHEET := 7
const DEPTH := 1.05
const NARROW := 0.049999997
const VIEW_SCALE := 0.72499996            # of the half widths in the end-on test
const NEAR_ZERO := 1e-6
const UVS := [Vector2(0, 0), Vector2(0, 1), Vector2(0.5, 0), Vector2(0.5, 1), Vector2(0.5, 0), Vector2(0.5, 1), Vector2(1, 0),
	Vector2(1, 1)]

var bone: Callable                        # () -> Transform3D: the bone's matrix
var frame := Transform3D.IDENTITY         # +0x80, its origin +0xc0
var reach := Vector3.ZERO                 # +0xd0, in the frame
var vel := Vector3.ZERO                   # +0xe0, a frame
var width := 0.0                          # +0x100, half
var time := 0.0                           # +0x104
var flags := 0
var colour := Color.WHITE
var blend := FxDraw.ADD
var points := PackedVector3Array()
var uvs := PackedVector2Array()


func _init(from: Transform3D, at: Callable, speed: Vector3, half: float, frames: float, bits: int, tone: Color, mix: int) -> void:
	bone = at
	frame = from
	vel = speed
	width = half
	time = frames
	flags = bits
	colour = tone
	blend = mix


func start(_host: CommandFx) -> void:
	colour.a += colour.a


func step(host: CommandFx, dt: float) -> void:
	reach += vel * dt
	if flags & FOLLOW:
		frame.origin = (bone.call() as Transform3D).origin
	if flags & TURN:
		frame.basis = (bone.call() as Transform3D).basis
	var s := shape(frame.origin, frame * reach, width, host.camera)
	points = s[0]
	uvs = s[1]
	if s[2]:                                                # seen end on its time stands still
		return
	time -= dt
	if time <= 0.0:
		width -= NARROW * dt
		dead = width <= 0.0


func draw(out: FxDraw) -> void:
	var tones := PackedColorArray()
	tones.resize(UVS.size())
	tones.fill(colour)
	out.strip(SHEET, blend, points, uvs, tones, DEPTH, false, true)


## The strip from `a` to `b` before the camera `cam`: [world vertices, UVs, seen end on].  The engine's view has x to the left and z ahead.
## Both ends' w is 0 (+0xcc is never set), so the view only turns them: the band lies in the picture's plane, but its direction and its middle
## are those of the line seen from the world's origin.
static func shape(a: Vector3, b: Vector3, half: float, cam: Transform3D) -> Array:
	var view := cam.basis.orthonormalized() * Basis.from_scale(Vector3(-1, 1, -1))
	var inv := view.transposed()
	var p := inv * a
	var q := inv * b
	if q.z < p.z:                                           # p the nearer end
		var t := p
		p = q
		q = t
	var pz := maxf(absf(p.z), NEAR_ZERO)
	var qz := maxf(absf(q.z), NEAR_ZERO)
	var d := Vector2(p.x, p.y) / pz - Vector2(q.x, q.y) / qz
	var ra := half / pz * VIEW_SCALE
	var rb := half / qz * VIEW_SCALE
	var pts := PackedVector3Array()
	var uvs := PackedVector2Array(UVS)
	var mid := 0.5
	var end_on := d.length() + rb < ra
	if end_on:
		for x: float in [half, 0.0, 0.0, -half]:
			pts.append(p + Vector3(x, half, 0.0))
			pts.append(p + Vector3(x, -half, 0.0))
	else:
		var k := 0.5 if d == Vector2.ZERO else minf((ra - rb) / d.length() * 0.5, 0.5)
		var u := d.normalized() * half
		var n := Vector3(-u.y, u.x, 0.0)
		var e := Vector3(u.x, u.y, 0.0)
		for c: Vector3 in [p + e, p - e * (2.0 * k), q - e * (2.0 * k), q - e]:
			pts.append(c + n)
			pts.append(c - n)
		mid = k + 0.5
	for i in range(2, 6):
		uvs[i].x = mid
	return [Transform3D(view, Vector3.ZERO) * pts, uvs, end_on]
