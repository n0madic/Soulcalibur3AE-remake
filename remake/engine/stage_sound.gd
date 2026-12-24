class_name StageSound
extends RefCounted
## The stage's looped sounds and its sound objects (A10 addresses; docs/formats/stage-geometry.md 3.3 "Stage sounds"):
## * the loop voices: at the stage start FUN_0027c690 keys on every stage-bank entry of the stage's list (the static table
##   0x45f9f0 + 0x170 x stage id: up to 8 u16 ids at +0x100 ended by 0xd6, s16 modes +0x112, floats A +0x124 and B +0x144, slot
##   positions +0x00, directions +0x80) at volume 1, pitch 1, pan 0; every frame FUN_00279958 sets voice i's pan from slot i
##   (x the instance motion) as FUN_0027c460 does and its volume by its mode: 0 `A x DAT_00464ab0` (the bus 11's word: 0.9,
##   ramped from 0 at the start, SoundBus `words[11]`), 1 `(B + A x
##   DAT_00464ae4) x (0.01 when a direction component disagrees in sign with the camera's look-at point, else 1)`
##   (DAT_00464ae4 = 0 and the directions are 0 throughout: B), 2 `B + A / |slot - look-at point|`, 4 A with pan 0x7f, other 0;
##   at most 1.  Skipped in game mode 0x2d.  The voices play on bus 11 (their entries' +0x10, live: group 31, bus 11), which
##   FUN_00273a80 ramps from 0 to its word over 120 frames at the start, writing the word too (`start`: SoundBus.loops_start).
##   `key_loops` keys them on in the host's VoiceRoom, `follow` moves them.
## * the slots: the voices' positions, which the meteor (slot 3 its flight x 0.018, slot 2 random segments), the bats (slot 3)
##   and the type-68 objects move (FUN_0027c898(stage, slot)).
## * type 68 `StgSnd` (FUN_0015eca8 / FUN_0015ed60, update FUN_0015f238), at most 8 entries a stage, `a` = mode, `b` = the
##   sound 0xca + 2 b (DAT_004c0088) of modes 0..2 or the slot of modes 3 / 4: 0 every point plays its sound every `x` s (the
##   point's second vector x 360: x interval, y first timer, z model matrix index 0 = at the point), the timer restarting at
##   0 when the record's position x != 0; 1 a model matrix (second x) plays when one of its Euler angles or its height
##   reverses (flags second y), at the point or at model matrix second z; 2 sets the music level from the nearest point (not
##   modelled); 3 puts the slot at the point nearest the eye; 4 moves the slot from point 0 to point 1 over point
##   2 x seconds, linear for the first and last (x - y) / 2, eased between, starting at point 2 z.

