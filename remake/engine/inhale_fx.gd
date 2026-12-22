class_name InhaleFx
extends RefCounted
## Abyss's standing "inhale" (FUN_00211588's fighter 0x26 [B03]: FUN_002e6798(-1, f, 1, block), B03 addresses) [C code,
## 2026-11-24].  Two tasks:
## * `inhaleM` (class 0x4d8590, vtable 0x4bc2f8: init FUN_002f8c78, update FUN_002f8d18, kill FUN_002f8dc8), in the side's
##   effect group 2 side + 5 (FUN_002e6798's 1): its init starts the child; every frame its clock (+0x2c) takes the frame time
##   and at 2 drops by 2 and wakes one sleeping particle of the child (FUN_002f9568); its life +0xd0 (the call's -1) never
##   runs out; its kill (the side's clear, FighterFx.clear_side) sets the child's +0x144 to 0, so the child ends once no
##   particle is awake.
## * `inhale` (class 0x4d8a78, vtable 0x4bc328: init FUN_002f8ed0, update FUN_002f91b0, end FUN_002f9510), in the shared
##   group 2 (FighterFx.clear_side(true) ends it at once): COUNT sprites of the block (FUN_002f8b60 / FUN_002f8de0; the
##   call's block equals the defaults).  A particle wakes with its centre on matrix slot SLOT's origin, the radius
##   RADIUS (0.75 + 0.25 r), the turn a = SPREAD r, the turn b = r and the age 0 (one r each, FUN_00154d30); each update
##   (before the master's) the slot's origin is taken again, and each awake particle: age += dt, alpha = min(age x 0.1, 1),
##   k = max(PULL / r^2 x 0.1, 0), r -= (k + 0.01) dt, b += (k + 0.01) x 0.2 dt, its centre the slot's origin (the block's
##   follow 1), the sprite at centre + (r, 0, 0) turned about z by a, then about x by b (FUN_001013e8 / FUN_00101178 under
##   FUN_00101110, then by the block's matrix `turn`; Godot's Basis(axis, turns x TAU) on a column vector); at r <= 0 it
##   sleeps.  The sprites: draw record ALPHA 0x48 (Cs As + Cd), texture index 7 of the effect set DAT_0041aacc (a2/0000:
##   FighterFx.fx_sprites[7]), UV entry 0 of 0x439f60 (the whole texture), float colour COLOUR with the alpha above (flags
##   +0x4a = 4), half size SIZE / 2, scale 1, depth scale 1.01 [L: the depth only].  Draw type 3 (task flags 0x303, FUN_00112028:
##   world points projected, a quad of the half size at 1 / w, none at w <= 0.08) while the fighter's object (+0x22d0) has
##   +0x69 set, else 0x300 (type 0: not drawn): `shown`.
## Command 5019 (FxInhale) makes the same two tasks with a life and a block of its own: the fields below, which start at the
## standing effect's.

const SLOT := 3                           # the block's +0x04: the matrix slot (fighter +0xb94 + 0x40 slot, its row 3)
const COUNT := 15                         # +0x74 -> the child's +0x13c
const RADIUS := 0.79999995                # +0x60 -> +0x128
const SPREAD := 0.5                       # +0x64 -> +0x130
const SIZE := 0.049999997                 # +0x68 -> +0x134 (the half size is half of it)
const PULL := 0.049999997                 # +0x6c -> +0x12c
const COLOUR := Color(1.0, 0.69999999, 0.64999998, 1.0)   # +0x50 .. +0x5c -> +0x110
const PERIOD := 2.0                       # FUN_002f8d18: a particle every 2 frames
const WAKE_RANGE := 0.25                  # FUN_002f9568: r x (0.75 + 0.25 r)
const FADE := 0.099999994                 # alpha = age x 0.1
const DRIFT := 0.01
const TURN_RATE := 0.19999999
const SPRITE := 7                         # the draw record's +0x68
const TICK := 1.0

