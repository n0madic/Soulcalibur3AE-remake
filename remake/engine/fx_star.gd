class_name FxStar
extends FxTask
## Command 5000's glitter (B03 FUN_002dfdb0, FUN_002dfe48, FUN_002e00c8, FUN_002e04c8; [C code]): every third frame of
## its time a spark leaves the point, turned, tinted and sized anew by libc `rand` each frame; a white sprite and one of the
## colour each, sizes x its life.

const CAPACITY := 30
const SPAWN_EVERY := 3.0
const SPREAD := 0.79999995
const FRAME := 0.016666666                # a spark's life is in seconds
const SIDE := 10.0                        # the velocity's divisors a frame
const UP := 100.0
const LIFT := 0.099999994
const DRAG := 0.9
const DEPTH := 1.25
const WHITE_SHEET := 6
const COLOUR_SHEET := 7


class Spark:
	var pos := Vector3.ZERO
	var vel := Vector3.ZERO
	var life := 0.0
	var turn := 0.0
	var size := 0.0
	var colour := Color.WHITE


var at := Vector3.ZERO
var time := 0
var size := 0.0
var colour := Color.WHITE
var sparks: Array[Spark] = []             # the slots
var age := 0.0
var clock := 0.0


func _init(place: Vector3, frames: int, half: float, tone: Color) -> void:
	at = place
	time = frames
	size = half
	colour = tone
	for i in mini(mini(frames + 2, 62) / 3, CAPACITY):
		sparks.append(Spark.new())


func step(host: CommandFx, dt: float) -> void:
	var rng := host.rng
	if clock <= 0.0 and age < time:
		clock += SPAWN_EVERY
		for s in sparks:
			if s.life <= 0.0:                                    # one a time: the command passes 1
				var x := rng.libc_float() * SPREAD - SPREAD * 0.5
				var y := rng.libc_float() * SPREAD - SPREAD * 0.5
				s.vel = Vector3(x, y, rng.libc_float() * SPREAD - SPREAD * 0.5)
				s.life = rng.libc_float() * 0.5 + 0.5
				s.pos = at
				break
	clock -= dt
	var live := false
	for s in sparks:
		if s.life <= 0.0:
			continue
		live = true
		s.life -= dt * FRAME
		s.pos += Vector3(s.vel.x / SIDE, s.vel.y / UP, s.vel.z / SIDE) * dt
		s.vel.y += dt * LIFT
		s.vel.x *= DRAG / dt
		s.vel.z *= DRAG / dt
		s.turn = rng.libc_float()
		var k := rng.libc_float()
		s.colour = Color(lerpf(colour.r, 1.0, k), lerpf(colour.g, 1.0, k), lerpf(colour.b, 1.0, k), s.life)
		s.size = rng.libc_float()
	age += dt
	dead = time <= age and not live


func draw(out: FxDraw) -> void:
	for s in sparks:
		if 0.0 < s.life:
			out.sprite(WHITE_SHEET, FxDraw.ADD, s.pos, Vector2.ONE * (s.size * size * s.life), Color.WHITE, DEPTH, s.turn)
			out.sprite(COLOUR_SHEET, FxDraw.ADD, s.pos, Vector2.ONE * (size * s.life), s.colour, DEPTH, s.turn)