const TYPE := 68
const LOOP_LEVEL := 0.9                 # DAT_00464ab0 (struct 0x464a78 + 0x38) without a SoundBus
const DIR_LEVEL := 0.0                  # DAT_00464ae4 (+0x6c): no writer in A10
const DIR_OFF := 0.01
const PAN_FIXED := 0x7f                 # mode 4
const SLOTS := 8
const BAT_PARK := Vector3(100.0, 100.0, 100.0)   # FUN_00161208: slot 3 while no bat holds pool-1 slot 0
const METEOR_SCALE := 0.018
const SOUNDS := [0xca, 0xcc, 0xce, 0xd0, 0xd2, 0xd4]   # DAT_004c0088
const STGSND_MAX := 8
const DEG360 := 360.0
const EPS_ANGLE := -0.0009999999
const MODE_TIMER := 0
const MODE_SWING := 1
const MODE_MUSIC := 2
const MODE_NEAREST := 3
const MODE_TRAVEL := 4
## The stage's voices (0x45f9f0 + 0x170 x stage id): [entry, mode, A, B, slot position]; the directions are 0 in every row.
const LOOPS := {
	0: [[0xbe, 0, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)], [0xc0, 1, 0.39999998, 0.0, Vector3(0.0, 0.0, 99.0)]],
	1: [[0xbe, 0, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)], [0xc0, 1, 0.39999998, 0.0, Vector3(0.0, 0.0, 99.0)]],
	2: [[0xbe, 0, 1.0, 0.0, Vector3(0.0, 0.0, 50.0)], [0xc0, 1, 0.39999998, 0.0, Vector3(0.0, 0.0, 99.0)]],
	3: [[0xbe, 0, 0.29999998, 0.0, Vector3(0.0, 0.0, 99.0)], [0xc0, 1, 0.29999998, 0.0, Vector3(0.0, 0.0, 99.0)], [0xce, 2, 1.0, 0.0, Vector3(0.0, 0.0, -12.0)],
		[0xca, 2, 1.0, 0.0, Vector3(17.0, -1.5, -10.0)], [0xcc, 2, 1.0, 0.0, Vector3(-17.0, -1.5, -10.0)]],
	4: [[0xbe, 0, 1.0, 0.29999998, Vector3(0.0, 0.0, 99.0)], [0xc0, 1, 0.59999996, 0.29999998, Vector3(0.0, 0.0, 99.0)]],
	5: [[0xbe, 0, 1.0, 0.0, Vector3(0.0, 0.0, 25.0)], [0xca, 2, 6.0, 0.0, Vector3(-15.0, 0.0, 0.0)], [0xcc, 2, 6.0, 0.0, Vector3(15.0, 0.0, 5.5)]],
	6: [[0xbe, 0, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)], [0xc0, 1, 0.39999998, 0.29999998, Vector3(0.0, 0.0, 99.0)]],
	7: [[0xbe, 0, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)], [0xc0, 1, 0.39999998, 0.0, Vector3(0.0, 0.0, 99.0)], [0xcc, 2, 2.0, 0.0, Vector3(0.0, 2.0, -13.5)]],
	8: [[0xc0, 1, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)]],
	9: [[0xc0, 1, 0.59999996, 0.0, Vector3(0.0, 0.0, 99.0)]],
	10: [[0xc0, 1, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)], [0xca, 2, 1.0, 0.0, Vector3(8.599999, 2.0, 2.3)], [0xca, 2, 1.0, 0.0, Vector3(-8.599999, 2.0, 2.3)],
		[0xcc, 2, 1.0, 0.0, Vector3(0.0, 0.0, 0.0)], [0xd0, 2, 1.0, 0.0, Vector3(7.3999996, 0.5, 24.75)]],
	11: [[0xc0, 1, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)], [0xca, 0, 1.0, 0.0, Vector3(-23.0, 5.0, 5.0)], [0xcc, 0, 1.0, 0.0, Vector3(0.0, 0.0, 30.0)]],
	12: [[0xbe, 0, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)], [0xca, 2, 12.0, 0.0, Vector3(13.0, -1.0, -9.0)], [0xcc, 2, 12.0, 0.0, Vector3(-13.0, -1.0, -9.0)]],
	13: [[0xbe, 0, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)], [0xc0, 1, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)]],
	14: [[0xc0, 1, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)], [0xca, 2, 12.0, 0.0, Vector3(-28.0, 0.0, -22.0)], [0xcc, 2, 12.0, 0.0, Vector3(28.0, 0.0, -22.0)]],
	15: [[0xc0, 1, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)], [0xcc, 0, 1.0, 0.0, Vector3(60.0, 1.75, -11.0)], [0xcc, 0, 1.0, 0.0, Vector3(-31.0, 2.1, -34.5)]],
	16: [[0xc0, 1, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)]],
	17: [[0xc0, 1, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)], [0xca, 2, 3.0, 0.049999997, Vector3(0.0, 0.0, 0.0)], [0xcc, 2, 3.0, 0.049999997, Vector3(0.0, 0.0, 0.0)],
		[0xce, 2, 3.0, 0.0, Vector3(62.0, 2.0, 42.0)]],
	18: [[0xbe, 0, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)], [0xc0, 1, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)], [0xca, 2, 10.0, 0.0, Vector3(0.0, 0.0, 0.0)],
		[0xcc, 2, 15.0, 0.0, Vector3(0.0, 0.0, 0.0)]],
	19: [[0xbe, 0, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)], [0xc0, 1, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)]],
	20: [[0xbe, 0, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)], [0xc0, 1, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)]],
	21: [[0xbe, 0, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)], [0xc0, 1, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)]],
	22: [[0xbe, 0, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)], [0xc0, 1, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)]],
	23: [[0xbe, 0, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)], [0xc0, 1, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)]],
	24: [[0xbe, 0, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)], [0xc0, 1, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)], [0xca, 2, 7.0, 0.0, Vector3(7.7, 6.5, -26.0)]],
	25: [[0xbe, 0, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)], [0xc0, 1, 1.0, 0.0, Vector3(0.0, 0.0, 99.0)], [0xca, 2, 20.0, 0.0, Vector3(0.0, 0.0, 0.0)]],
}

