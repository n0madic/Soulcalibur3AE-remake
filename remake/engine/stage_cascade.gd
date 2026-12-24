class_name StageCascade
extends RefCounted
## Falling-water streaks: a port of the stage effect object type 14 `SplashMng` (0088, 0202, 0536; constructor FUN_00291080,
## manager FUN_002910e0 vtable 0x4b54e0; docs/formats/stage-geometry.md 3.3 "Falling water"; A10 addresses, identical in B03).
## Every point pair (A, B) is a `SplashFc` faucet (FUN_00291438, update FUN_00291500); the points' second vectors x 360 hold its
## parameters: A2 = (interval s, speed m/s, length), B2 = (spread x, ring size x 100, spread z).  Every interval a faucet below its
## cap (record b) and the manager below its cap (record a) drop a streak (FUN_00291368 -> FUN_00291d00 in the `RainEffect`
## task, FUN_002917e0 / update FUN_00291ae8): from A to B, both moved by the same random offset within the spread (A by another
## +-0.25), `1.5 x length` long, falling at `speed / 60` a frame, drawn as a screen-facing ribbon 0.08 m wide (FUN_00291e60:
## texture 1, its tail transparent, ALPHA 0x48) unless its middle is within 2 m of the camera.  When its tail reaches B's height
## a splash sprite starts at B (FUN_002913c0 -> FUN_00292510 in the `SplashEffect` task, update FUN_002923d8: texture 0, the 8
## frames of a 4 x 2 sheet over 16 frames, half size = the ring size, raised by half of it); the streak ends when its head is
## below B, the counts drop when the sprite ends (FUN_00291408).

const TICK := 1.0 / 60.0                # FUN_00291500: the faucet timers count 1 / 60 s a frame
const SPREAD_START := 0.5               # A moves by a further r x 0.5 - 0.25 in x / z
const LENGTH := 1.5                     # FUN_00291d00: the streak is 1.5 x A2.z long
const HALF_WIDTH := 0.04                # 0x3d23d70a
const NEAR := 2.0                       # hidden while its middle is within 2 m of the camera
const END_STRETCH := 0.39999998         # FUN_00291e60: the ends stretch by 0.4 x the half width in the view plane
const RING_LIFE := 16.0                 # 0x41800000 frames
const RING_FRAMES := 8.0
const GRID := Vector2(4, 2)
const TAIL := Color(0.25, 0.25, 0.25, 0.0)
const HEAD := Color(0.5, 0.5, 0.5, 0.5)
const DEG := 360.0

var faucets: Array = []                 # [{a, b, interval, speed, length, ring, spread: Vector2, cap, count, timer}]
var cap := 0                            # manager +0x7c
var count := 0                          # manager +0x84
var streaks: Array = []                 # pool of `cap`: {on, faucet, pos, end, streak, v, rung}
var rings: Array = []                   # pool of `cap`: {on, pos, size, frame, rate, life, faucet}
var rng: GameRng                        # Park-Miller (FUN_00291500): the host's
var tex: Array = []                     # [ring sheet, streak]
var streak_mesh: MeshInstance3D
var ring_mm: MultiMeshInstance3D


func _init(record: Dictionary, textures: Array, generator: GameRng) -> void:
	rng = generator
	tex = textures
	cap = int(record.a)
	var pts: Array = record.points
	for k in pts.size() / 2:
		var p: Array = pts[2 * k]
		var q: Array = pts[2 * k + 1]
		faucets.append({a = Vector3(p[0], p[1], p[2]), b = Vector3(q[0], q[1], q[2]), interval = float(p[4]) * DEG,
				speed = float(p[5]) * DEG, length = float(p[6]) * DEG, ring = float(q[5]) * DEG / 100.0,
				spread = Vector2(float(q[4]) * DEG, float(q[6]) * DEG), cap = int(record.b), count = 0,
				timer = float(p[4]) * DEG})
	for i in cap:
		streaks.append({on = false, faucet = 0, pos = Vector3.ZERO, end = Vector3.ZERO, streak = Vector3.ZERO, v = Vector3.ZERO,
				rung = false})
		rings.append({on = false, pos = Vector3.ZERO, size = 0.0, frame = 0.0, rate = 0.0, life = 0.0, faucet = 0})


