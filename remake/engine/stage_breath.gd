class_name StageBreath
extends RefCounted
## Breath vapour: a port of the stage effect object type 24 `Breath` (constructor FUN_0015c8b0, singleton DAT_003dcd20, task
## vtable 0x4b1ef0: init FUN_0015c9b8 / FUN_0015caf8, update FUN_0015d288, draw alpha FUN_0015d500; docs/formats/stage-
## geometry.md 3.3 "Breath"; A10 addresses, identical in B03).  The record's matrix carries the parameters: its translation
## (speed, damping, rise), its rotation as Euler angles x 360 (wind gain, wind damping, growth a second), its axis lengths (fade
## in, fade out, life, seconds); a = spin, b = the alpha.  The motion-script command 49 (FUN_0015c928: 0.4 s, or its argument in
## frames in event scripts) and a voice that starts (FUN_0027bc90) make a fighter breathe: every 0.024 .. 0.036 s a puff
## (FUN_0015cd40) leaves the mouth (default) or the points of DAT_003dcd00 for two special states, at most 20 a fighter and 40 in
## all.  Each puff: velocity `dir x speed x dt`, damped by `damping` a frame plus its own wind velocity (`x wind damping + the
## fighter's wind x gain x dt`), rising by `rise x dt` a frame; it grows by `growth x dt` from 0.02, turns, and fades in / out.
## The puffs are mix-blended billboards (sprite draw type 4, ALPHA 0x44) of the record's texture, flipped at random.

const PUFFS := 40                       # FUN_0015caf8: 0x28 sprites (0x50 bytes) and states (0x40 bytes)
const SIDE_MAX := 20                    # FUN_0015cd40: at most 0x14 puffs a fighter
const START_SIZE := 0.02                # 0x3ca3d70a
const MOUTH_OUT := 0.03                 # 0x3cf5c28f: the puff starts this far out of the mouth
const INTERVAL := 0.03                  # FUN_0015d168: the next puff in (0.8 .. 1.2) x 0.03 s
const COMMAND_TIME := 0.39999998        # 0x3ecccccc: command 49 in a fighter script, and a voice
const DEG := 360.0
## The default mouth (matrix-array slots of `fighter + 0xb94`): the mean of 75 / 67 / 81 (hoho_l, hoho_r, ago), the puff
## leaves slot 78 (kuchi_up) away from it.
const MOUTH_SLOTS := [75, 67, 81]
const LIP_SLOT := 78
## DAT_003dcd00: {fighter state +0x2320, sub-state +0x232e (-1 any), [{point, direction, slot}]} (0x3dcc10 / 0x3dcc70).
const SPECIAL := [
	{state = 0xe, sub = -1, points = [[Vector3(0, 0.11, 0.099999994), Vector3(-0.196115986, -0.438528985, 0.87705797), 82],
			[Vector3(0, 0.11, 0.099999994), Vector3(0.196115986, -0.438528985, 0.87705797), 82]]},
	{state = 8, sub = 1, points = [[Vector3(0.099999994, 0, -0.099999994), Vector3(0.57346195, 0.819231987, 0), 108],
			[Vector3(0.099999994, 0, -0.099999994), Vector3(0.57346195, -0.819231987, 0), 108], [Vector3(0.02, 0, 0), Vector3(1, 0, 0), 116]]},
]
## FUN_0015c928: no breath while the fighter is out (+0x2334 = 0) or in these states (5 only with sub-state 1).
const NO_BREATH := [0xf, 0x14, 0x11, 0x26, 0x27]
## FUN_0015d500: the alpha factor by the fighter's state (sub-state 0).
const DIM_STATES := [5, 0x12, 8, 0x25]
const DIM := 0.5
const DIM_E := 0.29999998
const NEAR := 0.5                       # FUN_00155948(sprite +0x1c, 0.5, 1): faded in from 0.5 to 1 m of view depth [L]
const FAR := 1.0

var speed := 0.0                        # +0xf4 .. +0x11c
var damping := 0.0
var rise := 0.0
var wind_gain := 0.0
var wind_damping := 0.0
var growth := 0.0
var fade_in := 0.0
var fade_out := 0.0
var life := 0.0
var spin := 0.0
var alpha := 0.0
var sides: Array = [{timer = 0.0, interval = 0.0, time = 0.0, count = 0}, {timer = 0.0, interval = 0.0, time = 0.0, count = 0}]
var puffs: Array = []                   # [{on, side, pos, vel, wind, age, life, turn, rate, size, a, flip}]
var next := 0                           # +0xe8: the ring index of the next free puff
var rng: GameRng                        # TT800 (FUN_0015cd40, FUN_0015d168): the host's
var tex: Texture2D
var mm: MultiMeshInstance3D


func _init(record: Dictionary, texture: Texture2D, generator: GameRng) -> void:
	rng = generator
	tex = texture
	var m := StageAnim.engine_matrix(record.matrix)
	var sc := m.basis.get_scale()                                      # FUN_00102488: the axis lengths
	var e := m.basis.orthonormalized().get_euler(EULER_ORDER_ZYX) / TAU * DEG   # FUN_00101e48 (the inverse of StageAnim.euler) x 360
	speed = m.origin.x
	damping = m.origin.y
	rise = m.origin.z
	wind_gain = e.x
	wind_damping = e.y
	growth = e.z
	fade_in = sc.x
	fade_out = sc.y
	life = sc.z
	spin = float(record.a)
	alpha = float(record.b)
	for i in PUFFS:
		puffs.append({on = false, side = 0, pos = Vector3.ZERO, vel = Vector3.ZERO, wind = Vector3.ZERO, age = 0.0, life = 0.0,
				turn = 0.0, rate = 0.0, size = 1.0, a = 0.0, flip = 0})