var stage_id := -1
var voices: Array = []                  # [{index, mode, a, b}] in list order (voice i sounds at slot i)
var slots: Array = []                   # Vector3 per slot (the table's positions, then moved)
var objects: Array = []                 # StgSnd entries
var model_mats: Array = []              # the model's world-matrix table (StageFx.model_mats)
var sounds: Array = []                  # [[stage-bank entry, point]]: the objects' FUN_0027c460 requests of this step
var playing: Array = []                 # [[voice, VoiceMix.Voice]]: the loops keyed on
var buses: SoundBus                     # the sound engine's buses (Bgm.buses): the bus 11's word and its start ramp
var meteor := {t = 0.0, rate = 0.0, a = Vector3.ZERO, b = Vector3.ZERO}   # FUN_0016b710 +0xd0 / +0xd4 / +0xe0 / +0xf0
var rng: GameRng                        # the host's generators (`share`), the object's own until then


## `records` = the stage's type-68 objects (extras.sc3_stage_fx), `mats` = its model matrix table.
func _init(stage := -1, records: Array = [], mats: Array = [], seed_value := 0) -> void:
	stage_id = stage
	model_mats = mats
	rng = GameRng.seeded(seed_value)
	for v in LOOPS.get(stage_id, []):
		voices.append({index = int(v[0]), mode = int(v[1]), a = float(v[2]), b = float(v[3])})
		slots.append(v[4])
	while slots.size() < SLOTS:
		slots.append(Vector3.ZERO)
	for r in records:
		_join(r)


## FUN_0015ed60: one record's entries.
func _join(r: Dictionary) -> void:
	var mode := int(float(r.a) + 0.5)
	var k := int(float(r.b) + 0.5)
	var pts: Array = r.points
	var pos := Vector3(r.matrix[12], r.matrix[13], r.matrix[14]) if (r.matrix as Array).size() >= 16 else Vector3.ZERO
	match mode:
		MODE_NEAREST:
			if objects.size() < STGSND_MAX and k < SLOTS and not pts.is_empty():
				objects.append({mode = mode, slot = k, points = pts.map(func(p): return Vector3(p[0], p[1], p[2])), dist = 0.0})
		MODE_TRAVEL:
			if objects.size() < STGSND_MAX and k < SLOTS and pts.size() >= 3:
				var x := float(pts[2][0])
				var y := float(pts[2][1])
				var rate := EeMem.f(1.0 / EeMem.f(x - y * 0.5))
				objects.append({mode = mode, slot = k, a = Vector3(pts[0][0], pts[0][1], pts[0][2]),
						b = Vector3(pts[1][0], pts[1][1], pts[1][2]), period = x, t = float(pts[2][2]), ramp = EeMem.f((x - y) * 0.5),
						rate = rate, ease = EeMem.f(rate / (y * 0.5)), reset = pos.x != 0.0})
		MODE_TIMER, MODE_SWING, MODE_MUSIC:
			for p in pts:
				if objects.size() >= STGSND_MAX:
					return
				var s := Vector3(p[4], p[5], p[6]) * DEG360
				if s.x < EPS_ANGLE or s.y < EPS_ANGLE:
					s = Vector3(s.x + 180.0, 180.0 - s.y, s.z - 180.0)
				var at := Vector3(p[0], p[1], p[2])
				var snd: int = SOUNDS[k] if k >= 0 and k < SOUNDS.size() else SOUNDS[0]
				match mode:
					MODE_TIMER:
						objects.append({mode = mode, sound = snd, reset = pos.x != 0.0, mat = int(s.z + 0.5), every = s.x, t = s.y,
								at = at})
					MODE_SWING:
						objects.append({mode = mode, sound = snd, at_mat = int(s.z + 0.5), mat = int(s.x + 0.5),
								flags = int(s.y + 0.5) & 0xff, at = at, prev = Vector4.ZERO, dirs = 0})
					MODE_MUSIC:
						objects.append({mode = mode, near = s.x, far = s.y, mat = int(s.z + 0.5), at = at})


