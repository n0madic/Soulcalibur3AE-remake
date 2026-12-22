class_name FrameWarp
extends RefCounted
## Command 5015's lens and rings: pieces of the picture last shown, magnified and bent, on the shared effect group 2
## (docs/formats/motion-commands.md 5 "The lens and the rings of 5015"; B03 addresses).  [C code; the shapes, UVs, clocks and
## the draw order C state s0310_900: three lenses, six rings]
##
## * FUN_002e60c0(bone) makes a countdown (FUN_002e4bc8, class 0x4bbae8: COUNT frames on the bone) and a lens (FUN_002e4d80,
##   class 0x4bbab8) at the bone's place then, which is the frame before's (CommandFx.Source.seen) [C capture].  The countdown's update FUN_002e4c08 makes both rings (FUN_002e5298, class
##   0x4bba88) at the bone's place now and ends; a task made in the group's pass runs in it too, after the others [C state: a
##   lens of n steps goes with rings of n - 2 and n - 6].
## * The lens: a fan of 24 vertices, the centre and 22 steps of 1/22 turn on (0.6 cos, 0.5 sin) (FUN_002e4e78); its centre's
##   alpha falls by 0.0125 a frame (FUN_002e5030), the rim's is 0; a vertex takes the picture's pixel under itself x (1 - a / 2)
##   (FUN_002e50b8).
## * A ring: a strip of 72 vertices, two bands of 18 pairs, 1/17 turn a pair (FUN_002e53c0): the even ones on (cos, sin / 2)
##   with alpha a, the odd ones with alpha 0 at t (cos, sin) outside it (the first band) or t / 2 (cos, sin) inside (the
##   second).  Delay 0 / 4 frames, thickness t 1/4 / 1/8, a random turn (libc `rand`); then the radius grows by a speed of 0.45
##   less 0.04 a frame, never below 0.02, and a falls by 0.025 (FUN_002e5620).  The odd UVs are the picture under the vertex x
##   (1 - 0.175 a) in the first band, (1 + 0.175 a) in the second (FUN_002e57e0).  The colour takes the lens flare's screen
##   tint back out (`tint`: the render context's +0xd0 .. +0xdc, StageFx.tint).
## * Both stand in the view's plane at their point; the texture is the displayed buffer (FBP 0x8c), so the picture of the frame
##   before with its HUD, MODULATE, ALPHA 0x44 (Cs As + Cd (1 - As)) [C state: the packets' TEX0 0x...68229180].
## * The place in the frame [C disassembly FUN_00113388 / 0x110c58 + state]: the draw record's Z scale +0x28 is -0.001, so the
##   24-bit Z wraps to the nearest and the depth test always passes; the sort byte +0xa is 2, the fixed bucket 0x1fea of the
##   effects' ordering table: after every world effect and the stage's glow / haze (0x1fe9), before the HUD (0x1ff2 ..), and in the
##   bucket the last task first.  viewer/frame_warp_view.gd draws them there.

const TICK := 1.0                         # the effect root's dt (+0x3c)
const COUNT := 2.0                        # 0x40000000
const LENS_VERTS := 24
const LENS_STEP := 0.045454543            # 1 / 22 turn
const LENS_HALF := 0.5
const LENS_WIDE := 1.1999999
const LENS_FADE := 0.012499999
const LENS_PULL := 0.5
const RING_VERTS := 72
const RING_BAND := 36                     # the first vertex of the second band
const RING_STEP := 0.058823526            # 1 / 17 turn
const RING_FLAT := 0.5
const RING_INNER := 0.5
const RINGS := [[0.0, 0.25], [4.0, 0.125]]  # delay, thickness
const RING_SPEED := 0.45
const RING_SLOW := 0.04
const RING_SPEED_MIN := 0.02
const RING_FADE := 0.024999999
const RING_PULL := 0.175
## FUN_002e50b8 / FUN_002e57e0: s = x * 0.0015649452 * 0.625 and t = y * 0.0022371362 * 0.875 of the 1024 x 512 texture, so the
## pixel (x, y) reads the fraction (x / 639, y / 447) of the 640 x 448 picture.
const UV_SPAN := Vector2(639.0, 447.0)


## The countdown to the rings on its bone.
class Count:
	var at: Callable                        # () -> Vector3: the bone's place
	var left := COUNT                       # +0x58
	var dead := false


class Lens:
	var pos := Vector3.ZERO                 # +0xc0
	var alpha := 1.0                        # the centre vertex's
	var dead := false


class Ring:
	var pos := Vector3.ZERO                 # +0xc0
	var delay := 0.0                        # +0xd0
	var turn := 0.0                         # +0xd4
	var radius := 0.0                       # +0xd8
	var speed := RING_SPEED                 # +0xdc
	var thick := 0.0                        # +0xe0
	var alpha := 1.0                        # the even vertices'
	var colour := Color.WHITE
	var dead := false


var tasks: Array = []                       # Count / Lens / Ring in the group's order
var rng := GameRng.seeded(0)                # libc rand: the host's (BoutViewer)
var tint := Color(0, 0, 0, 0)               # the render context's +0xd0 .. +0xdc (StageFx.tint)


