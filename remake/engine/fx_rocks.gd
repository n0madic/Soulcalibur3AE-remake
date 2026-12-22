class_name FxRocks
extends FxTask
## Command 6014's rocks 'SHEfRoBr' and dust 'SHEfRoSp' (Dust) from the floor under a bone (B03; [C code]); its third task is
## FxShapes.Pillar with the polar sheet.  The rocks: FUN_002af0f0, FUN_002af708 and their class 0x4b6288 (FUN_002af7b0): six fly up,
## bounce with 3/8 of their speed, may split off a smaller one there, and live 80 frames at most.

const LIFE := 80.0
const COUNT := 6
const STEP := 0.16666666
const SCATTER := 0.39999998
const SHEET := 0x2e
const GRAVITY := 0.00275
const SPLIT_FAST := 0.19999999


class Rock:
	var at := Vector3.ZERO
	var v := Vector3.ZERO
	var size := 0.0                         # +0xe0
	var half := 0.0                         # its record's
	var spin := 0.0
	var turn := 0.0
	var left := 0.0
	var alpha := 0.0

	func _init(place: Vector3, speed: Vector3, k: float, frames: float, rng: GameRng) -> void:
		at = place
		v = speed
		size = k
		half = k
		left = frames
		var r := rng.libc_float()
		spin = (r + r - 1.0) * 0.01
		rng.rand()                                             # its cell, always 0


var bone: Callable
var size := 0.0
var speed := 0.0
var life := 0.0                           # a rock's
var colour := Color.WHITE
var left := LIFE
var rocks: Array[Rock] = []


func _init(at: Callable, half: float, rate: float, frames: float, tone: Color) -> void:
	bone = at
	size = half
	speed = rate
	life = frames
	colour = tone


func start(host: CommandFx) -> void:
	var rng := host.rng
	var place := (bone.call() as Transform3D).origin
	place.y = host.floor_at(place)
	for i in COUNT:
		var f := rng.libc_float() * 0.5 + 0.5
		var k := rng.libc_float() * 0.3125 + (0.375 if i & 1 else 0.6875)
		var x := (rng.libc_float() - 0.5) * SCATTER
		var z := (rng.libc_float() - 0.5) * SCATTER
		var sc := VuTrig.sincos(i * STEP)
		var v := Vector3(sc.x, f * 4.0, sc.y).normalized() * (speed * (1.375 - k))
		rocks.append(Rock.new(place + Vector3(x, 0.0, z), v, size * k, life, rng))


func step(host: CommandFx, dt: float) -> void:
	if 0.0 < left:
		left -= dt
	else:
		dead = true
	var i := 0
	while i < rocks.size():                                 # a split's rock runs in the same pass
		if not _fly(host, rocks[i], dt):
			rocks.remove_at(i)
		else:
			i += 1


## FUN_002af7b0; false at its end.
func _fly(host: CommandFx, r: Rock, dt: float) -> bool:
	var rng := host.rng
	var live := 0.0 < r.left
	if live:
		r.left -= dt
	r.alpha = colour.a * VuTrig.sin_t(r.left / LIFE * 0.25)
	r.turn += r.spin
	r.v.y -= GRAVITY
	r.at += r.v
	var ground := r.size + host.floor_at(r.at)
	if ground <= r.at.y or 0.0 < r.v.y:
		return live
	r.spin *= 0.79999995
	var fast := r.v.length()
	r.v = _random(rng) * (fast * 0.375)
	r.at.y = ground
	if (fast <= 0.01 or rng.rand() % 3 != 0) and fast <= SPLIT_FAST:
		return live
	r.half = r.size * 0.5
	var v := _random(rng) * (fast * 0.5)
	rocks.append(Rock.new(r.at, v, r.half, r.left, rng))
	return live


static func _random(rng: GameRng) -> Vector3:
	var x := rng.libc_float() - 0.5
	var y := rng.libc_float()
	return Vector3(x, y, rng.libc_float() - 0.5).normalized()


func draw(out: FxDraw) -> void:
	for r in rocks:
		out.sprite(SHEET, FxDraw.MIX, r.at, Vector2.ONE * r.half, Color(colour.r, colour.g, colour.b, r.alpha), 1.0, r.turn)


## FUN_002a6310, FUN_002a6890 and its four children of three (FUN_002a69d0): dust that spreads over the floor, growing, through a sheet
## of 32 cells.
class Dust extends FxTask:
	const COUNT := 12
	const PER_CHILD := 3
	const CHILD_STEP := 0.08333333
	const STEP := 0.3333333
	const SHEET := 0x24
	const GROW := 0.005
	const FALL := 0.00024999998
	const FALL_MAX := -0.01
	const DRAG := 0.95
	const BOUNCE := -0.79999995
	var bone: Callable
	var size := 0.0
	var speed := 0.0
	var life := 0.0
	var colour := Color.WHITE
	var left := 0.0
	var cell := 0
	var alpha := 0.0
	var at := PackedVector3Array()
	var v := PackedVector3Array()
	var turns := PackedFloat32Array()

	func _init(on: Callable, half: float, rate: float, frames: float, tone: Color) -> void:
		bone = on
		size = half
		speed = rate
		life = frames
		left = frames
		colour = tone

	func start(host: CommandFx) -> void:
		var place := (bone.call() as Transform3D).origin
		place.y = host.floor_at(place)
		for i in COUNT:
			var j := i % PER_CHILD
			var f := host.rng.libc_float()
			turns.append(host.rng.libc_float())
			var sc := VuTrig.sincos((i / PER_CHILD) * CHILD_STEP + j * STEP)
			at.append(place)
			v.append(Vector3(sc.x, -0.5, sc.y).normalized() * (speed * (f * 0.25 + 0.75) * (1.0 - (j & 1) * 0.375)))

	func step(host: CommandFx, dt: float) -> void:
		if 0.0 < left:
			left -= dt
		else:
			dead = true
		size += GROW
		cell = int((1.0 - left / life) * 31.0)
		alpha = colour.a * VuTrig.sin_t(left / life * 0.25)
		for i in COUNT:
			var u := v[i]
			u.y = maxf(u.y - FALL, FALL_MAX)
			u *= DRAG
			var p := at[i] + u
			var ground := size + host.floor_at(p)
			if p.y < ground:
				u.y *= BOUNCE
				p.y = ground
			v[i] = u
			at[i] = p

	## A step ahead: the velocity lies in the records' +0x10, which the draw (FUN_00110d30) adds to the place.
	func draw(out: FxDraw) -> void:
		for i in COUNT:
			out.sprite(SHEET, FxDraw.MIX, at[i] + v[i], Vector2.ONE * size, Color(colour.r, colour.g, colour.b, alpha), 1.0, turns[i],
					FxDraw.CELLS_8X4, cell)
