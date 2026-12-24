class_name StageGrass
extends RefCounted
## Drifting grass blades: a port of the stage effect object type 65 (0522; constructor FUN_002f6f30: manager `GrassM`
## DAT_00540f78 (FUN_002f7090: count +0x52 = 50, texture +0x51 = 0), one `Grass` task per record (FUN_002f70d8, init
## FUN_002f7138, update FUN_002f7698, vtable 0x4bc868); docs/formats/stage-geometry.md 3.3 "Grass"; A10 addresses, identical in
## B03).  50 blades, each a curled leaf of 8 vertices (a strip, the shape at task +0xe0) with one of the 2 x 2 cells of its
## texture, start in a 4 x 10 x 4 m box; every frame a blade moves by its velocity (r / 60, -r / 60, r / 60 a frame) and turns
## by its spin (+-0.01 turns a frame about each axis).  Every 4th frame (staggered by blade) a blade that left the view (its
## camera depth over 30 m, outside the view cone + 0.1 m, or its vertex 1 below the floor while under 0.5 m) is gone, unless its
## number is under the count +0xf0: the init leaves that at 0, an active Twister sets it to 50 for good.  Then a blade that left, or is
## gone, is put back at one of five places by the frame counter: the top, right, bottom or left edge of the view at a depth
## `r x 30` (r a phase that steps by 1/50 a blade), or the far plane; its alpha fades in over the nearest and the farthest 3 m.
## ALPHA 0x44 (mix).  So a bout of the arcade, which has no Twister, shows the leaves of the first moments alone.
## The `Twister` (DAT_00540f70, FUN_002f1da0; the motion commands 5007 and 5009: FxTwister, CommandFx.twister) pulls the blades: while
## it is active the strength +0xf8 is held at 90 (else it falls by 1 a frame); whenever it exists every blade moves toward its centre on a spiral
## (the horizontal offset plus its cross with +Y scaled by 2 r, normalised; r = the blade's height x the radius factor) by
## `r x strength / 360 / (distance + 1)` and rises by `0.05 x strength / 90 / (distance + 1)` within r of the centre.

const BLADES := 50                      # manager +0x52
const DEPTH := 30.0                     # +0xf4 = 0x41f00000
const EDGE := 0.099999994               # the view cone's margin
const OUT := 0.049999997                # a new blade starts this far outside the edge
const FADE := 3.0
const LOW := 0.5                        # the floor test only for blades under 0.5 m (vertex 1)
## The leaf (task +0xe0): 8 local vertices of a strip.
const SHAPE := [Vector3(-0.0625, 0.03, -0.0625), Vector3(0, 0.01, -0.0625), Vector3(-0.0625, 0.01, 0), Vector3(0.0625, 0, -0.0625),
		Vector3(-0.0625, 0, 0.0625), Vector3(0.0625, 0.01, 0), Vector3(0, 0.01, 0.0625), Vector3(0.0625, 0.03, 0.0625)]

var blades: Array = []                  # [{pos, v, rot (turns), spin, cell, a, on}]
var frame := 0                          # DAT_00399590
var place := 0                          # DAT_00399598
var phase := Vector2.ZERO               # the two phase walkers (fVar12 / fVar13 of FUN_002f7698)
var rng: GameRng                        # libc rand (FUN_002f7138, FUN_002f7698): the host's
var twister := {}                       # CommandFx.twister {center, active, radius}, empty while there is none
var count := 0                          # +0xf0: the blades that come back
var strength := 0.0                     # +0xf8
const TWIST_HOLD := 90.0
const TWIST_RISE := 0.049999997
var tex: Texture2D
var mesh: MeshInstance3D


func _init(texture: Texture2D, generator: GameRng) -> void:
	tex = texture
	rng = generator
	for i in BLADES:                    # FUN_002f7138
		var cell := rng.rand() & 3
		var pos := Vector3(rng.libc_float() * 4.0 - 2.0, rng.libc_float() * 10.0, rng.libc_float() * 4.0 - 2.0)
		var v := Vector3(rng.libc_float() / 60.0, -rng.libc_float() / 60.0, rng.libc_float() / 60.0)
		var rot := Vector3(rng.libc_float(), rng.libc_float(), rng.libc_float())
		var spin := Vector3(rng.libc_float() * 0.02 - 0.01, rng.libc_float() * 0.02 - 0.01, rng.libc_float() * 0.02 - 0.01)
		blades.append({pos = pos, v = v, rot = rot, spin = spin, cell = cell, a = 1.0, on = true})


