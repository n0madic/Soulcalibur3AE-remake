class_name InfernoLights
extends ModelLights
## The four lights Inferno's flames throw (docs/formats/root-a4.md 4.1 "The lights of tasks"; B03 addresses) [C code]: the flames'
## constructor FUN_002f0880 makes a task under his model that makes them (FUN_002f0618, fighter id 0x13 alone) and ends: tasks
## `FLAME` (init FUN_002f0240, update FUN_002f0378, end FUN_002f05e8) that live as long as the model, their light object at +0x90.
## Each is a point light of range 3, one for each diffuse group, on both fighters' channels: at a point of one of his matrices,
## swaying 0.1 m about it, its hue and saturation breathing, value 3.  They run while he is not drawn too.  Equal to the game step
## by step on `flame_attract1.json` (tests/test_inferno_flames.gd, SC3_FLAME_CAPTURE).

const FIGHTER := 0x13
const MASK := 0x80000006                   # both fighters' channels
## The rows 0x4d8750 (the offset, the model's matrix) and FUN_002f0618's colours: [offset, matrix slot (the model's matrix + 2), hue,
## saturation].
const ROWS := [
	[Vector3(0.39999998, 0.0, 0.19999999), 5, 0.099999994, 0.84999996],
	[Vector3(0.0, 0.39999998, 0.0), 14, 0.19999999, 0.79999995],
	[Vector3(0.19999999, 0.39999998, 0.0), 3, 0.14999999, 0.84999996],
	[Vector3(0.49999997, 0.0, 0.0), 14, 0.25, 0.79999995],
]
const VALUE := 3.0
const RANGE := 3.0
const RATES := [0.0625, 0.03125, 0.125, 0.0625]   # x a TT800 draw a frame, for each phase
const SWAY := 0.099999994
const BREATH := 0.049999997
const HUE_TURN := 6.0


## A light's task: its phases +0x60 .. +0x6c.
class Fire:
	extends StageLights.Held
	var row := 0                           # +0x5c
	var phase := PackedFloat32Array([0, 0, 0, 0])


var world: Callable                        # (slot) -> Transform3D: his matrices


func _init(matrices: Callable) -> void:
	world = matrices


func step(lights: StageLights) -> void:
	for i in ROWS.size():                                       # a new task's init and first update run in one pass
		if i == shades.size():
			shades.append(_fire(i, lights.rng))
		_burn(shades[i], lights)


## FUN_002f0240.
func _fire(i: int, rng: GameRng) -> Fire:
	var s := Fire.new()
	s.row = i
	s.mask = MASK
	var l := StageLights.new_light()
	l.encode_u16(0x4a, 1)
	l[0x35] = 8
	l[0x36] = ~i & 0xff
	l[0x37] = StageLights.PRIORITY[8]
	l[0x49] = 2
	l.encode_s32(0x58, i)
	StageLights.sf(l, 0x38, 1.0)
	StageLights.sf(l, 0x3c, 1.0)
	StageLights.sf(l, 0x44, 1.0)
	StageLights.sf(l, 0x4c, RANGE)
	l.encode_s32(0x50, 1)
	l.encode_s32(0x5c, 1)
	StageLights._on(l)
	s.obj = l
	s.phase = PackedFloat32Array([rng.tt_float(), rng.taus_float(), rng.mrg_float(), rng.pm_float()])
	return s


## FUN_002f0378.
func _burn(s: Fire, lights: StageLights) -> void:
	lights.hold(s)
	for k in RATES.size():
		s.phase[k] = StageLights._frac(s.phase[k] + lights.rng.tt_float() * RATES[k])
	var row: Array = ROWS[s.row]
	var a := s.phase[0]
	var b := s.phase[1]
	var at: Vector3 = (world.call(row[1]) as Transform3D) * (row[0] as Vector3) + Vector3(StageLights.sin_t(a),
			(StageLights.cos_t(a) + StageLights.cos_t(b)) * 0.5, StageLights.sin_t(b)) * SWAY
	StageLights.sv(s.obj, 0x90, Vector4(at.x, at.y, at.z, 1.0))
	StageLights.sv(s.obj, 0xa0, Vector4(fposmod(row[2] + StageLights.sin_t(s.phase[2]) * BREATH, HUE_TURN),
			row[3] + StageLights.sin_t(s.phase[3]) * BREATH, VALUE, 1.0))
