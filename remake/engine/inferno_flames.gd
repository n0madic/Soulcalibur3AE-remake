class_name InfernoFlames
extends RefCounted
## Inferno's flames (docs/formats/stage-geometry.md 3.1 type 18; B03 addresses) [C code]: his model a5/0104 carries the one effect
## object of a fighter's model (type 18, constructor FUN_002f0880, the two textures in `extras.sc3_flames`), whose tasks live under
## the model:
## * 23 flames `KN_FLAME` (FUN_002ef810, update FUN_002efbe8), one on each matrix slot 2 .. 0x16 and two between the slots 15 / 16 and
##   19 / 20: a sprite (draw type 3) of an 8 x 8 flip-book that sways about its bone.  The head's, the hands' end sit on their bones, the
##   others follow by 0.3 a frame, from the origin on the first frame he is drawn.  A hit on him whips them up: the sway grows from 0.1
##   up to 0.8 while he takes hits and dies down along a cosine after;
## * the pool `child` (FUN_002ef150, init FUN_002ef180, update FUN_002ef638) of 184 particles, which every flame feeds one every third
##   frame: it drifts, shrinks and fades within 24 frames;
## * a glow `FLR` on the floor under each flame (FUN_002eed50, update FUN_002eefe0; draw type 20), wider the nearer the flame.
## All stand still, undrawn, while he is not drawn (`FLAME`'s update FUN_002eecf0), but for the pool's first pass.  The four lights are InfernoLights'.
## The ids 0x2b, 0x2c and any other have colours of their own there; none of them wears the model in the arcade: left out.

const FLAME_SHEET := 0
const GLOW_SHEET := 1
const CELLS := Vector2i(8, 8)              # the UV table 0x43a520
const FLAME_COLOUR := Color(1.0, 0.47, 0.29999998, 1.6995)
const SPARK_COLOUR := Color(1.0, 0.66999996, 0.5, 1.1329999)
const GLOW_COLOUR := Color(0.54999995, 0.27499998, 0.125, 0.84974992)

const SLOT_FIRST := 2
const FLAMES := 23
const BETWEEN := {0x17: [15, 16], 0x18: [19, 20]}   # the flames halfway between two slots
const SEATED := [2, 0x10, 0x14]                      # those that sit on their bones
const LARGE := [15, 16, 19, 20]
const HALF := 0.25                         # the half size: + 0.05 r, + 0.05 for LARGE
const HALF_MORE := 0.049999997
const FOLLOW := 0.29999998                 # of the way to its bone a frame,
const FOLLOW_HIT := 0.099999994            # .. while he takes hits,
const FOLLOW_HIT_SEATED := 0.39999998      # .. the seated ones
const CALM := 0.099999994                  # the sway
const SWAY_MAX := 0.79999995
const PUSH := Vector2(0.02, 0.03)          # a hit's push: x r + y,
const PUSH_FALL := 0.0025                  # .. a frame less
const FADE_TIME := 30.0
const WAIT := 20.0                         # up to so many frames before it dies down
const RATES := Vector3(0.0009999999, 0.01, 0.0033)

const PARTICLES := 184
const LIFE := 8.0                          # in steps of three frames
const SPARK_HALF := 0.14999999             # x its alpha
const SPARK_FADE := 0.04167
const DRIFT := 0.01
const BEAT := 3                            # the frame counters 0x398fa8 / 0x398fa9

const GLOW_NEAR := 0.5
const GLOW_SCALE := 3.0
const GLOW_SHARE := 0.32999998
const GLOW_UNDER := 10.0                   # a glow whose flame is under the floor
const GLOW_ALPHA := 0.5
const GLOW_DEPTH := 1.0999999


