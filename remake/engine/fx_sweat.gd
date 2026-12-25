class_name FxSweat
extends FxTask
## Command 6002's sweat 'SHEfSwea' (B03 FUN_002aa860, FUN_002aadc0, FUN_002aaf28; [C code]): five drops fly off a bone with some of its
## movement, each a line from white to the colour without alpha, three frames of its way long.

const COUNT := 5
const CARRY := 0.07499999                 # of the bone's movement in the frame
const GRAVITY := 0.0025
const TAIL := 3.0

var bone: Callable                        # () -> Transform3D
var before := Vector3.ZERO                # its place a frame earlier
var colour := Color.WHITE
var speed := 0.0                          # +0x80
var life := 0.0                           # +0x88
var left := 0.0
var at := PackedVector3Array()            # +0x90
var v := PackedVector3Array()             # +0xa0
var lives := PackedFloat32Array()         # +0xb0: what is left,
var totals := PackedFloat32Array()        # +0xb4: of it


func _init(on: Callable, last: Vector3, tone: Color, rate: float, frames: float) -> void:
	bone = on
	before = last
	colour = tone
	speed = rate
	life = frames


## FUN_002aad18 [B03 0x2aa760]: the same drops in orange at a point of a wall, where the tip of a long arm passes it
## (FootSteps.weapon): its constants, no bone and no movement.
static func sparks(place: Vector3) -> FxSweat:
	return FxSweat.new(func() -> Transform3D: return Transform3D(Basis.IDENTITY, place), place, Color(1.0, 0.75, 0.0), -0.049999997, 15.0)


func start(host: CommandFx) -> void:
	left = life
	var place := (bone.call() as Transform3D).origin
	var carry := (place - before) * CARRY
	for i in COUNT:
		var x := host.rng.libc_float() - 0.5
		var y := host.rng.libc_float() - 0.5
		var d := Vector3(x, y, host.rng.libc_float() - 0.5).normalized()
		var f := (host.rng.libc_float() + 1.0) * 0.5
		at.append(place)
		v.append(d * (speed * f) + carry)
		lives.append(life * f)
		totals.append(life * f)


func step(host: CommandFx, dt: float) -> void:
	if 0.0 < left:
		left -= dt
	else:
		dead = true
	host.rng.rand()                                         # +0x84, the turn of a star the command leaves off (+0x8c)
	for i in COUNT:
		if lives[i] <= 0.0:
			continue
		lives[i] -= dt
		v[i].y -= GRAVITY
		at[i] += v[i]
		host.rng.rand()                                       # and its blink


func draw(out: FxDraw) -> void:
	for i in COUNT:
		if 0.0 < lives[i]:
			var a := colour.a * VuTrig.sin_t(lives[i] / totals[i] * 0.5)
			out.line(FxDraw.MIX, at[i], at[i] - v[i] * TAIL, Color(1.0, 1.0, 1.0, a), Color(colour.r, colour.g, colour.b, 0.0))
