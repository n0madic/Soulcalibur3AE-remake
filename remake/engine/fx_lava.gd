class_name FxLava
extends RefCounted
## The lava's splash (docs/formats/stage-geometry.md 3.3 "Lava splash"; FUN_002ed958's branch for stage 0x11, whose lava has no
## water manager; B03 addresses, [C code]): a task of the shared effect group holds the height the fighter's slot 2 had where its
## root went under and gives every third slot a flame, its dark copy and a smoke as the slot comes down to it.  The sprites draw
## in the ordering table (sort mode 1, draw type 3: unturned, no near fade).

const STAGE := 0x11                       # a4 0310
const SLOTS := [2, 5, 8, 11, 14, 17, 20]
const FLAME_SHEET := 0x1a                 # 8 x 8: a row is a flame
const SMOKE_SHEET := 0x28                 # 4 x 2
const FLAME := Color(1.0, 0.5, 0.099999994, 1.0)
const FLAME_DARK := Color(0.5, 1.0, 1.0, 0.5)
const SMOKE_FROM := Color(1.0, 0.9, 0.79999995, 0.5)
const SMOKE_TO := Color(0.29999998, 0.19999999, 0.099999994, 0.5)
const SMOKE_RISE := 0.75                  # the smoke starts up to so far over the slot
const SMOKE_LIFE := 100.0
const SMOKE_SPREAD := 20.0
const COUNT := 5                          # a task's sprites, one more every STAGGER frames
const STAGGER := 4.0


## FUN_002f3900: `bones` = (slot) -> Transform3D, the fighter's matrices.
static func create(host: CommandFx, bones: Callable) -> void:
	host.add(Splash.new(bones))


## FUN_002f3960: not drawn itself; it ends in the update after the last slot's, or with its group.
class Splash extends FxTask:
	var bones: Callable
	var level := 0.0
	var done := PackedByteArray()

	func _init(of: Callable) -> void:
		bones = of
		level = CommandFx.place_of(bones, SLOTS[0]).y
		done.resize(SLOTS.size())

	func step(host: CommandFx, _dt: float) -> void:
		dead = true
		for i in SLOTS.size():
			if done[i]:
				continue
			dead = false
			var at := CommandFx.place_of(bones, SLOTS[i])
			if at.y > level:
				continue
			done[i] = 1
			host.add(Flame.new(at, FLAME, FxDraw.ADD))
			host.add(Flame.new(at, FLAME_DARK, FxDraw.SUB))
			at.y += host.rng.libc_float() * SMOKE_RISE
			host.add(Smoke.new(at, host.rng.libc_float() * SMOKE_SPREAD + SMOKE_LIFE))


class Bit:
	var pos := Vector3.ZERO
	var half := Vector2.ONE
	var colour := Color.WHITE
	var cell := 0
	var flips := 0
	var depth := 1.0
	var age := 0.0
	var begun := false
	var shown := false


## The part both sprite tasks share: sprite i starts at STAGGER x i of the task's clock, and the task ends in the update that finds none
## waiting or shown.
class Sprites extends FxTask:
	var bits: Array[Bit] = []
	var clock := 0.0
	var sheet := 0
	var grid := Vector2i.ONE
	var blend := FxDraw.ADD

	func begin(_host: CommandFx, _i: int, _b: Bit) -> void:
		pass

	func move(_i: int, _b: Bit, _dt: float) -> void:
		pass

	func step(host: CommandFx, dt: float) -> void:
		dead = true
		for i in bits.size():
			var b := bits[i]
			if not b.begun:
				dead = false
				if i * STAGGER > clock:
					continue
				b.begun = true
				b.shown = true
				begin(host, i, b)
			if b.shown:
				dead = false
				move(i, b, dt)
		clock += dt

	func draw(out: FxDraw) -> void:
		for b in bits:
			if b.shown:
				out.sprite(sheet, blend, b.pos, b.half, b.colour, b.depth, 0.0, grid, b.cell, b.flips, false)


