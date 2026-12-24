class_name FxSwarm
extends RefCounted
## The sprites on key curves of the commands 5008 'abyssb' (Aura) and 5012 'mistM' (Mist) (B03; [C code]).  A key is [a, b, period, kind]:
## FUN_002f16b0 gives a (1 - x) + b x for the phase t / period of the clock, x bent by the kind (`curve`).

const HOLD := 0                           # the kinds: a itself,
const LINEAR := 1
const TRIANGLE := 2                       # to b and back
const EASE := 3                           # 1 - (1 - x)^2
const TRIANGLE_EASE := 4
const SINE := 5                           # there and back on a cosine
const RANDOM := 6                         # libc `rand`, drawn at each evaluation


static func curve(t: float, key: Array, rng: GameRng) -> float:
	var x := fmod(t / float(key[2]), 1.0)
	match int(key[3]):
		HOLD:
			x = 0.0
		TRIANGLE:
			x = _fold(x)
		EASE:
			x = 1.0 - (1.0 - x) * (1.0 - x)
		TRIANGLE_EASE:
			x = 1.0 - (1.0 - _fold(x)) * (1.0 - _fold(x))
		SINE:
			x = 1.0 - (VuTrig.cos_t(x) + 1.0) * 0.5
		RANDOM:
			x = rng.libc_float()
	return float(key[0]) * (1.0 - x) + float(key[1]) * x


static func _fold(x: float) -> float:
	return (1.0 - x) * 2.0 if 0.5 <= x else x + x


## 5008 (FUN_002f10f8, FUN_002f1608), in the side's group: it holds six sprites of the shared group (Glow) on its bone.
class Aura extends FxTask:
	## Sheet, ALPHA, colour, the turn's, the half size's and the alpha's key (0x4d87b8 ..).
	const GLOWS := [
		[0x1e, FxDraw.SUB, Color(0, 1, 0), [0.0, 1.0, 1.0, RANDOM], [0.54999995, 0.75, 7.0, TRIANGLE], [0.5, 0.75, 70.0, TRIANGLE]],
		[7, FxDraw.ADD, Color.WHITE, [0.0, 0.0, 1.0, HOLD], [0.5, 0.65, 80.0, TRIANGLE], [0.75, 1.0, 70.0, TRIANGLE]],
		[0x1e, FxDraw.SUB, Color.WHITE, [0.0, 1.0, 1.0, RANDOM], [0.25, 0.5, 1.0, RANDOM], [0.5, 1.0, 70.0, HOLD]],
		[7, FxDraw.ADD, Color.WHITE, [0.0, 0.0, 1.0, HOLD], [0.35, 0.45, 100.0, TRIANGLE], [0.75, 1.0, 70.0, TRIANGLE]],
		[0x1e, FxDraw.SUB, Color.WHITE, [0.0, 1.0, 1.0, RANDOM], [0.54999995, 0.75, 7.0, TRIANGLE], [0.5, 0.75, 70.0, TRIANGLE]],
		[6, FxDraw.SUB, Color.WHITE, [0.0, 1.0, 1.0, RANDOM], [0.5, 1.0, 70.0, TRIANGLE], [1.0, 1.0, 70.0, HOLD]]]
	var bone: Callable
	var life := 0.0
	var size := 0.0
	var glows: Array[Glow] = []

	func _init(host: CommandFx, at: Callable, frames: float, scale: float) -> void:
		bone = at
		life = frames
		size = scale
		for g: Array in GLOWS:
			glows.append(Glow.new(g))
			host.add(glows[-1])

	func step(_host: CommandFx, dt: float) -> void:
		for g in glows:
			g.at = (bone.call() as Transform3D).origin
			g.scale = size
			g.left = Glow.AFTER
		life -= dt
		dead = life <= 0.0