var radius := RADIUS
var spread := SPREAD
var size := SIZE
var pull := PULL
var colour := COLOUR
var follow := true                        # the block's +0x70 = 1: an awake particle's centre moves with the slot
var turn := Basis.IDENTITY                # the block's +0x10
var master := true                        # inhaleM alive (the child's +0x144)
var clock := 0.0                          # inhaleM +0x2c
var centre := Vector3.ZERO                # the child's +0x100: the slot's origin of its last update
var parts: Array = []                     # {awake, centre, r, a, b, age, alpha, pos}
var mesh: MultiMeshInstance3D
var _rng: GameRng                         # libc rand: the wake's r, a, b (A10 FUN_002f9b20) [C]


func _init(rng: GameRng, count := COUNT) -> void:
	_rng = rng
	for i in count:
		parts.append({awake = false, centre = Vector3.ZERO, r = 0.0, a = 0.0, b = 0.0, age = 0.0, alpha = 0.0,
				pos = Vector3.ZERO})


## One frame: the child's update (`swirl`), then the master's (`pulse`).  False once the child has ended.
func step(origin: Vector3) -> bool:
	if not swirl(origin):
		return false
	if master:
		pulse()
	return true


## The child's update FUN_002f91b0 (`origin` = the slot's origin this frame); false once it has ended (no master, no particle awake).
func swirl(origin: Vector3) -> bool:
	centre = origin
	var awake := false
	for p: Dictionary in parts:
		if not p.awake:
			continue
		awake = true
		p.age += TICK
		p.alpha = minf(p.age * FADE, 1.0)
		var r: float = p.r
		var k := maxf(pull * (1.0 / (r * r)) * FADE, 0.0)
		p.r = r - (k + DRIFT) * TICK
		p.b += (k + DRIFT) * TURN_RATE * TICK
		if follow:
			p.centre = centre
		p.pos = p.centre + turn * position(Vector3.ZERO, p.r, p.a, p.b)
		if p.r <= 0.0:
			p.awake = false
	return master or awake


## The master's clock (FUN_002f8d18).
func pulse() -> void:
	clock += TICK
	if clock >= PERIOD:
		clock -= PERIOD
		wake()


## FUN_002f9568: the first sleeping particle wakes at the child's centre; false when none sleeps.
func wake() -> bool:
	for p: Dictionary in parts:
		if p.awake:
			continue
		p.awake = true
		p.alpha = 0.0
		p.centre = centre
		p.r = radius * (_rng.libc_float() * WAKE_RANGE + (1.0 - WAKE_RANGE))
		p.a = spread * _rng.libc_float()
		p.b = _rng.libc_float()
		p.age = 0.0
		return true
	return false


## The sprite's point: (r, 0, 0) turned about z by `a`, then about x by `b` (turns), from `at`.
static func position(at: Vector3, r: float, a: float, b: float) -> Vector3:
	return at + Basis(Vector3.RIGHT, b * TAU) * (Basis(Vector3.BACK, a * TAU) * Vector3(r, 0.0, 0.0))


## The sprites on `host`'s billboards under `parent` (texture `tex`), hidden unless `shown`.
func draw(host: StageFx, parent: Node, tex: Texture2D, shown: bool) -> void:
	if host == null or parent == null or tex == null:
		return
	if mesh == null:
		mesh = host.billboards(parent, tex, COUNT, false, Vector2.ONE, false, false)   # draw type 3: no near fade
	var mm := mesh.multimesh
	for i in COUNT:
		var p: Dictionary = parts[i]
		var on: bool = shown and p.awake
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, p.pos))
		mm.set_instance_color(i, Color(COLOUR.r, COLOUR.g, COLOUR.b, float(p.alpha) if on else 0.0))
		mm.set_instance_custom_data(i, Color(SIZE * 0.5, SIZE * 0.5, 0.0, 0.0))


## FUN_002f9510: the child's end.
func free_draw() -> void:
	if mesh:
		mesh.queue_free()
		mesh = null
