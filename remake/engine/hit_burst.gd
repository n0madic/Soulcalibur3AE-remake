class_name HitBurst
extends RefCounted
## The particle bursts of the hit-effect spawner FUN_002806c0 (A10; init FUN_002801b0, frame FUN_0027fb40, end FUN_0027fe80;
## docs/06-combat-logic.md 8.0.2 "wall hit"): one task a burst with `count` particles of the effect set's sprite (a2/0000,
## fx_0000.glb) drawn as world billboards (`(Cs - Cd) As + Cd`), its parameters copied from the 0xc0-byte row of DAT_00465050.
## Ported: row 1 in the wall-hit placement (mode 0xf: the burst's frame turns +Y onto the wall's normal, the shortest arc
## FUN_00100618 from the side's slam normal), as FUN_001c0b30 starts it for a fighter thrown into a wall (FUN_002806c0(f, 0x110a,
## 0xf064, 0x32, sound 0, no shake): 7 particles, size factor 1.0, ring factor 0.5).
## Init: each particle starts within 0.05 m of the point (a random direction), counter +0xb4 (15), half size 0.1 x the size
## factor, scale 0.3; its velocity is a random vector in the cube -0.5 .. 0.5 plus the ring vector (sin, 0, cos of
## i / n + r - 1/2 turns) x ring speed (10 x the ring factor, x 1.5 in mode 0xf), normalised, x r x 0.03 x the size factor, turned
## into the burst's frame; the colour 0xf0888888 (count 7), a random flip.  The draws are MT19937's (GameRng): per particle the
## flip (int & 3) first, then the offset's x, y, z, the ring's r, the cube's x, y, z and the speed's r (row 1's size factor
## +0x80 is 1.0, so no size draw) [C: A10 FUN_002801b0, the row read from the A10 image].  Frame: the alpha byte (254) falls by 5; every
## particle: counter += 0.6, position += velocity, velocity += (0, 0.0005, 0) in the burst's frame, scale += 0.09, its cell
## = min(counter, 31) of the 8 x 4 flip book; the burst ends when every counter reached 32.
## Not ported: the other rows / modes (FUN_0029e558's sprite-system sparks for mode 0, the counts of DAT_004650c8), the wind gust
## FUN_001ef180, the water splash FUN_002813a8, the camera shake (the wall hit asks for none; CameraShake runs the commands') and the sound.

const WALL := {count = 7, sprite = 36, half = 0.1, scale = 0.3, grow = 0.09, speed = 0.03, spread = 0.05, ring = 10.0,
		rise = 0.00049999997, cell0 = 15.0, cells = 31, end = 32.0, rate = 0.59999996, alpha = 254.0, fade = 5.0,
		colour = Color(0x88 / 128.0, 0x88 / 128.0, 0x88 / 128.0, 1.0), grid = Vector2i(8, 4)}
const MODE_WALL_RING := 1.5             # mode 0xf: the ring speed x 1.5

var bursts: Array = []                  # [{row, basis, alpha, rise: Vector3, parts: [{pos, vel, counter, scale, flip}]}]
var rng: GameRng
var tex: Texture2D
var mesh: MeshInstance3D


func _init(generator: GameRng, texture: Texture2D = null) -> void:
	rng = generator
	tex = texture


## The shortest-arc frame that turns +Y onto `normal` (FUN_00100618 then FUN_00101dd0).
static func frame_to(normal: Vector3) -> Basis:
	var n := normal.normalized()
	if n.is_zero_approx():
		return Basis.IDENTITY
	var axis := Vector3.UP.cross(n)
	if axis.length() < 1e-6:
		return Basis.IDENTITY if n.y > 0.0 else Basis(Vector3.RIGHT, PI)
	return Basis(axis.normalized(), Vector3.UP.angle_to(n))


## FUN_002806c0's wall hit at `point` (the root slot's origin) against a wall of normal `normal`.
func wall_hit(point: Vector3, normal: Vector3, size := 1.0, ring := 0.5) -> void:
	var row := WALL
	var b := frame_to(normal)
	var parts := []
	var n: int = row.count
	for i in n:
		var flip := rng.mt_int() & 3
		var d := Vector3(rng.mt_float() - 0.5, rng.mt_float() - 0.5, rng.mt_float() - 0.5).normalized()
		var p := point + d * float(row.spread)
		var t := (float(i) / n + rng.mt_float() - 0.5) * TAU
		var rv := Vector3(sin(t), 0.0, cos(t)) * (float(row.ring) * ring * MODE_WALL_RING)
		var v := (Vector3(rng.mt_float() - 0.5, rng.mt_float() - 0.5, rng.mt_float() - 0.5) + rv).normalized()
		v = b * (v * (rng.mt_float() * float(row.speed) * size))
		parts.append({pos = p, vel = v, counter = float(row.cell0), scale = float(row.scale), half = float(row.half) * size,
				flip = flip})
	bursts.append({row = row, alpha = float(row.alpha), rise = b * Vector3(0.0, float(row.rise), 0.0), parts = parts})


## FUN_0027fb40: one frame of every burst.
func step() -> void:
	var live := []
	for bu in bursts:
		var row: Dictionary = bu.row
		bu.alpha -= float(row.fade)
		var going := false
		for p in bu.parts:
			if p.counter < float(row.end):
				going = true
			p.counter += float(row.rate)
			p.pos += p.vel
			p.vel += bu.rise
			p.scale += float(row.grow)
		if going:
			live.append(bu)
	bursts = live


## The billboards (the record's mix blend; alpha byte / 128, the texture's alpha).
func draw(camera: Transform3D) -> void:
	if mesh == null:
		return
	var right := camera.basis.x
	var up := camera.basis.y
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var col := PackedColorArray()
	for bu in bursts:
		var row: Dictionary = bu.row
		var grid: Vector2i = row.grid
		var c: Color = row.colour
		c = GsDepth.stored(Color(c, clampf(bu.alpha / 128.0, 0.0, 1.0)))
		for p in bu.parts:
			var cell := mini(int(p.counter), int(row.cells))
			var u0 := float(cell % grid.x) / grid.x
			var v0 := float(cell / grid.x) / grid.y
			var du := 1.0 / grid.x
			var dv := 1.0 / grid.y
			var us := [u0, u0 + du]
			var vs := [v0, v0 + dv]
			if int(p.flip) & 1:
				us.reverse()
			if int(p.flip) & 2:
				vs.reverse()
			var h: float = p.half * p.scale
			var q := [p.pos - (right - up) * h, p.pos + (right + up) * h, p.pos - (right + up) * h, p.pos + (right - up) * h]
			var t := [Vector2(us[0], vs[0]), Vector2(us[1], vs[0]), Vector2(us[0], vs[1]), Vector2(us[1], vs[1])]
			for k in [0, 1, 2, 2, 1, 3]:
				v.append(q[k])
				uv.append(t[k])
				col.append(c)
	StageSplash._fill(mesh, v, uv, col)