## One frame (FUN_002f7698): `camera` (Godot: looks along -z; the engine's camera space looks along +z, so depth = -z),
## `half` = tan of the half view angles (x, y), `floor_at(x, z)` the floor height.
func step(camera: Transform3D, half: Vector2, floor_at: Callable) -> void:
	var inv := camera.affine_inverse()
	if not twister.is_empty() and twister.get("active", true):
		strength = TWIST_HOLD
		count = BLADES
	else:
		strength = maxf(strength - 1.0, 0.0)
	phase = Vector2(rng.libc_float(), rng.libc_float())
	for i in blades.size():
		var b: Dictionary = blades[i]
		var respawn := false
		if not b.on:
			if i >= count:
				continue
			b.on = true
			respawn = true
		move(b)
		var m := Transform3D(StageAnim.euler(b.rot.x, b.rot.y, b.rot.z), b.pos)
		var v1: Vector3 = m * (SHAPE[1] as Vector3)
		if count > 0:
			phase = Vector2(fposmod(phase.x + 1.0 / count, 1.0), fposmod(phase.y + 1.0 / count, 1.0))
		var c := inv * (b.pos as Vector3)
		var z := -c.z
		if (frame + 2 * i) & 3 == 0:
			if z > DEPTH or absf(c.x) > z * half.x + EDGE or absf(c.y) > z * half.y + EDGE:
				respawn = true
			elif v1.y < LOW and v1.y <= float(floor_at.call(v1.x, v1.z)):
				respawn = true
		if respawn and i >= count:
			b.on = false
			continue
		if respawn:
			var p := _spawn((place + 2 * i) % 5, half)
			b.pos = camera * Vector3(p.x, p.y, -p.z)
			z = p.z
		var a := 0.0 if respawn else 1.0             # a frame unseen at its new place
		if DEPTH - FADE < z:
			a = minf(a, (DEPTH - z) / FADE)
		elif z < FADE:
			a = minf(a, z / FADE)
		b.a = a
	frame += 1
	place += 1


## A blade's own way in a frame.
func move(b: Dictionary) -> void:
	b.pos += b.v
	b.rot += b.spin
	if not twister.is_empty():
		_pull(b)


## The Twister's pull on one blade (FUN_002f7698's loop).
func _pull(b: Dictionary) -> void:
	var p: Vector3 = b.pos
	var d: Vector3 = twister.center - p
	d.y = 0.0
	var dist := d.length()
	var r := p.y * float(twister.get("radius", 1.0))
	var t := d.cross(Vector3.UP).normalized() * (r + r)
	d += t
	d.y = 0.0
	d = d.normalized()
	var k := 1.0 / (dist + 1.0)
	p += d * (k * r * 0.25 * strength / TWIST_HOLD)
	if dist < r:
		p.y += k * TWIST_RISE * strength / TWIST_HOLD
	b.pos = p


## The five restart places in the engine's camera space (x, y, depth).
func _spawn(k: int, half: Vector2) -> Vector3:
	var r1 := phase.x
	var r2 := phase.y
	match k:
		0:
			var z := r1 * DEPTH
			return Vector3((r2 - 0.5) * DEPTH, z * half.y + OUT, z)
		1:
			var z := r1 * DEPTH
			return Vector3(z * half.x + OUT, r2 * -0.5 * DEPTH, z)
		2:
			var z := r1 * DEPTH
			return Vector3((r2 - 0.5) * DEPTH, -z * half.y - OUT, z)
		3:
			var z := r1 * DEPTH
			return Vector3(-z * half.x - OUT, (r2 - 0.5) * DEPTH, z)
	return Vector3((r1 - 0.5) * DEPTH * half.x * 2.0, (r2 - 0.5) * DEPTH * half.y * 2.0, DEPTH)


## The blades as triangle strips (mix blend) with the UVs of their cell (the 2 x 2 table 0x43a620).
func draw() -> void:
	if mesh == null:
		return
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var col := PackedColorArray()
	for b in blades:
		if not b.on or b.a <= 0.0:
			continue
		var m := Transform3D(StageAnim.euler(b.rot.x, b.rot.y, b.rot.z), b.pos)
		var o := Vector2(0.5 * (b.cell & 1), 0.5 * (b.cell >> 1))
		var st := [Vector2(0, 0), Vector2(0.25, 0), Vector2(0, 0.25), Vector2(0.5, 0), Vector2(0, 0.5), Vector2(0.5, 0.25),
				Vector2(0.25, 0.5), Vector2(0.5, 0.5)]
		for k in 6:
			for j in 3:
				v.append(m * (SHAPE[k + j] as Vector3))
				uv.append(o + st[k + j])
				col.append(GsDepth.stored(Color(1, 1, 1, b.a)))
	StageSplash._fill(mesh, v, uv, col)