## The voices FUN_0027c690 keys on: [{voice, index}]; it starts the bus 11's ramp first (`ramp`; without: the voices alone, as
## a host keys them that comes into a bout whose loops already play, a continue's).
func start(ramp := true) -> Array:
	if buses and ramp:
		buses.loops_start()
	var out := []
	for i in voices.size():
		out.append({voice = i, index = int(voices[i].index)})
	return out


## FUN_0027c690: the group 31 stopped (FUN_0027c290 [B03]), then every loop of the stage keyed on in `room`, from its start.
func key_loops(sound: SoundSE, room: VoiceRoom, ramp := true) -> void:
	stop_loops(room)
	for v in start(ramp):
		var r := sound.stage_request(int(v.index))
		if not r.is_empty():
			r.moving = true
			playing.append([int(v.voice), room.key_on(r)])


func stop_loops(room: VoiceRoom) -> void:
	room.mix().stop_groups([VoiceMix.LOOPS])
	playing.clear()


## FUN_00279958 each frame: the loops' volumes and pans (`mix`).
func follow(eye: Vector3, target: Vector3, motion := Transform3D.IDENTITY) -> void:
	for p in playing:
		var m := mix(int(p[0]), eye, target, motion)
		(p[1] as VoiceMix.Voice).move(float(m.volume), int(m.pan))


## FUN_00279958 for voice i: {volume, pan} heard from `eye` looking at `target`; `motion` = the instance motion M.
func mix(i: int, eye: Vector3, target: Vector3, motion := Transform3D.IDENTITY) -> Dictionary:
	var v: Dictionary = voices[i]
	var p: Vector3 = motion * (slots[i] as Vector3)
	var m := SoundSE.stage_mix(p, eye, target)
	var a: float = v.a
	var b: float = v.b
	var vol := 0.0
	var pan: int = m.pan
	match int(v.mode):
		0:
			vol = EeMem.f(a * (buses.words[SoundBus.LOOPS] if buses else LOOP_LEVEL))
		1:
			vol = EeMem.f(b + DIR_LEVEL * a)     # the directions are 0: never the 0.01 factor
		2:
			vol = EeMem.f(b + a / maxf(p.distance_to(target), SoundSE.POS_NEAR))
		4:
			vol = a
			pan = PAN_FIXED
	return {volume = minf(vol, 1.0), pan = pan}


