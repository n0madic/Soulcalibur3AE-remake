class_name HitBurst
extends FxTask
## A particle burst of the hit-effect spawner FUN_00280108 [B03; A10 FUN_002806c0] (made by FUN_0027fbf8, frame FUN_0027f588, end
## FUN_0027f8c8; docs/06-combat-logic.md 8.0.2 "The body's impact"): a task of the shared group with 8 particles (7 against a wall), sprites
## of draw type 3 on a flip book of the effect set, its numbers copied from the 0xc0-byte row 0x464a50 + 0xc0 row.
## The making: each particle starts `spread` from the point in a random direction; its velocity is a random vector in the cube
## -0.5 .. 0.5 plus the ring vector (cos, 0, sin of i / n + r - 1/2 turns) x the ring's speed (x 1.5 against a wall), normalised, x r x
## the speed, turned into the burst's frame (against a wall the shortest arc FUN_00100618 that takes +Y onto the slam's normal).  The draws
## are MT19937's (GameRng), nine a particle: the flip (int & 3) first, then the offset's x, y, z, the ring's r, the cube's x, y, z and the
## speed's r.  The script's size scales the speed and the half size, its strength the ring.
## The frame: alpha -= `fade`; every particle: the cell of the counter as it was, at most the last; counter += `rate`, scale += `grow`,
## position += velocity, velocity += the rise in the burst's frame.  It ends in the frame that finds every counter at the end.
## The colour of rows 0 and 1 is the word of the surface class in the table 0x465718, which nothing writes: 0, so the ground's dust darkens
## what it covers (against a wall the row's own grey) [C capture: commands_impact1.json, tests/test_command_capture.gd].

const DUST := 1                          # the kind 1 of command 2018, and against a wall (kind 0xf)
const FLASH := 8                         # the kind 8 of command 2019 ...
const FLASH_SMOKE := 9                   # ... and the row of its larger bursts
const DRAWS := 9                         # MT19937's a particle, the flip's among them
const GROUND_COUNT := 8                  # particles: the placement mode, 8 on the ground, 7 against a wall
const WALL_COUNT := 7
const WALL_RING := 1.5
const WALL_COLOUR := Vector3i(0x88, 0x88, 0x88)
const MOST := 0x80                       # DAT_00465710: with so many alive none is made
const RISE := 0.00049999997
const ROWS := {
	DUST: {sheet = 0x24, blend = FxDraw.MIX, grid = FxDraw.CELLS_8X4, colour = Vector3i.ZERO, z = 1.05, speed = 0.029999999, half = 0.099999994,
			scale = 0.29999998, grow = 0.089999996, spread = 0.049999997, ring = 10.0, first = 15.0, last = 31, end = 32, rate = 0.59999996,
			alpha = 254.0, fade = 5.0, times = 1},
	FLASH: {sheet = 0x1a, blend = FxDraw.ADD, grid = Vector2i(4, 4), colour = Vector3i(0xf0, 0x88, 0x22), z = 1.1999999,
			speed = 0.024999999, half = 0.079999998, scale = 0.59999996, grow = 0.19999999, spread = 0.049999997, ring = 9.0, first = 8.0,
			last = 15, end = 16, rate = 0.39999998, alpha = 240.0, fade = 2.0, times = 2},
	FLASH_SMOKE: {sheet = 0x24, blend = FxDraw.MIX, grid = FxDraw.CELLS_8X4, colour = Vector3i(0xa0, 0xa0, 0xa0),
			z = 1.1999999, speed = 0.02, half = 0.11, scale = 0.099999994, grow = 0.024999999, spread = 0.049999997, ring = 9.5, first = 15.0,
			last = 31, end = 30, rate = 0.42999998, alpha = 228.0, fade = 2.0, times = 1}}

var row: Dictionary
var colour := Vector3i.ZERO              # bytes 0 .. 255, as the alpha: the packets hold half of them (GsDepth.of_bytes)
var alpha := 0.0                         # +0xe0
var ring := 0.0                          # +0xbc: of the making
var half := 0.0                          # the particles' +0x30, equal in all
var scale := 0.0                         # their +0x40
var rise := Vector3.ZERO                 # +0x90
var at := PackedVector3Array()
var v := PackedVector3Array()
var counters := PackedFloat32Array()
var cells := PackedInt32Array()
var flips := PackedInt32Array()


## FUN_0027fbf8 at `point` with the script's `size` and `strength`; `wall` its slam's normal, zero on the ground.
func _init(rng: GameRng, which: int, point: Vector3, size: float, strength: float, wall := Vector3.ZERO) -> void:
	row = ROWS[which]
	var against := wall != Vector3.ZERO
	var frame := frame_to(wall) if against else Basis.IDENTITY
	var n := WALL_COUNT if against else GROUND_COUNT
	ring = float(row.ring) * strength * (WALL_RING if against else 1.0)
	colour = WALL_COLOUR if against else row.colour
	alpha = row.alpha
	half = float(row.half) * size
	scale = row.scale
	rise = frame * Vector3(0.0, RISE, 0.0)
	for i in n:
		flips.append(rng.mt_int() & 3)
		at.append(point + _cube(rng).normalized() * float(row.spread))
		var t := (float(i) / n + rng.mt_float() - 0.5) * TAU
		var way := (_cube(rng) + Vector3(cos(t), 0.0, sin(t)) * ring).normalized()
		v.append(frame * (way * (rng.mt_float() * float(row.speed) * size)))
		counters.append(row.first)
		cells.append(int(row.first))


static func _cube(rng: GameRng) -> Vector3:
	var x := rng.mt_float() - 0.5
	var y := rng.mt_float() - 0.5
	return Vector3(x, y, rng.mt_float() - 0.5)


## The shortest-arc frame that turns +Y onto `normal` (FUN_00100618 then FUN_00101dd0).
static func frame_to(normal: Vector3) -> Basis:
	var n := normal.normalized()
	if n.is_zero_approx():
		return Basis.IDENTITY
	var axis := Vector3.UP.cross(n)
	if axis.length() < 1e-6:
		return Basis.IDENTITY if n.y > 0.0 else Basis(Vector3.RIGHT, PI)
	return Basis(axis.normalized(), Vector3.UP.angle_to(n))


func step(_host: CommandFx, _dt: float) -> void:
	alpha -= float(row.fade)
	scale += float(row.grow)
	dead = true
	for i in at.size():
		var was := int(counters[i])
		if was < int(row.end):
			dead = false
		counters[i] += float(row.rate)
		at[i] += v[i]
		v[i] += rise
		cells[i] = mini(was, int(row.last))


func draw(out: FxDraw) -> void:
	var c := GsDepth.of_bytes(colour, int(alpha) & 0xff)
	for i in at.size():
		out.sprite(int(row.sheet), int(row.blend), at[i], Vector2.ONE * (half * scale), c, float(row.z), 0.0, row.grid, cells[i], flips[i], false)