## FUN_002e60c0 on a bone; `at`: () -> its place (Vector3) at the countdown's end, `seen` what the command's case reads.
func start(at: Callable, seen: Vector3) -> void:
	var c := Count.new()
	c.at = at
	tasks.append(c)
	var l := Lens.new()
	l.pos = seen
	tasks.append(l)


func clear() -> void:
	tasks.clear()


## One pass of the group's updates; the tasks it makes run in it too.
func step(dt := TICK) -> void:
	var i := 0
	while i < tasks.size():
		var t: Variant = tasks[i]
		if t is Count:
			_count_step(t, dt)
		elif t is Lens:
			lens_step(t, dt)
		else:
			ring_step(t, tint, dt)
		i += 1
	tasks = tasks.filter(func(t: Variant) -> bool: return not t.dead)


## FUN_002e4c08.
func _count_step(c: Count, dt: float) -> void:
	if c.left <= 0.0:
		var p: Vector3 = c.at.call()
		for r: Array in RINGS:
			var g := Ring.new()
			g.pos = p
			g.delay = r[0]
			g.thick = r[1]
			g.turn = rng.libc_float()
			tasks.append(g)
		c.dead = true
	c.left -= dt


## FUN_002e5030.
static func lens_step(l: Lens, dt := TICK) -> void:
	l.alpha -= dt * LENS_FADE
	l.dead = l.alpha < 0.0


## FUN_002e5620.
static func ring_step(g: Ring, frame_tint := Color(0, 0, 0, 0), dt := TICK) -> void:
	if 0.0 < g.delay:
		g.delay -= 1.0
		return
	g.radius += g.speed * dt
	g.speed = maxf(g.speed - dt * RING_SLOW, RING_SPEED_MIN)
	g.alpha -= dt * RING_FADE
	var k := 1.0 - frame_tint.a
	g.colour = Color(k / (frame_tint.r + 1.0), k / (frame_tint.g + 1.0), k / (frame_tint.b + 1.0))
	g.dead = g.alpha <= 0.0


## The lenses and rings to draw, in the bucket's order (the last task first).
func draws() -> Array:
	var out := tasks.filter(func(t: Variant) -> bool: return t is Lens or t is Ring and t.radius > 0.0)
	out.reverse()
	return out


## FUN_002e4e78: the lens's vertices in the view's plane (x to the left, y up).
static func lens_points() -> PackedVector2Array:
	var out := PackedVector2Array([Vector2.ZERO])
	for i in LENS_VERTS - 2:
		var sc := VuTrig.sincos(i * LENS_STEP)
		out.append(Vector2(sc.y * LENS_HALF * LENS_WIDE, sc.x * LENS_HALF))
	out.append(out[1])
	return out


## The points of the picture the lens's vertices take, in the same plane.
static func lens_reads(points: PackedVector2Array, alpha: float) -> PackedVector2Array:
	return Transform2D().scaled(Vector2.ONE * (1.0 - alpha * LENS_PULL)) * points


## FUN_002e53c0: a ring's vertices of radius 1 without its turn.
static func ring_points(thick: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for band in 2:
		var reach := thick if band == 0 else -thick * RING_INNER
		for i in RING_BAND / 2:
			var sc := VuTrig.sincos(i * RING_STEP)
			var on := Vector2(sc.y, sc.x * RING_FLAT)
			out.append(on)
			out.append(on + Vector2(sc.y, sc.x) * reach)
	return out


## The points of the picture a ring's vertices take, before its radius and turn.
static func ring_reads(points: PackedVector2Array, alpha: float) -> PackedVector2Array:
	var out := points.duplicate()
	for i in range(1, out.size(), 2):
		out[i] *= 1.0 - RING_PULL * alpha if i < RING_BAND else 1.0 + RING_PULL * alpha
	return out


## The turn and the radius of a ring's points: v x Rz(turn) x radius (FUN_001013e8, FUN_00101110).
static func placed(points: PackedVector2Array, radius: float, turn: float) -> PackedVector2Array:
	var sc := VuTrig.sincos(turn)
	return Transform2D(Vector2(sc.y, sc.x) * radius, Vector2(-sc.x, sc.y) * radius, Vector2.ZERO) * points


## [points, the points they read, colours, triangle indices] of a lens or ring, in the view's plane about its place.
static func shape(t: Variant) -> Array:
	var points: PackedVector2Array
	var reads: PackedVector2Array
	var colours := PackedColorArray()
	var tris := PackedInt32Array()
	if t is Lens:
		points = lens_points()
		reads = lens_reads(points, t.alpha)
		for i in points.size():
			colours.append(Color(1, 1, 1, clampf(t.alpha, 0.0, 1.0) if i == 0 else 0.0))
		for i in range(1, points.size() - 1):           # GS PRIM 5
			tris.append_array([0, i, i + 1])
	else:
		var flat := ring_points(t.thick)
		points = placed(flat, t.radius, t.turn)
		reads = placed(ring_reads(flat, t.alpha), t.radius, t.turn)
		for i in points.size():
			colours.append(Color(t.colour, clampf(t.alpha, 0.0, 1.0) if i % 2 == 0 else 0.0))
		for i in points.size() - 2:                     # GS PRIM 4
			tris.append_array([i, i + 1, i + 2])
	return [points, reads, colours, tris]
