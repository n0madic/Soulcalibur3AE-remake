class_name FxBlast
extends RefCounted
## Command 5010's explosion (B03 FUN_002e6458 -> FUN_002f3c20; [C code]): three bursts of smoke, two lights, a point that
## trails puffs and three chips at the place of each bone of the set.  Its second variant (FUN_002f4088, a flame) is not reached:
## the command passes variant 0.  Every sprite task draws in the ordering table (sort mode 1).

const DEPTH := 1.01                       # the records' +0x38 (0x3f8147ae)
const SMOKE_SHEET := 0x28                 # 4 x 2
const FLASH_SHEET := 0x29                 # 2 x 2
const LIGHT_SHEET := 6
const CHIP_SHEET := 0x2f                  # 2 x 2
const HALF_MIN := 0.049999997
const GREY := Color(0.5, 0.5, 0.5, 0.25)
const DARK := Color(0.19999999, 0.19999999, 0.19999999, 0.0)
## FUN_002f4df8's arguments: speed, size, delay, step, life, colours, blend, count.
const SMOKES := [[0.06999999, 1.0, 5.0, 0.125, 13.0, GREY, GREY, FxDraw.MIX, 10],
	[0.03, 1.0, 0.0, 0.0, 13.0, Color.WHITE, Color.WHITE, FxDraw.ADD, 5],
	[0.099999994, 0.75, 8.0, 0.125, 13.0, GREY, DARK, FxDraw.MIX, 12]]
const LIGHTS := [[1.5, Color.WHITE], [1.0, Color(2.0, 1.0, 0.0, 1.0)]]
const LIFE_SPREAD := 5.0
const JUMP := 5.0                         # a smoke starts 5 steps along its direction
const DRIFT := 6.5
const POINT_SPEED := 0.14999999
const POINT_LIFE := 20.0
const POINT_GRAVITY := 0.0019999999
const PUFF_EVERY := 2.0
const CHIPS := 3
const CHIP_SPEED := 0.19999999
const CHIP_LIFE := 60.0
const CHIP_GRAVITY := 0.0029999998
const CHIP_HALF := 0.024999999
const CHIP_FADE := 0.03333333
const BOUNCE := 0.5


## FUN_002f3c20: the tasks at `at`; the point's and the chips' velocities are drawn here, the rest in the inits.
static func create(host: CommandFx, at: Vector3) -> void:
	for s: Array in SMOKES:
		host.add(Smoke.new(at, s))
	for l: Array in LIGHTS:
		host.add(Light.new(at, l[0], l[1]))
	var v := _spread(host.rng, POINT_SPEED)
	host.add(Point.new(at, v, host.rng.libc_float() * POINT_LIFE + POINT_LIFE))
	for i in CHIPS:
		host.add(Chip.new(at, _spread(host.rng, CHIP_SPEED)))


static func _spread(rng: GameRng, k: float) -> Vector3:
	var x := rng.libc_float() * k - k * 0.5
	var y := rng.libc_float() * k - k * 0.5
	return Vector3(x, y, rng.libc_float() * k - k * 0.5)


## The two mirror bits of a record (+0x4d), each from a `rand`.
static func flips(rng: GameRng) -> int:
	var u := rng.rand() & 1
	return u | (rng.rand() & 1) << 1


class Bit:
	var pos := Vector3.ZERO
	var dir := Vector3.ZERO
	var offset := Vector3.ZERO
	var colour := Color.WHITE
	var cell := 0
	var turn := 0.0
	var flips := 0
	var delay := 0.0
	var life := 0.0
	var age := 0.0
	var half := HALF_MIN
	var shown := false


## FUN_002f4df8, FUN_002f4e70, FUN_002f52b8.
class Smoke extends FxTask:
	var at := Vector3.ZERO
	var how: Array
	var bits: Array[Bit] = []

	func _init(place: Vector3, args: Array) -> void:
		at = place
		how = args

	func start(host: CommandFx) -> void:
		var cells := 4                                        # both sheets draw `rand` & 3
		for i: int in how[8]:
			var b := Bit.new()
			b.pos = at
			b.colour = (how[5] as Color).lerp(how[6], host.rng.libc_float())
			b.cell = host.rng.rand() % cells
			b.turn = host.rng.libc_float()
			b.flips = FxBlast.flips(host.rng)
			b.delay = how[2] + how[3] * i
			b.life = host.rng.libc_float() * LIFE_SPREAD + how[4]
			bits.append(b)

	func step(host: CommandFx, dt: float) -> void:
		var live := false
		for b in bits:
			if 0.0 <= b.delay:                                  # a delay that ends on 0 passes here once more
				b.delay -= dt
				live = true
				if 0.0 < b.delay:
					continue
				b.shown = true
				var x := host.rng.libc_float() * 2.0 - 1.0
				var y := host.rng.libc_float() * 2.0 - 1.0
				b.dir = Vector3(x, y, host.rng.libc_float() * 2.0 - 1.0).normalized()
				b.dir *= host.rng.libc_float() * how[0] * 2.0 - how[0]
				b.pos += b.dir * JUMP
			if not b.shown:
				continue
			live = true
			var f := 1.0 - pow(1.0 - b.age / b.life, 3.0)
			b.half = how[1] * 0.5 * f + HALF_MIN
			b.offset = b.dir * dt * DRIFT * f
			b.age += dt
			if b.life <= b.age:
				b.shown = false
			else:
				b.colour.a = 1.0 - pow(b.age / b.life, 3.0)
		dead = not live

	func draw(out: FxDraw) -> void:
		var flash: bool = how[7] == FxDraw.ADD
		for b in bits:
			if b.shown:
				out.sprite(FLASH_SHEET if flash else SMOKE_SHEET, how[7], b.pos + b.offset, Vector2.ONE * b.half, b.colour, DEPTH,
						b.turn, FxDraw.CELLS_2X2 if flash else FxDraw.CELLS_4X2, b.cell, b.flips)


