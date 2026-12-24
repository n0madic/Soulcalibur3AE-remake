class_name GrassPool
extends RefCounted
## The particle pool "Grass" (kind 4 of the effect pools DAT_0053e7b8; A10 create FUN_0027f408(4), init FUN_0027ebf0, frame
## FUN_0027eda8, end FUN_0027efe0, spawn FUN_002813a8; docs/06-combat-logic.md 8.0.10): blades kicked up by a foot on grass
## (FUN_001bcef0: one blade every other frame while an ankle is within 0.3 m of a grass floor, at the ankle lowered by the lift
## threshold) and by FUN_002806c0's hits on grass (four).  Its config is the 0xc0-byte row 0x465350: 16 particles, the effect
## set's sprite 0x25 (a2/0000 sprite 37, the texture list PTR_DAT_0043f830 + 0x34: FUN_00206118 marks it) through the UV table
## 0x53df30 (an 8 x 4 grid's bottom row; a particle takes cell 2 or 3 at random), white at alpha 196 in bytes (`GsDepth.of_bytes`: the
## packets' 128 and 98), mix blend (0x44).
## Spawn: the oldest particle when none is free; position = the point, velocity = normalize((r - 0.5) x 3 + (0, 0.2, 0)) x
## 0.01 r, counter 0, its phase 0 at the rate 1 / 36.  Frame (not while paused): counter += 1 (the particle ends at 120),
## position += velocity, velocity += (0, -0.00015, 0); the stage wind at the blade x 1.8 moves it, its spin +0x3c grows by
## cos(2 |w|) turns, the phase by 2 |w| a frame and the blade's height is 0.1 cos(phase).
## The draws (GameRng): the init takes each particle's flip from MT19937 (int & 3), then its cell from libc rand (& 1); a spawn
## draws MT19937's z, y, x and the speed's r [C: A10 FUN_0027ebf0, FUN_002813a8].

const COUNT := 16
const SPRITE := 37
const LIFE := 120
const ALPHA := 196
const WHITE := Vector3i(255, 255, 255)
const LIFT := Vector3(0.0, 0.19999999, 0.0)    # config +0x30
const GRAVITY := Vector3(0.0, -0.00014999999, 0.0)  # config +0x40
const SPEED := 0.01                            # config +0x50
const SCALE := 0.5                             # config +0x54: the records' half width / height (+0x30 / +0x34)
const HALF := 0.099999994                      # config +0x58: their scale (+0x40 / +0x44)
const WIND := 1.8                              # config +0xa8
const RATE := 0.0277777761                     # config +0xac: the first phase rate
const GRID := Vector2i(8, 4)
const ROW := 3                                 # table 0x53df30 starts at v 0.75

var parts: Array = []                          # [{on, pos, vel, counter, alpha, phase, rate, spin, cell, flip, frame}]
var rng: GameRng
var tex: Texture2D
var mesh: MeshInstance3D
var frame := 0


func _init(generator: GameRng, texture: Texture2D = null) -> void:
	rng = generator
	tex = texture
	for i in COUNT:                             # FUN_0027ebf0: the template 0x465a10 with the config's values
		var flip := rng.mt_int() & 3
		var cell := (rng.rand() & 1) + 2
		parts.append({on = false, pos = Vector3.ZERO, vel = Vector3.ZERO, counter = 0.0, alpha = ALPHA, phase = 0.0,
				rate = RATE, spin = 0.0, cell = cell, flip = flip, frame = 0, half_y = HALF})


## FUN_002813a8(point, n).
func spawn(point: Vector3, n := 1) -> void:
	for k in n:
		var pick := -1
		var oldest := 0x7fffffff
		for i in COUNT:
			if not parts[i].on:
				pick = i
				break
			if int(parts[i].frame) < oldest:
				oldest = int(parts[i].frame)
				pick = i
		var p: Dictionary = parts[pick]
		p.frame = frame
		p.rate = RATE
		p.phase = 0.0
		p.alpha = ALPHA
		p.on = true
		p.pos = point
		p.counter = 0.0
		var z := rng.mt_float() - 0.5
		var y := rng.mt_float() - 0.5
		var x := rng.mt_float() - 0.5
		p.vel = (Vector3(x, y, z) + LIFT).normalized() * (rng.mt_float() * SPEED)


## FUN_0027eda8: one frame; `wind_at(point) -> Vector3` the stage wind (FUN_001efee0), `paused` the pause controller.
func step(wind_at: Callable = Callable(), paused := false) -> void:
	frame += 1
	if paused:
		return
	for p in parts:
		if not p.on:
			continue
		var c: float = p.counter
		p.counter = c + 1.0
		p.pos += p.vel
		p.vel += GRAVITY
		if c >= LIFE:
			p.on = false
		var w: Vector3 = (wind_at.call(p.pos) as Vector3) * WIND if wind_at.is_valid() else Vector3.ZERO
		p.pos += w
		var s := 2.0 * w.length()
		p.rate = s
		p.spin += cos(s * TAU)
		p.half_y = HALF * cos(float(p.phase) * TAU)
		p.phase = float(p.phase) + s


func live() -> int:
	return parts.filter(func(p): return p.on).size()


## The blades as camera-facing quads (the mix blend, the texture's alpha), cell 2 / 3 of the bottom row.
func draw(camera: Transform3D) -> void:
	if mesh == null:
		return
	var right := camera.basis.x
	var up := camera.basis.y
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var col := PackedColorArray()
	for p in parts:
		if not p.on:
			continue
		var c := GsDepth.stored(GsDepth.of_bytes(WHITE, int(p.alpha)))
		var u0 := float(p.cell) / GRID.x
		var us := [u0, u0 + 1.0 / GRID.x]
		var vs := [float(ROW) / GRID.y, 1.0]
		if int(p.flip) & 1:
			us.reverse()
		if int(p.flip) & 2:
			vs.reverse()
		var a := float(p.spin) * TAU
		var r := (right * cos(a) + up * sin(a)) * HALF * SCALE
		var h := (up * cos(a) - right * sin(a)) * float(p.half_y) * SCALE
		var pos: Vector3 = p.pos
		var q := [pos - r + h, pos + r + h, pos - r - h, pos + r - h]
		var t := [Vector2(us[0], vs[0]), Vector2(us[1], vs[0]), Vector2(us[0], vs[1]), Vector2(us[1], vs[1])]
		for k in [0, 1, 2, 2, 1, 3]:
			v.append(q[k])
			uv.append(t[k])
			col.append(c)
	StageSplash._fill(mesh, v, uv, col)