## FUN_0015f238, once a frame: `eye` the camera's point, `world` the model matrices by address (StageAnim.world), `motion`
## the instance motion M; one-shots go to `sounds`.
func step(dt: float, eye: Vector3, world: Dictionary = {}, motion := Transform3D.IDENTITY) -> void:
	for o in objects:
		match int(o.mode):
			MODE_TIMER:
				o.t = EeMem.f(o.t + dt)
				if o.t < o.every:
					continue
				o.t = 0.0 if o.reset else EeMem.f(o.t - o.every)
				var at: Variant = _mat_pos(int(o.mat), world) if int(o.mat) != 0 else motion * (o.at as Vector3)
				if at != null:
					sounds.append([o.sound, at])
			MODE_SWING:
				var mt: Variant = _mat(int(o.mat), world)
				if mt == null:
					continue
				var t: Transform3D = mt
				var e := t.basis.get_euler(EULER_ORDER_XYZ)  # FUN_00101e48 [L: the axis order]
				var now := Vector4(e.x, e.y, e.z, t.origin.y)
				var dirs := 0                       # +0x65: bit 2c rising, 2c + 1 falling (the previous values start at 0)
				var d: Vector4 = now - (o.prev as Vector4)
				for c in 4:
					if d[c] > 0.0:
						dirs |= 1 << (2 * c)
					elif d[c] < 0.0:
						dirs |= 2 << (2 * c)
				var hit := false
				for c in 8:
					var partner := c ^ 1
					if int(o.flags) & (1 << c) and int(o.dirs) & (1 << partner) and dirs & (1 << c):
						hit = true
				o.prev = now
				o.dirs = dirs
				if hit:
					var at: Variant = _mat_pos(int(o.at_mat), world) if int(o.at_mat) != 0 else motion * (o.at as Vector3)
					if at != null:
						sounds.append([o.sound, at])
			MODE_NEAREST:
				var best := 1e9
				var local := motion.affine_inverse() * eye
				for p in o.points:
					var d := local.distance_to(p)
					if d < best:
						best = d
						slots[o.slot] = p
				o.dist = best
			MODE_TRAVEL:
				slots[o.slot] = (o.a as Vector3).lerp(o.b, travel(o))
				o.t = EeMem.f(o.t + dt)
				if o.period <= o.t:
					o.t = 0.0 if o.reset else EeMem.f(o.t - o.period)


## Mode 4's progress at its time t: t x rate below the ramp, 1 - (period - t) x rate in the last ramp, eased in between.
static func travel(o: Dictionary) -> float:
	var t: float = o.t
	var r: float = o.ramp
	var period: float = o.period
	if t < r:
		return EeMem.f(t * o.rate)
	if period - r < t:
		return EeMem.f(1.0 - (period - t) * o.rate)
	if t < period * 0.5:
		return EeMem.f(t * o.rate - o.ease * 0.5 * (t - r) * (t - r))
	var u := EeMem.f(t - period * 0.5)
	return EeMem.f(o.ease * 0.5 * u * u + 0.5)


## The host's generators (the bout's or the flow's GameRng) in place of the object's own.
func share(shared: GameRng) -> void:
	rng = shared


## FUN_0016b710's slots: 3 at the meteor x 0.018, 2 along random segments (a new one whenever its progress is back at 0).
func meteor_slots(pos: Vector3, dt: float) -> void:
	slots[3] = pos * METEOR_SCALE
	var m := meteor
	if m.t <= 0.0:                      # libc rand's floats (FUN_00154d30), in this order
		var ax := rng.libc_float() * 10.0 + 25.0
		var ay := rng.libc_float() * 10.0 + 5.0
		var az := rng.libc_float() * 5.0 - 15.0
		var bx := -20.0 - rng.libc_float() * 10.0
		var by := rng.libc_float() * 10.0 - 15.0
		var bz := rng.libc_float() * 5.0 - 17.0
		m.a = Vector3(ax, ay, az)
		m.b = Vector3(bx, by, bz)
		m.rate = 1.0 / (rng.libc_float() * 4.0 + 6.0)
	slots[2] = (m.a as Vector3).lerp(m.b, m.t)
	m.t = float(m.t) + float(m.rate) * dt
	if m.t > 1.0:
		m.t = 0.0


func _mat(k: int, world: Dictionary) -> Variant:
	if k < 0 or k >= model_mats.size() or int(model_mats[k]) == 0 or not world.has(int(model_mats[k])):
		return null
	return world[int(model_mats[k])]


func _mat_pos(k: int, world: Dictionary) -> Variant:
	var t: Variant = _mat(k, world)
	return (t as Transform3D).origin if t != null else null
