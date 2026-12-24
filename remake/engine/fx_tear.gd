class_name FxTear
extends FxTask
## Command 6027's tear (B03 class 0x4b5fb8: FUN_002a8cf0, FUN_002a9150, FUN_002a9460; [C code]): a drop falls from the point the command
## found its slot at (the scripts name the eye slots 64 / 72), a line of a growing tail; on the floor the tail runs out into a growing
## disc, and a stain (Stain) spreads.  With ALPHA index 4 (0x49, every call's) it only lights up what lies behind it.

const GRAVITY := 0.0019999999
const SIZE := 0.0059999996                # the case's defaults
const TAIL := 0.018499998
const RATE := 0.005
const DRAIN := 2.5                        # on the floor the tail loses this x its rate a frame
const SPREAD := 0.0009999999              # and the drop grows
const STAIN_SIZE := 2.0
const FADE_FROM := 5.0                    # metres to the eye: each drawn frame takes (distance - 5) / 10 of the alpha away
const FADE_TO := 15.0

var at := Vector3.ZERO                    # +0x50
var v := Vector3.ZERO                     # +0x60
var colour := Color.WHITE                 # +0x70
var blend := FxDraw.MIX                   # +0x80
var size := SIZE                          # +0x88
var tail := TAIL                          # +0x8c
var rate := RATE                          # +0x90
var down := false                         # +0x94


func _init(place: Vector3, tone: Color, how: int, half: float, grow: float) -> void:
	at = place
	colour = tone
	blend = how
	size = half
	rate = grow


func step(host: CommandFx, _dt: float) -> void:
	if down:
		tail -= rate * DRAIN
		size += SPREAD
		dead = tail < 0.0
		return
	tail += rate
	v.y -= GRAVITY
	at += v
	var ground := host.floor_at(at)
	if at.y < ground:
		down = true
		at.y = ground
		host.add(Stain.new(at, size * STAIN_SIZE, colour, blend))


## The disc is drawn with the alpha of the frame before's fade, the line with this one's.
func draw(out: FxDraw) -> void:
	out.disc(blend, at, size, Color(colour, 0.0), colour)
	var far := out.camera.origin.distance_to(at)
	if far > FADE_TO:
		colour.a = 0.0
	elif far >= FADE_FROM:
		colour.a *= 1.0 - (far - FADE_FROM) / (FADE_TO - FADE_FROM)
	out.line(blend, at, at - v.normalized() * tail, colour, Color(colour, 0.0))


## FUN_002b2a80, FUN_002b2e50 (class 0x4b6438): the stain on the floor, a sheet that grows, comes and goes.
class Stain extends FxTask:
	const LIFE := 60.0
	const GROW := 0.0019999999
	const SHEET := 0x26
	const LIFT := 0.0009999999
	const CORNERS := [Vector3(-1, 0, 1), Vector3(-1, 0, -1), Vector3(1, 0, 1), Vector3(1, 0, -1)]
	const UVS := [Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(0, 1)]
	var at := Vector3.ZERO                    # +0xb0
	var size := 0.0                           # +0xd0
	var colour := Color.WHITE                 # +0xc0
	var blend := FxDraw.MIX                   # +0x50
	var left := LIFE                          # +0x2c
	var alpha := 0.0

	func _init(place: Vector3, half: float, tone: Color, how: int) -> void:
		at = place + Vector3(0.0, LIFT, 0.0)
		size = half
		colour = tone
		blend = how

	func step(_host: CommandFx, dt: float) -> void:
		if 0.0 < left:
			left -= dt
		else:
			dead = true
		size += GROW
		alpha = colour.a * VuTrig.sin_t(left / LIFE * 0.5)

	func draw(out: FxDraw) -> void:
		var verts := PackedVector3Array(CORNERS.map(func(k: Vector3) -> Vector3: return at + k * size))
		var tone := Color(colour, alpha)
		out.strip(SHEET, blend, verts, PackedVector2Array(UVS), PackedColorArray([tone, tone, tone, tone]))
