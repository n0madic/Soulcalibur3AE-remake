class_name ClipLights
extends RefCounted
## The two point lights of a lighted clip player (gimmick type 7, 0236's treasure light; docs/formats/stage-geometry.md 3.1;
## B03 addresses, A10 the same) [C code]:
## * FUN_00164ff0 (the player's init) makes two child tasks, `bgLight` on the background's channel and `huLight` on the fighters'
##   (LAMPS, FUN_00165938): a point light (kind 8, attenuation row 1, group 0) in the frame of the instance motion, its colour an
##   HSV like every light object's, three phases drawn from the shared generators.
## * FUN_001652a8 (their update): linked again whenever the list lost it (a table's reset), the position the player's element 9
##   (FUN_001651a8), swayed on y and in a circle on x / z, the saturation and value flickering; all of it x the intensity, twice
##   as strong while the light shines along the view (`lean`: the last evaluated direction +0xb0 in this frame's view).
## * huLight's link also looks the fighters' own ambient up and makes a dark copy of it for each fighter's channel
##   (FUN_00165780): it takes the ambient away while the light shines into the view, fully within 15 m of the fighter's
##   channel point, nothing from 20 m on.
## The tasks return at once while the stage is hidden (a battle load, StageAnim.hidden).  They run after the fighters' draws added
## their channel points and before the evaluation [C capture: the copies' distances are to the mean the evaluation takes], so
## StageLights.step runs them.  Equal to the game step by step on `light_abyss0236.json` (tests/test_task_lights.gd,
## SC3_TASK_LIGHTS_CAPTURE).

const ELEMENT := 9                         # the player's array element the lights follow
const MATRIX := 0x40
## FUN_00164ff0: range, intensity, the colour's HSV, channels, 1 = with the fighters' dark copies.
const LAMPS := [
	[100.0, 0.03999999910593033, Vector4(0.34599998593330383, 0.5799999833106995, 1.1109999418258667, 1.0), StageLights.BG_MASK, false],
	[90.0, 0.14999999105930328, Vector4(0.43299999833106995, 0.5799999833106995, 1.1109999418258667, 1.0), StageLights.FIGHTER_MASK, true]]
const COPY_MASKS := [0x80000002, 0x80000004]
const ATTENUATION := 1                     # +0x5c: StageLights.ATTENUATION's row
const FLAGS := 0x600                       # +0x48 bits 8 .. 10 = 6: the position turns with the instance motion's M^-1
const SWAY_RATE := 0.090909086             # the phases' steps: x taus88, mt19937 and the Park-Miller generator a frame
const FLICKER_RATE := 0.19999999
const CIRCLE_RATE := 0.07692307
const SWAY := 25.0 * 0.01
const CIRCLE := 0.39999998
const VALUE_MAX := 8.0
const HUE_TURN := 6.0
const NEAR := 15.0                         # the dark copies: full up to NEAR, gone FADE farther
const FADE := 5.0
const FADE_SCALE := 0.19999999


## A light's task (vtable 0x4b1c50; the fields past the light object +0x90).
class Lamp:
	extends StageLights.Held
	var rest := Vector4.ZERO               # +0x80: the colour's HSV
	var intensity := 0.0                   # +0x58
	var phase := PackedFloat32Array([0, 0, 0])   # +0x5c the sway, +0x60 the flicker, +0x64 the circle
	var lean := 0.0                        # +0x78: the light's direction along the view, -1 into the camera
	var humans := false                    # +0x70
	var copies: Array[StageLights.Copy] = []


var anim: StageAnim
var player: Dictionary                     # the StageAnim clip player
var lamps: Array[Lamp] = []                # empty until the stage's tasks are made


func _init(stage: StageAnim, clip_player: Dictionary) -> void:
	anim = stage
	player = clip_player


## Adds the lights of every lighted player of `stage` to the tasks of `light_list`.
static func attach(stage: StageAnim, light_list: StageLights) -> void:
	for pl in stage.players:
		if pl.lighted:
			light_list.tasks.append(ClipLights.new(stage, pl))


