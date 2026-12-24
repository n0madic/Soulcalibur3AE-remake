class_name FxShapes
extends RefCounted
## The task shapes of the commands 6000 .. 6015 (B03; [C code]): the wave of six cones on a bone (6000 'SHEfShWa', 6001 the hits' own),
## the pillar of 13 columns (6012, 6014 'SHEfPiGr') and the spark mesh (6015 'SHEfClDs').


## 6000 (FUN_002abcc0, `whole`) and 6001 (FUN_002acd20): EffectObjects' wave with the command's numbers.
class Wave extends FxTask:
	var bone: Callable                      # () -> Transform3D: its init reads the matrix
	var like: EffectObjects.Piece
	var blend := FxDraw.ADD
	var pieces: Array[EffectObjects.Piece] = []

	func _init(at: Callable, p: EffectObjects.Piece, mix: int) -> void:
		bone = at
		like = p
		blend = mix

	func start(_host: CommandFx) -> void:
		like.xf = bone.call()
		pieces = EffectObjects.wave_pieces(like)

	func step(_host: CommandFx, dt: float) -> void:
		for p in pieces:
			EffectObjects.piece_step(p, dt)
		dead = pieces[0].dead                                  # one life for all

	func draw(out: FxDraw) -> void:
		for p in pieces:
			var tones := PackedColorArray()
			for a in p.alpha:
				tones.append(Color(p.colour.r, p.colour.g, p.colour.b, a))
			out.strip(p.sprite, blend, p.xf * p.pos, p.uv, tones, 1.0, true)


## 6015 (FUN_002a5858 with no base velocity).
class SparkMesh extends FxTask:
	var bone: Callable
	var colour := Color.WHITE
	var size := 0.0
	var speed := 0.0
	var life := 0.0
	var blend := FxDraw.ADD
	var sparks: Array[EffectObjects.Spark] = []

	func _init(at: Callable, tone: Color, mix: int, half: float, rate: float, frames: float) -> void:
		bone = at
		colour = tone
		blend = mix
		size = half
		speed = rate
		life = frames

	func start(host: CommandFx) -> void:
		sparks = EffectObjects.mesh_sparks(host.rng, (bone.call() as Transform3D).origin, Vector3.ZERO, colour, size, speed, life)
		if host.on_mesh.is_valid():
			host.on_mesh.call()

	func step(host: CommandFx, dt: float) -> void:
		for s in sparks:
			EffectObjects.step_spark(host.rng, s, host.ground, dt)
		sparks = sparks.filter(func(s: EffectObjects.Spark) -> bool: return not s.dead)
		dead = sparks.is_empty()

	func draw(out: FxDraw) -> void:
		for s in sparks:
			out.sprite(s.sprite, blend, s.pos, Vector2.ONE * s.size, s.colour, 1.0, s.turn, FxDraw.CELLS_2X2, s.cell)


## FUN_002a6bb0, FUN_002a7330, FUN_002a7450: 13 pairs of vertices about the upright axis at the floor under the bone, the low one on
## the base radius with the colour's alpha x sin(what is left of the life / 4 turn), the high one on the far radius with alpha 0,
## its height off by up to 1/16 anew each frame.
class Pillar extends FxTask:
	const PAIRS := 13
	const STEP := 0.08333333
	const JITTER := 0.125
	const TURN := 0.0625
	const POLAR_TURN := 1.75                               # class 0x4b5f20 (FUN_002a7048): the sheet's disc about its centre
	const POLAR_STEP := 0.08324999
	const POLAR_LOW := 0.015625
	var bone: Callable
	var frame := Transform3D.IDENTITY                      # +0x80
	var polar := false
	var sheet := 0
	var blend := FxDraw.ADD
	var colour := Color.WHITE
	var height := 0.0                                      # +0xd0, +0xd4 a frame
	var rise := 0.0
	var far := 0.0                                         # +0xd8, +0xdc
	var spread := 0.0
	var base := 0.0                                        # +0xe0, +0xe4
	var widen := 0.0
	var life := 0.0                                        # +0xec
	var left := 0.0
	var turn := 0.0
	var points := PackedVector3Array()
	var tones := PackedColorArray()
	var uvs := PackedVector2Array()

	func start(host: CommandFx) -> void:
		left = life
		var at := (bone.call() as Transform3D).origin
		at.y = host.floor_at(at)
		frame = Transform3D(StageAnim.euler(0.0, 0.0, 0.25), at)      # its x up
		for i in PAIRS:
			host.rng.rand()                                      # the shape's heights, drawn again before the first draw
			if polar:
				var sc := VuTrig.sincos(POLAR_TURN + i * POLAR_STEP)
				var d := Vector2(sc.y, sc.x)
				uvs.append(d * POLAR_LOW + Vector2(0.5, 0.5))
				uvs.append(d * 0.5 + Vector2(0.5, 0.5))
			else:
				uvs.append(Vector2(i & 1, 1.0))
				uvs.append(Vector2(i & 1, 0.0))

	func step(host: CommandFx, dt: float) -> void:
		if 0.0 < left:
			left -= dt
		else:
			dead = true
		height += rise * dt
		far += spread * dt
		base += widen * dt
		turn += (host.rng.libc_float() - 0.5) * dt * TURN
		if turn < 1.0:
			turn -= 1.0
		points.clear()
		tones.clear()
		var a := colour.a * VuTrig.sin_t(left / life * 0.25)
		for i in PAIRS:
			var sc := VuTrig.sincos(turn + i * STEP)
			points.append(frame * Vector3(0.0, base * sc.y, base * sc.x))
			points.append(frame * Vector3(height + height * (host.rng.libc_float() * JITTER - JITTER * 0.5), far * sc.y, far * sc.x))
			tones.append(Color(colour.r, colour.g, colour.b, a))
			tones.append(Color(colour.r, colour.g, colour.b, 0.0))

	func draw(out: FxDraw) -> void:
		out.strip(sheet, blend, points, uvs, tones, 1.0)