## A flame's task and its glow's.
class Flame:
	var slot := 0                          # +0xd0
	var phase := PackedFloat32Array([0, 0, 0])   # +0x110
	var sway := CALM                       # +0x11c
	var level := CALM                      # +0x128: the sway the calm starts from
	var push := 0.0                        # +0x124
	var hits := 0                          # +0x120
	var clock := 0.0                       # +0x2c
	var span := 0.0                        # +0x12c
	var wait := 0.0                        # +0x130
	var base := Vector3.ZERO               # +0x100
	var at := Vector3.ZERO                 # the sprite record +0x70
	var half := 0.0
	var cell := 0
	var mirror := false
	var glow_at := Vector3.ZERO            # FLR +0xb0
	var glow_size := 0.0                   # FLR +0x80


class Spark:
	var life := 0.0
	var speed := Vector3.ZERO
	var at := Vector3.ZERO
	var alpha := SPARK_COLOUR.a
	var half := SPARK_HALF
	var cell := 0
	var mirror := false
	var shown := false


var flames: Array[Flame] = []
var sparks: Array[Spark] = []              # empty before the first tick: the pool's init
var shown := false
var drawer := FxDraw.new()
var sheets := {}                           # FLAME_SHEET, GLOW_SHEET -> Texture2D
var rng: GameRng


## FUN_002f0880, FUN_002ef810.
func _init(shared: GameRng) -> void:
	rng = shared
	for i in FLAMES:
		var f := Flame.new()
		f.slot = SLOT_FIRST + i
		for k in 3:
			f.phase[k] = rng.libc_float()
		f.half = rng.tt_float() * HALF_MORE + HALF + (HALF_MORE if f.slot in LARGE else 0.0)
		f.cell = rng.rand() & 0x3f
		flames.append(f)


## The flames of a fighter's model (`extras` its glb's), null without an effect object of type 18.
static func of_extras(extras: Dictionary, shared: GameRng) -> InfernoFlames:
	var pngs: Array = extras.get("sc3_flames", {}).get("textures", [])
	if pngs.is_empty():
		return null
	var fl := InfernoFlames.new(shared)
	for i in pngs.size():
		var img := Image.new()
		if img.load_png_from_buffer(Marshalls.base64_to_raw(str(pngs[i]))) == OK:
			fl.sheets[i] = ImageTexture.create_from_image(img)
	return fl


## One tick: `origin` (slot) -> Vector3 his matrices' places, `hits` his +0x3a58, `ground` (x, z) -> the floor's height, `frame` the
## frame counter 0x398f90; `drawn` his +0x2334.
func step(origin: Callable, hits: int, ground: Callable, frame: int, drawn := true) -> void:
	shown = drawn
	var filled := not sparks.is_empty()
	if not filled:
		_fill()
	if not drawn:                                               # the pool's flags let its first pass run: its init sets them
		if not filled:
			for p in sparks:
				_spark(p, frame)
		return
	for f in flames:
		_flame(f, origin, hits, frame)
		_glow(f, ground.call(f.at.x, f.at.z))
	for p in sparks:
		_spark(p, frame)


## FUN_002ef180.
func _fill() -> void:
	for i in PARTICLES:
		var p := Spark.new()
		p.cell = int(rng.libc_float() * LIFE) << 3
		p.mirror = rng.rand() & 1 != 0
		var x := rng.libc_float() * DRIFT - DRIFT * 0.5
		var y := rng.libc_float() * DRIFT
		p.speed = Vector3(x, y, rng.libc_float() * DRIFT - DRIFT * 0.5)
		p.life = LIFE
		sparks.append(p)