## The player's element 9 (FUN_001651a8).
func place() -> Vector3:
	return (anim.mem[int(anim.arrays[int(player.array)]) + MATRIX * ELEMENT] as Transform3D).origin


func step(lights: StageLights) -> void:
	if not anim.stepped:                                      # the node records' tasks are not made yet (a battle load)
		return
	if lamps.is_empty():
		for row in LAMPS:
			lamps.append(_lamp(row, lights.rng))
	if anim.hidden:
		return
	var at := place()
	for lamp in lamps:
		_lamp_step(lamp, at, lights)
		for cp in lamp.copies:
			_copy_step(cp, lamp, lights)


## FUN_00165938.
func _lamp(row: Array, rng: GameRng) -> Lamp:
	var t := Lamp.new()
	t.rest = row[2]
	t.intensity = row[1]
	t.mask = row[3]
	t.humans = row[4]
	var l := StageLights.new_light()
	l.encode_u16(0x4a, 1)
	l[0x35] = 8
	l[0x37] = StageLights.PRIORITY[8]
	l.encode_u16(0x48, FLAGS)
	StageLights.sf(l, 0x44, 1.0)
	StageLights.sf(l, 0x4c, row[0])
	l.encode_s32(0x5c, ATTENUATION)
	StageLights._on(l)
	StageLights.sf(l, 0x9c, 1.0)
	StageLights.sv(l, 0xa0, t.rest)
	t.obj = l
	t.phase[0] = rng.pm_float()
	t.phase[1] = rng.mt_float()
	t.phase[2] = rng.tt_float()
	rng.taus_float()                                          # +0x68: nothing reads it
	return t


## FUN_001652a8.
func _lamp_step(t: Lamp, at: Vector3, lights: StageLights) -> void:
	if lights.hold(t) and t.humans:
		var src := lights.table_ambient(COPY_MASKS[0])
		if src >= 0:
			for cp in t.copies:
				lights.drop(cp)
			t.copies.clear()
			for m in COPY_MASKS:
				t.copies.append(StageLights.dark_copy(lights.lights[src], m))
	var rng := lights.rng
	t.phase[0] = StageLights._fmod1(t.phase[0] + rng.taus_float() * SWAY_RATE)
	t.phase[1] = StageLights._fmod1(t.phase[1] + rng.mt_float() * FLICKER_RATE)
	t.phase[2] = StageLights._fmod1(t.phase[2] + rng.pm_float() * CIRCLE_RATE)
	t.lean = StageLights.rot3(lights.view, StageLights.gv(t.obj, 0xb0)).z
	var k := t.intensity * ((t.lean + 1.0) * 0.5 + 1.0)
	var turn := StageLights.sin_t(t.phase[2])
	StageLights.sv(t.obj, 0x90, Vector4(at.x + turn * k * CIRCLE, at.y + StageLights.sin_t(t.phase[0]) * SWAY * k,
			at.z + StageLights.cos_t(t.phase[2]) * k * CIRCLE, 0.0))   # w: the player's +0x8c, never written
	var g := StageLights.sin_t(t.phase[1]) * k
	var val := StageLights.clampf3((g * 0.75 if g < 0.0 else g * 0.125) + 1.0, 0.0, VALUE_MAX)
	var sat := (g * -0.125 if g > 0.0 else g * -0.5) + turn * 0.049999997 + 1.0
	StageLights.sv(t.obj, 0xa0, Vector4(fposmod(t.rest.x, HUE_TURN), StageLights.clampf3(t.rest.y * sat, 0.0, 1.0),
			t.rest.z * val, t.rest.w))


## FUN_00165780.
func _copy_step(cp: StageLights.Copy, t: Lamp, lights: StageLights) -> void:
	lights.hold(cp)
	var v := 0.0
	if t.lean < 0.0:
		var d := maxf(StageLights.len3(lights.channel_point(1 if cp.mask == COPY_MASKS[0] else 2) - StageLights.gv(t.obj, 0x90)), NEAR)
		v = cp.value * StageLights.sin_t(t.lean * -0.25) * (1.0 - StageLights.clampf3(d - NEAR, 0.0, FADE) * FADE_SCALE)
	StageLights.sf(cp.obj, 0xa8, v)
