class_name AbyssLights
extends RefCounted
## Abyss's five dark lights on his opponent (docs/formats/root-a4.md 4.1 "The lights of tasks"; B03 addresses) [C code]: the
## load of his model (0x1e0f5c: fighter id 0x26) makes five child tasks of it (FUN_00165e88), which live as long as the model and
## put their lights on the other side's channel (init FUN_00165b10, update FUN_00165cf0, end FUN_00165e58):
## * four dark point lights of range 1.5, one for each diffuse group, at his model's matrix 1 (slot 3 of the matrix array);
## * a dark ambient while the fighters stand within 3 m: value 0.5 up to 1 m, falling to 0.25 at 2 m .. 3 m x (FULL - d) / 4.
## Each level breathes between 0.5 and 1 on a phase of its own.  Equal to the game step by step on `light_abyss0236.json` and
## `light_abyss0040.json` (tests/test_task_lights.gd, SC3_TASK_LIGHTS_CAPTURE).

const FIGHTER := 0x26
const SLOT := 3                            # the matrix array's slot of the points
const POINTS := 4
const RANGE := 1.5
const WEIGHT := 0.25                       # +0x38 / +0x3c: the shadow weights
const BREATH_RATE := 0.03125               # x a TT800 draw a frame
const BREATH := 0.25
const BREATH_MID := 0.75
const REACH := 3.0                         # the ambient's distance ..
const FULL := 2.0                          # .. and its value (FULL - max(d - 1, 0)) x AMBIENT_SCALE
const AMBIENT_SCALE := 0.25
const SIDE_MASKS := [0x80000002, 0x80000004]


## A light's task (vtable 0x4b1bf0; its light object +0x80).
class Shade:
	extends StageLights.Held
	var phase := PackedFloat32Array([0])   # +0x2c
	var ambient := false                   # +0x68


var side := 0                              # Abyss's bout side
var body: Callable                         # () -> Vector3: his slot SLOT
var distance: Callable                     # () -> float: his +0x3b30, the fighters' distance
var shades: Array[Shade] = []


func _init(bout_side: int, body_at: Callable, distance_of: Callable) -> void:
	side = bout_side
	body = body_at
	distance = distance_of


## The model unloaded: the lights off the list (FUN_00165e58).
func end(lights: StageLights) -> void:
	for s in shades:
		lights.drop(s)
	shades.clear()
	lights.tasks.erase(self)


func step(lights: StageLights) -> void:
	if shades.is_empty():
		for i in POINTS + 1:
			shades.append(_shade(i, lights.rng))
	var at: Vector3 = body.call()
	var d: float = distance.call()
	for s in shades:
		lights.hold(s)
		s.phase[0] = StageLights._fmod1(s.phase[0] + lights.rng.tt_float() * BREATH_RATE)
		StageLights.sf(s.obj, 0x44, StageLights.sin_t(s.phase[0]) * BREATH + BREATH_MID)
		if s.ambient:
			StageLights.sf(s.obj, 0xa8, (FULL - maxf(d - 1.0, 0.0)) * AMBIENT_SCALE if d < REACH else 0.0)
		else:
			StageLights.sv(s.obj, 0x90, Vector4(at.x, at.y, at.z, 1.0))


## FUN_00165b10 for the task `i`.
func _shade(i: int, rng: GameRng) -> Shade:
	var s := Shade.new()
	s.ambient = i >= POINTS
	s.mask = SIDE_MASKS[1 - side]
	var l: PackedByteArray
	if s.ambient:
		l = StageLights.dark_ambient(Vector4.ZERO)
	else:
		l = StageLights.new_light()
		l.encode_u16(0x4a, 1)
		l[0x35] = 8
		l[0x37] = StageLights.PRIORITY[8]
		l[0x49] = 2
		l.encode_s32(0x58, i)
		StageLights.sf(l, 0x38, WEIGHT)
		StageLights.sf(l, 0x3c, WEIGHT)
		StageLights.sf(l, 0x44, 1.0)
		StageLights.sf(l, 0x4c, RANGE)
		l.encode_s32(0x50, 1)
		StageLights.sf(l, 0x9c, 1.0)
		StageLights.sv(l, 0xa0, Vector4(0.0, 0.0, 1.0, 0.0))
		l[0xd] = 1                                              # a dark light
		StageLights._on(l)
	s.obj = l
	s.phase[0] = rng.libc_float()
	return s