## FUN_0015c928 / FUN_0015d6d8: fighter `side` breathes for `time` seconds (command 49, a voice) unless out or in a state
## without breath.
func breathe(side: int, time: float, active: bool, state: int, sub: int) -> void:
	if not active or state in NO_BREATH or (state == 5 and sub == 1):
		return
	sides[side].time = time


## One frame (FUN_0015d168, FUN_0015d288): `slot_world.call(side, slot) -> Transform3D` (null: no fighter there), `wind_at`
## the fighters' winds (WindRoot +0x110 / +0x120), `states` [[state, sub]] per side.
func step(dt: float, slot_world: Callable, wind_at: Array, states: Array) -> void:
	for side in 2:
		var s: Dictionary = sides[side]
		if s.time == 0.0:
			continue
		s.timer += dt
		if s.interval < s.timer:
			_emit(side, dt, slot_world, states[side])
			s.timer = 0.0
			s.interval = (rng.tt_float() * 0.39999998 + 0.79999995) * INTERVAL
		s.time -= dt
		if s.time < 0.0:
			s.time = 0.0
			s.timer = 0.0
			s.interval = 0.0
	for p in puffs:
		if not p.on:
			continue
		p.turn += p.rate * dt
		p.wind = p.wind * wind_damping + (wind_at[p.side] as Vector3) * (dt * wind_gain)
		p.vel = p.vel * damping + p.wind
		p.vel.y += rise * dt
		p.pos += p.vel
		p.age += dt
		if p.life <= p.age:
			p.on = false
			sides[p.side].count -= 1
		p.size += growth * dt
		var k := 1.0
		if p.age < fade_in:
			k = p.age / fade_in
		elif p.life - fade_out < p.age:
			k = (p.life - p.age) / fade_out
		p.a = k * alpha


## FUN_0015cd40: the puffs of one emission (one at the mouth, or one per special point).
func _emit(side: int, dt: float, slot_world: Callable, state: Array) -> void:
	if sides[side].count >= SIDE_MAX:
		return
	var special: Dictionary = {}
	for sp in SPECIAL:
		if sp.state == state[0] and (sp.sub == -1 or sp.sub == state[1]):
			special = sp
			break
	var n: int = special.points.size() if not special.is_empty() else 1
	for k in n:
		var p: Dictionary = {}
		for i in PUFFS:
			var j := next % PUFFS
			next = j + 1
			if not puffs[j].on:
				p = puffs[j]
				sides[side].count += 1
				break
		if p.is_empty():
			continue
		p.age = 0.0
		p.side = side
		p.life = life * (rng.tt_float() * 0.19999999 + 0.9)
		p.rate = rng.tt_float() * spin * (1.0 if rng.tt_int() & 0x100 else -1.0)
		rng.tt_int()                    # +4 = 1 or -1 by the word's bit 0, read by neither the update nor the draw [L]
		p.turn = 0.0
		p.wind = Vector3.ZERO
		p.a = 0.0
		p.size = START_SIZE
		p.flip = rng.tt_int() & 3
		p.on = true
		if special.is_empty():
			var c := Vector3.ZERO
			for sl in MOUTH_SLOTS:
				c += (slot_world.call(side, sl) as Transform3D).origin
			c /= 3.0
			var lip: Vector3 = (slot_world.call(side, LIP_SLOT) as Transform3D).origin
			var d := (lip - c).normalized()
			p.vel = d * (speed * dt)
			p.pos = d * MOUTH_OUT + lip
		else:
			var pt: Array = special.points[n - 1 - k]
			var m: Transform3D = slot_world.call(side, int(pt[2]))
			p.vel = (m.basis * (pt[1] as Vector3)) * (speed * dt)
			p.pos = m * (pt[0] as Vector3)


## FUN_0015d500 and the draw: alpha x the fighter's state factor x the near fade, into the billboards.
func draw(camera: Transform3D, states: Array) -> void:
	if mm == null:
		return
	var f := []
	for st in states:
		f.append(DIM if st[0] in DIM_STATES and st[1] == 0 else (DIM_E if st[0] == 0xe else 1.0))
	var mmm := mm.multimesh
	var fwd := -camera.basis.z
	for i in PUFFS:
		var p: Dictionary = puffs[i]
		if not p.on:
			mmm.set_instance_color(i, Color(1, 1, 1, 0))
			continue
		var depth: float = ((p.pos as Vector3) - camera.origin).dot(fwd)
		var near := 0.0 if depth < NEAR else (1.0 if depth > FAR else (depth - NEAR) / (FAR - NEAR))
		mmm.set_instance_transform(i, Transform3D(Basis.IDENTITY, p.pos))
		mmm.set_instance_color(i, Color(1, 1, 1, clampf(p.a * f[p.side] * near, 0.0, 1.0)))
		mmm.set_instance_custom_data(i, Color(p.size, p.size, p.turn, 256 * p.flip))