## One frame: the faucets (FUN_00291500), the streaks (FUN_00291ae8, against the camera position), the splash sprites
## (FUN_002923d8).
func step(cam: Vector3) -> void:
	for k in faucets.size():
		var f: Dictionary = faucets[k]
		f.timer -= TICK                         # 1 / DAT_0039955f a frame
		if f.timer > 0.0:
			continue
		while true:
			if f.count < f.cap:
				f.count += 1
				var dx: float = (f.spread.x + f.spread.x) * rng.pm_float() - f.spread.x
				var dz: float = (f.spread.y + f.spread.y) * rng.pm_float() - f.spread.y
				var a: Vector3 = f.a + Vector3(dx + (rng.pm_float() * SPREAD_START - 0.25), 0.0, 0.0)
				var b: Vector3 = f.b + Vector3(dx, 0.0, dz)
				a.z += dz + (rng.pm_float() * SPREAD_START - 0.25)
				if count < cap:                 # FUN_00291368
					count += 1
					_drop(k, a, b)
			f.timer += f.interval
			if f.timer > 0.0 or f.interval <= 0.0:
				break
	for s in streaks:
		if not s.on:
			continue
		var tail: Vector3 = s.pos
		var head: Vector3 = s.pos + s.streak
		if tail.y <= s.end.y:
			tail = s.end
		s.visible = ((tail + head) * 0.5).distance_to(cam) > NEAR
		s.tail = tail
		s.head = head
		if (s.pos as Vector3).y <= s.end.y and not s.rung:
			_ring(s.faucet, s.end)
			s.rung = true
		if head.y <= s.end.y:
			s.on = false
		s.pos -= s.v
	for r in rings:
		if not r.on:
			continue
		r.cell = int(r.frame)
		r.frame += r.rate
		r.life -= 1.0
		if r.life <= 0.0:
			r.on = false
			count -= 1                          # FUN_00291408
			faucets[r.faucet].count -= 1


## FUN_00291d00: a free streak from `a` falling toward `b`.
func _drop(k: int, a: Vector3, b: Vector3) -> void:
	for s in streaks:
		if s.on:
			continue
		var f: Dictionary = faucets[k]
		var d := (a - b).normalized()
		s.on = true
		s.faucet = k
		s.rung = false
		s.pos = a
		s.end = b
		s.streak = d * (f.length * LENGTH)
		s.v = d * (f.speed / 60.0)
		s.visible = false
		return


## FUN_00292510: a free splash sprite at `at` raised by half its size.
func _ring(k: int, at: Vector3) -> void:
	for r in rings:
		if r.on:
			continue
		var size: float = faucets[k].ring
		r.on = true
		r.faucet = k
		r.size = size
		r.pos = at + Vector3(0, size * 0.5, 0)
		r.rate = RING_FRAMES / RING_LIFE
		r.frame = 0.0
		r.life = RING_LIFE
		r.cell = 0
		return


## The draw: the streaks as screen-facing ribbons (FUN_00291e60 in the camera frame), the sprites as billboards.
func draw(camera: Transform3D) -> void:
	if streak_mesh:
		var inv := camera.affine_inverse()
		var v := PackedVector3Array()
		var uv := PackedVector2Array()
		var col := PackedColorArray()
		for s in streaks:
			if not s.on or not s.get("visible", false):
				continue
			var q := ribbon(inv * (s.tail as Vector3), inv * (s.head as Vector3), HALF_WIDTH)
			if q.is_empty():
				continue
			var t := [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]
			var c := [GsDepth.stored(TAIL), GsDepth.stored(TAIL), GsDepth.stored(HEAD), GsDepth.stored(HEAD)]
			for i in [0, 1, 2, 2, 1, 3]:
				v.append(camera * (q[i] as Vector3))
				uv.append(t[i])
				col.append(c[i])
		StageSplash._fill(streak_mesh, v, uv, col)
	if ring_mm:
		var mm := ring_mm.multimesh
		for i in rings.size():
			var r: Dictionary = rings[i]
			if not r.on:
				mm.set_instance_color(i, Color(1, 1, 1, 0))
				continue
			mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, r.pos))
			mm.set_instance_color(i, Color(1, 1, 1, 1))
			mm.set_instance_custom_data(i, Color(r.size, r.size, 0.0, r.get("cell", 0)))


## FUN_00291e60 in the camera frame: both ends pushed apart by 0.4 w along the segment, a segment shorter than 2 w on screen
## stood up to 2 w about its middle, then the corners +-w across it in the view plane; [] when degenerate.
static func ribbon(t: Vector3, h: Vector3, w: float) -> Array:
	var d := h - t
	if d.is_zero_approx():
		return []
	d = d.normalized() * (w * END_STRETCH)
	t -= d
	h += d
	d = h - t
	var keep := d.z
	d.z = 0.0
	if d.length_squared() < (w + w) * (w + w):
		var mid := (t + h) * 0.5
		t = mid - Vector3(0, w, 0)
		h = mid + Vector3(0, w, 0)
		d = Vector3(0, w + w, 0)
	else:
		d.z = keep
	if d.is_zero_approx():
		return []
	var p := d.cross(Vector3(0, 0, 1))
	if p.is_zero_approx():
		return []
	p = p.normalized() * w
	return [t - p, t + p, h - p, h + p]