## FUN_002f3448, FUN_002f3480, FUN_002f3710: 8 cells of two frames each while it rises and shrinks to nothing.
class Flame extends Sprites:
	const CELLS := 8
	const CELL_TIME := 2.0
	const RISE := 0.19999999
	const SHRINK := 0.0625
	var at := Vector3.ZERO
	var tone := Color.WHITE

	func _init(place: Vector3, colour: Color, how: int) -> void:
		at = place
		tone = colour
		blend = how
		sheet = FLAME_SHEET
		grid = FxDraw.CELLS_8X8

	func start(host: CommandFx) -> void:
		for i in COUNT:
			var b := Bit.new()
			b.pos = at
			b.colour = tone
			b.cell = host.rng.rand() % CELLS * CELLS
			bits.append(b)

	func move(_i: int, b: Bit, dt: float) -> void:
		b.pos.y += RISE * dt
		b.half -= Vector2.ONE * SHRINK * dt
		b.age += dt
		if b.age >= CELL_TIME:
			b.age -= CELL_TIME
			b.cell += 1
			b.shown = b.cell % CELLS != 0


## FUN_002f2c68, FUN_002f2cb0, FUN_002f3010: it drifts up and out from where it was made and goes from SMOKE_FROM to SMOKE_TO.
class Smoke extends Sprites:
	const CELLS := 8
	const HALF := Vector2(0.19999999, 0.5)
	const GROW := Vector2(0.5, 0.14999998)  # over its life
	const DEPTH_TASK := 0.0019999999      # the Z scale: x the task's serial % 10,
	const DEPTH_STEP := 0.0099999998      # x the sprite's number
	const DELAY := 5.0
	const SINK := 0.29999998              # a later sprite starts so much lower each
	const RISE := 0.08
	const RISE_LEAST := 0.0099999998
	const DRIFT := 0.005
	const TURN_RATE := 1.1999999          # the colour is at SMOKE_TO after 1 / so much of the life,
	const TURN_STEP := 0.049999997        # later for a later sprite,
	const FADE := 5.0                     # and the alpha falls after it
	const DIM := 0.79999995               # every third sprite stays nearer SMOKE_FROM
	var at := Vector3.ZERO
	var life := 0.0

	func _init(place: Vector3, frames: float) -> void:
		at = place
		life = frames
		blend = FxDraw.MIX
		sheet = SMOKE_SHEET
		grid = FxDraw.CELLS_4X2

	func start(host: CommandFx) -> void:
		for i in COUNT:
			var b := Bit.new()
			b.pos = at
			b.half = HALF
			b.cell = host.rng.rand() % CELLS
			b.depth = serial % 10 * DEPTH_TASK + 1.0 + i * DEPTH_STEP
			b.flips = FxBlast.flips(host.rng)
			bits.append(b)
		clock = -host.rng.libc_float() * DELAY

	func begin(host: CommandFx, i: int, b: Bit) -> void:
		b.pos.x += host.rng.libc_float() - 0.5
		b.pos.z += host.rng.libc_float() - 0.5
		b.pos.y -= i * SINK

	func move(i: int, b: Bit, dt: float) -> void:
		var left := 1.0 - b.age / life
		b.pos.y += (RISE * left * left * left + RISE_LEAST) * dt
		b.pos.x += (b.pos.x - at.x) * DRIFT * dt
		b.pos.z += (b.pos.z - at.z) * DRIFT * dt
		b.half += GROW / life * dt
		var k := b.age / life * TURN_RATE * (1.0 - i * TURN_STEP)
		var alpha := 1.0
		if k > 1.0:
			alpha = maxf(1.0 - (k - 1.0) * FADE, 0.0)
			k = 1.0
		if (serial + i) % 3 == 0:
			k *= DIM
		b.colour = SMOKE_FROM.lerp(SMOKE_TO, k)
		b.colour.a *= alpha
		b.age += dt
		b.shown = b.age <= life or alpha > 0.0
