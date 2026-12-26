class_name StageSplash
extends RefCounted
## Water splashes: a port of the stage effect object type 29 `SplashM` (constructor FUN_002ed8d8, singleton DAT_00540f6c, first
## record only; docs/formats/stage-geometry.md 3.3 "Water splash"; A10 addresses, identical in B03).  A fighter whose root
## sinks below a water floor (sc3_stage_ground_query -> FUN_002ed958, once per side until it leaves the water; StagePush's
## "splash" event) gets a splash at its matrix-array slot 2 (FUN_002edaf0): 36 `wave` sheets (FUN_002eebe8 / FUN_002eec20,
## update FUN_002eef60: 9 + 9 at once, 18 after 17 frames, each turned at random about y), two `drop` groups (FUN_002ee270 /
## FUN_002ee2a8, update FUN_002ee500: 70 and 100 droplets) and with each group a `Ripple` pool (FUN_002ed3e0, spawn
## FUN_002ed638, update FUN_002ed728) of half its size.  Everything counts in frames (DAT_00399570 = 1 at 59.94 Hz).  The
## record's textures: 0 the sheets, 1 the droplets, 2 the ripples, all drawn additively (ALPHA 0x48).  The lava of stage 0x11,
## which has no such object, is FxLava's.  Not ported: the scaled splash of the event-script command (FUN_002eda88 -> FUN_002ede28).

const WAVE_VERTS := 10                  # FUN_002eec20: a strip of 10 vertices (inner / outer pairs)
const WAVE_FALL := -0.0108888866        # 0xbc32674d: +0xe4, the sheets' fall a frame
const WAVE_LATE := 17.0                 # 0x41880000: the third ring starts 17 frames late
const WAVE_FADE_UP := 0.02              # the outer alpha a frame once falling
const WAVE_FADE := 0.024999999          # every alpha a frame once below the water
const INNER_ALPHA := 0.25
const DROP_GROUPS := [[1.5, 1.0, 0.0, 70], [0.5, 1.3, 17.0, 100]]   # FUN_002ee270(spread, rise, delay, count)
const DROP_DELAY := 5.0                 # + r x 5 frames
const DROP_SPREAD := 0.099999994        # the start +-0.1 about the splash in x / z
const DROP_G := -9.799999
const DROP_G_SIZE := 3.0
const DROP_G_SCALE := 0.0008333333      # 1 / 1200
const DROP_TERMINAL := 8.5
const DROP_END := 90.0                  # the group ends 90 frames after its start once no droplet is left
const DROP_KEEP := 70.0                 # a landing droplet holds the group's timer at most at 70
const SPLASH_RIPPLE := [0.034999996, 90.0, 0.5]  # FUN_002ee500: size spread / 2, speed 0.035, 90 frames, alpha 0.5
const DROP_RIPPLE_LIFE := 20.0          # a landing droplet: size 2w, speed w, 20 frames, alpha 1
const SPRITE_CAP := 340                 # billboards: two splashes' droplets at once
const SOUNDS := [[0x32, 0xc6], [0x4b, 0xc7], [0x64, 0xc8]]   # FUN_002ed958: the stage bank's entry below a weight in kg
const SOUND_HEAVY := 0xc9
const WEIGHT := 65                      # of a fighter without its info record

var tex: Array = []                     # [sheet, droplet, ripple]
var splashes: Array = []                # [{waves: [...], drops: [...]}]
var rng: GameRng                        # libc rand (FUN_002edaf0, FUN_002eec20, FUN_002ee2a8, FUN_002ee500): the host's
var wave_mesh: MeshInstance3D
var ripple_mesh: MeshInstance3D
var drop_mm: MultiMeshInstance3D


func _init(textures: Array, generator: GameRng) -> void:
	tex = textures
	rng = generator


## FUN_002ed958: the stage bank's entry (SoundSE.stage_request) of a fighter of `kg` going under.
static func sound_of(kg: int) -> int:
	for s: Array in SOUNDS:
		if kg < s[0]:
			return s[1]
	return SOUND_HEAVY


## FUN_002edaf0: a splash at `at` (the fighter's slot 2).
func start(at: Vector3) -> void:
	var sp := {waves = [], drops = []}
	for i in 9:                         # a = 2 + 3 i / 9, b = 17 - 10 i / 9
		var k := float(i) * 0.111111104
		sp.waves.append(_wave(k * 3.0 + 2.0, k * -10.0 + 17.0, 0.0, at))
	for i in 9:
		var a := rng.libc_float() * 5.0 + 0.25
		var b := rng.libc_float() * 5.0 + 7.0
		sp.waves.append(_wave(a, b, 0.0, at))
	for i in 18:
		var k := float(i) * 0.055555552
		var a := k + k + 0.25 + (0.25 if i % 4 == 3 else 0.0)
		sp.waves.append(_wave(a, k * -14.0 + 21.0, WAVE_LATE, at))
	for g in DROP_GROUPS:
		sp.drops.append(_drops(g[0], g[1], g[2], int(g[3]), at))
	splashes.append(sp)