## FUN_002efbe8.
func _flame(f: Flame, origin: Callable, hits: int, frame: int) -> void:
	var up := Vector3(0.0, f.half * 0.5, 0.0)
	if hits > 0:
		if hits != f.hits:
			f.clock = FADE_TIME
			f.span = FADE_TIME
			f.push = rng.libc_float() * PUSH.x + PUSH.y
			f.wait = rng.libc_float() * WAIT
		f.push = maxf(f.push - PUSH_FALL, 0.0)
		f.sway = minf(f.sway + f.push, SWAY_MAX)
		f.level = f.sway
		var on: Vector3 = origin.call(f.slot)                  # the two between slots too: the weapon slots 0x17 and 0x18
		f.base = f.base.lerp(on + up, FOLLOW_HIT_SEATED if f.slot in SEATED else FOLLOW_HIT)
	else:
		if f.clock >= 0.0:
			if f.wait >= 0.0:
				f.wait -= 1.0
			else:
				f.clock -= 1.0
				var calm := StageLights.cos_t(f.clock / (f.span + f.span)) * 0.5 + 0.5 if f.span > 0.0 else 1.0
				f.sway = maxf(calm * CALM + (1.0 - calm) * f.level, CALM)
		var on: Vector3
		if BETWEEN.has(f.slot):
			on = (origin.call(BETWEEN[f.slot][0]) as Vector3).lerp(origin.call(BETWEEN[f.slot][1]), 0.5)
		else:
			on = origin.call(f.slot)
		f.base = on + up if f.slot in SEATED else f.base.lerp(on + up, FOLLOW)
	f.hits = hits
	f.at = f.base + Vector3(StageLights.sin_t(f.phase[0]), StageLights.sin_t(f.phase[1]) * 0.5 + 0.5,
			StageLights.sin_t(f.phase[2])) * f.sway
	if frame % BEAT == 0:
		_emit(f.at)
	for k in 3:
		f.phase[k] += RATES[k]
	if (frame + 1) % BEAT == 0:
		f.cell += 1
		if f.cell & 7 == 0:
			f.cell = (rng.rand() & 7) << 3
			f.mirror = rng.rand() & 1 != 0


## FUN_002ef530: the first spent particle starts at `at`.
func _emit(at: Vector3) -> void:
	for p in sparks:
		if p.life <= 0.0:
			p.life = LIFE
			p.at = at
			p.cell = int(rng.libc_float() * LIFE) << 3
			p.shown = true
			p.alpha = SPARK_COLOUR.a
			return


## FUN_002ef638.
func _spark(p: Spark, frame: int) -> void:
	if p.life <= 0.0:
		return
	p.half = p.alpha * SPARK_HALF
	p.alpha -= SPARK_FADE
	p.at += p.speed
	if frame % BEAT == 0:
		p.cell += 1
		p.life -= 1.0
	if p.life <= 0.0:
		p.shown = false


## FUN_002eefe0.
func _glow(f: Flame, ground: float) -> void:
	if f.at.y < ground:
		ground -= GLOW_UNDER
	f.glow_at = Vector3(f.at.x, ground, f.at.z)
	f.glow_size = GLOW_SCALE * GLOW_COLOUR.a * GLOW_SHARE / ((f.at.y - ground) * 0.5 + GLOW_NEAR)


## The frame's draws under `parent` for the camera `cam`.
func draw(parent: Node, cam: Transform3D, half_tan: float) -> void:
	drawer.begin(cam, half_tan)
	if shown:
		var tones := PackedColorArray()
		tones.resize(4)
		tones.fill(Color(GLOW_COLOUR, GLOW_COLOUR.a * GLOW_ALPHA))
		for f in flames:
			drawer.sprite(FLAME_SHEET, FxDraw.ADD, f.at, Vector2(f.half, f.half), FLAME_COLOUR, 1.0, 0.0, CELLS, f.cell,
					1 if f.mirror else 0, false)
			var pts := PackedVector3Array()
			var uvs := PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)])
			for q in uvs:
				pts.append(f.glow_at + Vector3(q.x - 0.5, 0.0, q.y - 0.5) * f.glow_size)
			drawer.strip(GLOW_SHEET, FxDraw.ADD, pts, uvs, tones, GLOW_DEPTH, false, true)
		for p in sparks:
			if p.shown:
				drawer.sprite(FLAME_SHEET, FxDraw.ADD, p.at, Vector2(p.half, p.half), Color(SPARK_COLOUR, p.alpha), 1.0, 0.0, CELLS,
						p.cell, 1 if p.mirror else 0, false)
	drawer.flush(parent, sheets)


## The model unloaded.
func end() -> void:
	drawer.release()