## FUN_002f56a8, FUN_002f56f0, FUN_002f5990.
class Light extends FxTask:
	const GROW := 1.5
	const LIFE := 10.0
	var at := Vector3.ZERO
	var half := 0.0
	var colour := Color.WHITE
	var turn := 0.0
	var flips := 0
	var life := 0.0
	var age := 0.0

	func _init(place: Vector3, size: float, tone: Color) -> void:
		at = place
		half = size * 0.5
		colour = tone

	func start(host: CommandFx) -> void:
		turn = host.rng.libc_float()
		flips = FxBlast.flips(host.rng)
		life = host.rng.libc_float() * LIFE_SPREAD + LIFE

	func step(_host: CommandFx, dt: float) -> void:
		half += GROW / life * dt
		age += dt
		dead = life <= age
		colour.a = 1.0 - age / life

	func draw(out: FxDraw) -> void:
		out.sprite(LIGHT_SHEET, FxDraw.ADD, at, Vector2.ONE * half, colour, DEPTH, turn, FxDraw.WHOLE, 0, flips)


## FUN_002f47d0, FUN_002f4810: not drawn itself.
class Point extends FxTask:
	var at := Vector3.ZERO
	var vel := Vector3.ZERO
	var life := 0.0
	var clock := 0.0
	var gravity := POINT_GRAVITY

	func _init(place: Vector3, speed: Vector3, frames: float) -> void:
		at = place
		vel = speed
		life = frames

	## The fall and the bounce on the floor (FUN_001c28b0) of the point and the chips: under the floor f the height is f - y [C code].
	func fall(host: CommandFx, dt: float) -> void:
		at += vel * dt
		vel.y -= gravity * dt
		var f := host.floor_at(at)
		if at.y < f:
			at.y = f - at.y
			vel.y *= -BOUNCE

	func step(host: CommandFx, dt: float) -> void:
		fall(host, dt)
		if PUFF_EVERY <= clock:
			host.add(Puff.new(at, life * 0.25 + 7.5))
			clock -= PUFF_EVERY
		if life < 0.0:
			dead = true
		else:
			clock += dt
			life -= dt


## FUN_002f4410, FUN_002f4438, FUN_002f46e0.
class Puff extends FxTask:
	const GROW := 0.024999999
	var at := Vector3.ZERO
	var half := HALF_MIN
	var colour := Color(0.5, 0.5, 0.5, 1.0)
	var cell := 0
	var flips := 0
	var life := 0.0
	var age := 0.0

	func _init(place: Vector3, frames: float) -> void:
		at = place
		life = frames

	func start(host: CommandFx) -> void:
		cell = host.rng.rand() & 7
		flips = FxBlast.flips(host.rng)

	func step(_host: CommandFx, dt: float) -> void:
		half += GROW * dt
		age += dt
		dead = life <= age
		var c := (1.0 - age / life) * 0.5
		colour = Color(c, c, c, c * 2.0)

	func draw(out: FxDraw) -> void:
		out.sprite(SMOKE_SHEET, FxDraw.MIX, at, Vector2.ONE * half, colour, DEPTH, 0.0, FxDraw.CELLS_4X2, cell, flips, false)


## FUN_002f49a8, FUN_002f49e0, FUN_002f4c98.
class Chip extends Point:
	const TONE := 0.29999998
	var cell := 0
	var turn := 0.0
	var flips := 0
	var alpha := 1.0

	func _init(place: Vector3, speed: Vector3) -> void:
		super(place, speed, CHIP_LIFE)
		gravity = CHIP_GRAVITY

	func start(host: CommandFx) -> void:
		cell = host.rng.rand() & 3
		turn = host.rng.libc_float()
		flips = FxBlast.flips(host.rng)

	func step(host: CommandFx, dt: float) -> void:
		fall(host, dt)
		alpha = life * CHIP_FADE
		if life < 0.0:
			dead = true
		else:
			life -= dt

	func draw(out: FxDraw) -> void:
		out.sprite(CHIP_SHEET, FxDraw.MIX, at, Vector2.ONE * CHIP_HALF, Color(TONE, TONE, TONE, alpha), DEPTH, turn,
				FxDraw.CELLS_2X2, cell, flips)