## Class 0x4bbf38 (FUN_002f0d28, FUN_002f0f58): held at its full strength by its aura, it goes out in 10 frames after it.
class Glow extends FxTask:
	const AFTER := 10.0
	const DEPTH := 1.05
	var how := []
	var at := Vector3.ZERO                  # +0xf0
	var scale := 0.0                        # +0x100, 0 until the aura's first update
	var left := AFTER                       # +0x104
	var age := 0.0
	var turn := 0.0
	var half := 0.0
	var alpha := 0.0

	func _init(row: Array) -> void:
		how = row

	func step(host: CommandFx, dt: float) -> void:
		turn = FxSwarm.curve(age, how[3], host.rng)
		half = FxSwarm.curve(age, how[4], host.rng) * scale * left / AFTER
		alpha = FxSwarm.curve(age, how[5], host.rng) * left / AFTER
		age += dt
		left -= dt
		dead = left <= 0.0

	func draw(out: FxDraw) -> void:
		var c: Color = how[2]
		if 0.0 < half:
			out.sprite(how[0], how[1], at, Vector2.ONE * half, Color(c.r, c.g, c.b, alpha), DEPTH, turn)


## 5012 (FUN_002f65b0, FUN_002f6608, FUN_002f6770), in the side's group: every other frame of its life a puff leaves the bone along its x turned
## by the command's angles.
class Mist extends FxTask:
	const EVERY := 2.0
	var bone: Callable
	var life := 0.0                         # +0x70
	var turn := Basis.IDENTITY              # +0x80 about y, +0x84 about z
	var cloud: Cloud
	var clock := 0.0

	func _init(at: Callable, frames: float, puffs: Cloud, angles: Basis) -> void:
		bone = at
		life = frames
		cloud = puffs
		turn = angles

	func start(host: CommandFx) -> void:
		host.add(cloud)

	func step(host: CommandFx, dt: float) -> void:
		var xf: Transform3D = bone.call()
		if clock <= 0.0:
			clock += EVERY
			var v := xf.basis * (turn * Vector3.RIGHT)
			v.x += host.rng.libc_float() * 0.5 - 0.25
			v.y += host.rng.libc_float() * 0.5 - 0.25
			v.z += host.rng.libc_float() * 0.5 - 0.25
			cloud.emit(xf.origin, v, host.rng)
		clock -= dt
		life -= dt
		dead = life <= 0.0


## The mist's puffs (class 0x4bc238: FUN_002f5f08, FUN_002f6210, FUN_002f6318), in the shared group: each speeds up and grows from nothing and
## fades, linearly in its life.
class Cloud extends FxTask:
	const SHEET := 0x28
	const DEPTH := 1.02
	var life := 0.0                         # +0x110
	var speed := []                         # the keys +0xc0, +0xd0, +0xe0
	var size := []
	var fade := []
	var colour := Color.WHITE
	var puffs: Array[Dictionary] = []       # the slots; {} is free
	var idle := 0.0                         # +0x2c

	func _init(frames: float, rate: float, half: float, tone: Color) -> void:
		life = frames
		speed = [0.0, rate, frames, FxSwarm.LINEAR]
		size = [0.0, half, frames, FxSwarm.LINEAR]
		fade = [1.0, 0.0, frames, FxSwarm.LINEAR]
		colour = tone
		idle = frames
		puffs.resize(int(frames * 0.5))
		puffs.fill({})

	func emit(at: Vector3, v: Vector3, rng: GameRng) -> void:
		idle = life
		for i in puffs.size():
			if puffs[i].is_empty():
				puffs[i] = {at = at, v = v, age = 0.0, half = 0.0, alpha = colour.a, turn = rng.libc_float()}
				return

	func step(host: CommandFx, dt: float) -> void:
		var live := false
		for i in puffs.size():
			var p := puffs[i]
			if p.is_empty():
				continue
			p.at += p.v * FxSwarm.curve(p.age, speed, host.rng) * dt
			p.half = FxSwarm.curve(p.age, size, host.rng)
			p.alpha = FxSwarm.curve(p.age, fade, host.rng)
			if life <= p.age:
				puffs[i] = {}
			else:
				live = true
				p.age += dt
		idle -= dt
		dead = not live and idle <= 0.0

	func draw(out: FxDraw) -> void:
		for p in puffs:
			if not p.is_empty():
				out.sprite(SHEET, FxDraw.MIX, p.at, Vector2.ONE * p.half, Color(colour.r, colour.g, colour.b, p.alpha), DEPTH,
						p.turn, FxDraw.CELLS_4X2)