## FUN_002eebe8 / FUN_002eec20: the sheet's strip (local to a random turn about y at `at`): inner vertices (even) t = 1,
## alpha 0.25, outer (odd) t = 0, alpha 1; the outer ring starts a / 8 out (x+, z+, x-, z-, x+).
func _wave(a: float, b: float, delay: float, at: Vector3) -> Dictionary:
	var w := {delay = delay, a = a, vy = b / 60.0, h = a / 60.0, turn = rng.libc_float(), at = at, done = false,
			p = [], st = [], alpha = []}
	for k in WAVE_VERTS:
		w.p.append(Vector3.ZERO)
		w.alpha.append(INNER_ALPHA if k % 2 == 0 else 1.0)
	w.st = [Vector2(0.29999998, 1), Vector2(0, 0), Vector2(0.7, 1), Vector2(1, 0), Vector2(0.29999998, 1), Vector2(0, 0), Vector2(0.7, 1),
			Vector2(1, 0), Vector2(0.29999998, 1), Vector2(0, 0)]
	var r := a * 0.125
	w.p[1].x += r
	w.p[3].z += r
	w.p[5].x -= r
	w.p[7].z -= r
	w.p[9].x += r
	return w


## FUN_002ee270 / FUN_002ee2a8: a droplet group and its ripple pool (half its size).
func _drops(spread: float, rise: float, delay: float, count: int, at: Vector3) -> Dictionary:
	var g := {spread = spread, rise = rise, delay = delay, at = at, timer = 0.0, done = false, parts = [], ripples = []}
	for i in count:
		g.parts.append({wait = delay + rng.libc_float() * DROP_DELAY, on = false, pos = Vector3.ZERO, v = Vector3.ZERO, g = 0.0,
				w = 0.0, width = 0.0, height = 0.0, a = 0.0})
	for i in count / 2:
		g.ripples.append({free = true, c = Vector3.ZERO, s = 0.0, speed = 0.0, life = 0.0, a0 = 0.0, a = 0.0})
	return g


## One frame of every splash (the tasks' updates); `cam_pitch` = the camera's pitch in turns (FUN_00136030).
func step(cam_pitch: float) -> void:
	for sp in splashes.duplicate():
		for w in sp.waves:
			if not w.done:
				_wave_step(w)
		for g in sp.drops:
			if not g.done:
				_drops_step(g, cos(cam_pitch * TAU))
			_ripples_step(g)
		if sp.waves.all(func(w): return w.done) and sp.drops.all(func(g): return g.done and g.ripples.all(func(r): return r.free)):
			splashes.erase(sp)


## FUN_002eef60.
func _wave_step(w: Dictionary) -> void:
	if w.delay > 0.0:
		w.delay -= 1.0
		return
	w.vy += WAVE_FALL
	for k in range(1, WAVE_VERTS, 2):
		w.p[k].y += w.vy
	w.p[1].x += w.h
	w.p[3].z += w.h
	w.p[5].x -= w.h
	w.p[7].z -= w.h
	w.p[9].x += w.h
	for k in range(0, WAVE_VERTS, 2):
		w.p[k] = w.p[k + 1] * 0.5
	var d: float = w.a * 0.0625
	w.p[0].x += d
	w.p[2].z += d
	w.p[4].x -= d
	w.p[6].z -= d
	w.p[8].x += d
	if w.vy < 0.0:
		for k in range(1, WAVE_VERTS, 2):
			w.alpha[k] -= WAVE_FADE_UP
	if w.p[1].y < 0.0:
		for k in range(1, WAVE_VERTS):
			w.p[k].y = 0.0
		for k in WAVE_VERTS:
			w.alpha[k] -= WAVE_FADE
	if w.alpha[1] < 0.0:
		w.done = true


## FUN_002ee500.
func _drops_step(g: Dictionary, stretch: float) -> void:
	if g.delay >= 0.0:
		g.delay -= 1.0
		if g.delay <= 0.0:
			_ripple(g, g.spread * 0.5, SPLASH_RIPPLE[0], SPLASH_RIPPLE[1], SPLASH_RIPPLE[2], g.at)
			g.timer = 0.0
	var live := false
	for p in g.parts:
		if p.wait > 0.0:
			p.wait -= 1.0
			live = true
			if p.wait > 0.0:
				continue
			p.pos = g.at + Vector3(rng.libc_float() * 0.19999999 - DROP_SPREAD, 0.0, rng.libc_float() * 0.19999999 - DROP_SPREAD)
			p.w = rng.libc_float() * 0.034999996 + 0.005
			p.v.y = (rng.libc_float() * 6.5 + 7.0) / 60.0 * g.rise
			var r1 := rng.libc_float()
			p.v.x = (r1 + r1 - 1.0) / 60.0 * (rng.libc_float() * 0.5 + 0.5) * g.spread
			var r2 := rng.libc_float()
			p.v.z = (r2 + r2 - 1.0) / 60.0 * (rng.libc_float() * 0.5 + 0.5) * g.spread
			p.g = (DROP_G - p.w * DROP_G_SIZE) * DROP_G_SCALE
			p.on = true
		if not p.on:
			continue
		live = true
		p.v.y += p.g
		var low: float = p.g * 60.0 * p.w * DROP_TERMINAL
		if p.v.y < low:
			p.v.y = low
		p.height = p.w + stretch * absf(p.v.y * 0.5) * 60.0 * p.w
		p.width = p.w * 1.125 - p.height * 0.125
		p.pos += p.v
		p.a = rng.libc_float()
		if p.pos.y < g.at.y and p.v.y < 0.0:
			_ripple(g, p.width * 2.0, p.width, DROP_RIPPLE_LIFE, 1.0, p.pos)
			g.timer = minf(g.timer, DROP_KEEP)
			p.on = false
	g.timer += 1.0
	if not live and g.timer > DROP_END:
		g.done = true


## FUN_002ed638: the first free ripple of the pool: a square of half size `s` at `c`, growing by `speed` a frame, its alpha
## falling from `a0` to 0 over `life` frames.
func _ripple(g: Dictionary, s: float, speed: float, life: float, a0: float, c: Vector3) -> void:
	for r in g.ripples:
		if r.free:
			r.free = false
			r.c = c
			r.s = s
			r.speed = speed
			r.life = life
			r.a0 = a0
			r.a = a0
			return


## FUN_002ed728.
func _ripples_step(g: Dictionary) -> void:
	for r in g.ripples:
		if r.free:
			continue
		r.s += r.speed
		r.a -= r.a0 / r.life
		if r.a <= 0.0:
			r.free = true


## The draw: the sheets as triangle strips, the ripples as flat quads (ArrayMeshes rebuilt each frame), the droplets as
## stretched billboards.
func draw() -> void:
	if wave_mesh:
		var v := PackedVector3Array()
		var uv := PackedVector2Array()
		var col := PackedColorArray()
		for sp in splashes:
			for w in sp.waves:
				if w.done or w.delay > 0.0:
					continue
				var m := Transform3D(Basis(Vector3.UP, w.turn * TAU), w.at)
				for k in WAVE_VERTS - 2:          # the strip as triangles
					var tri := [k, k + 1, k + 2]
					for i in tri:
						v.append(m * (w.p[i] as Vector3))
						uv.append(w.st[i])
						col.append(GsDepth.stored(Color(1, 1, 1, clampf(w.alpha[i], 0.0, 1.0))))
		_fill(wave_mesh, v, uv, col)
	if ripple_mesh:
		var v := PackedVector3Array()
		var uv := PackedVector2Array()
		var col := PackedColorArray()
		for sp in splashes:
			for g in sp.drops:
				for r in g.ripples:
					if r.free:
						continue
					var c: Vector3 = r.c
					var s: float = r.s
					var q := [c + Vector3(-s, 0, -s), c + Vector3(s, 0, -s), c + Vector3(-s, 0, s), c + Vector3(s, 0, s)]
					var t := [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]
					for i in [0, 1, 2, 2, 1, 3]:
						v.append(q[i])
						uv.append(t[i])
						col.append(GsDepth.stored(Color(1, 1, 1, clampf(r.a, 0.0, 1.0))))
		_fill(ripple_mesh, v, uv, col)
	if drop_mm:
		var mm := drop_mm.multimesh
		var n := 0
		for sp in splashes:
			for g in sp.drops:
				for p in g.parts:
					if p.on and n < SPRITE_CAP:
						mm.set_instance_transform(n, Transform3D(Basis.IDENTITY, p.pos))
						mm.set_instance_color(n, Color(1, 1, 1, clampf(p.a, 0.0, 1.0)))   # +0x2c: a random alpha each frame
						mm.set_instance_custom_data(n, Color(p.width, p.height, 0.0, 0))
						n += 1
		for i in range(n, SPRITE_CAP):
			mm.set_instance_color(i, Color(1, 1, 1, 0))


static func _fill(mi: MeshInstance3D, v: PackedVector3Array, uv: PackedVector2Array, col: PackedColorArray) -> void:
	var am := mi.mesh as ArrayMesh
	am.clear_surfaces()
	if v.is_empty():
		return
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_COLOR] = col
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
