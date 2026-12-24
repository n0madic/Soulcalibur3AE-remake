class_name CameraDirector
extends RefCounted
## The camera director's slot cameras (docs/05-rendering-audio-ui.md 3.2): the director (mode DAT_00445808) keeps 8 slots at
## 0x443a70 (A10; 0x340 bytes each, the type at +4 k, the object at +0x30 + 0x340 k, pointers at +0x1d70; FUN_00219a40 gives
## each type its vtable).  Each slot object drives one sub-camera of the views object 0x445820 (root +0xf8 + 4 k); the
## attract's showcase is type 6 (vtable 0x4b38d8, update FUN_0021c868) on sub-camera 3 and type 5 (0x4b38f0, FUN_0021b138)
## follows the fighters' midpoint on sub-camera 7; type 8 (0x4b38a8, FUN_0021bc68) is the round end's record camera on
## sub-camera 5.  The sub-cameras are AttentionCameras (vtable 0x4b18b0): their update
## FUN_001344d0 is the camera base FUN_00132b20 (`BoutCamera._base`).  Memory and addresses as in BoutCamera (A10 globals
## through SHIFT, the fighters at B03 P1 / P2), so a captured frame runs unchanged (tests/test_camera_director.gd).
##
## The showcase picks its sub-modes from the request DAT_005237b4 (-1: free; 5..8 the intros), in the free state at random
## (sc3_ai_rand(3) every 90 .. 249 frames, FUN_0021d068 draws the goals with FUN_00155298 / FUN_00154d30): `rand_int`,
## `rand_unit` and `rand_libc` are GameRng's ai_rand, mrg_float and libc_float on the host's generator (the bout's).
## Each showcase frame also draws or hides both fighters by their distance to the eye (`_fighters_drawn`).

const SHOWCASE_VIEW := 3
const RECORD_VIEW := 5
const FOLLOW_VIEW := 7
const SHOWCASE_TYPE := 6                 # the showcase slot's type (vtable 0x4b38d8)
const SHOWCASE_LIMIT := 0xb4            # FUN_0021c268: the first free shot's frames
const SLOTS := 0x443a70                 # A10: the director's slot table
const SLOT_STRIDE := 0x340
const SLOT_OBJ := 0x30
const REQUEST := 0x5237b4               # FUN_001a7a20: the showcase's requested sub-mode (-1 none)
const FIGHTER_TABLE := 0x41b310         # DAT_0041b310 / 314: the fighter objects
const VIEWS := 0x445820
const F_YAW := 0x43d4
const F_OBJ := 0xb94                    # the fighter's current matrix array (+0x74 slot 1's height, +0x174 slot 5's height)
const F_SIZE := 0x3b30
static var HIDE_NEAR := EeMem.f(0.9)     # 0x3f666666: a fighter this close to the eye (x, z) is not drawn
const VICTORY_PHASE := 5                 # the battle phase whose second fighter stays hidden
const NO_WEAPON_ID := 0x25               # Olcadan: his weapon word is kept in that phase

# FUN_0021c868's goal points and rates (A10 0x21c960 ..)
const LOOK_HEIGHT := 1.20000005         # 0x3f99999a
const INTRO_HEIGHT := 1.29999995        # 0x3fa66666
const FREE_RATE := 0.0329999998         # 0x3d072b02
const INTRO_RATE := 0.199999988         # 0x3e4ccccc
const SMOOTH := 0.0599999987            # 0x3d75c28f: the target follows its point
const EYE_CAP := 3.5999999              # 0x40666666: the pitch rises only while the eye is below
const SPIN := 0.000694444403            # 0x3a360b60: modes 6 .. 8 turn the yaw goal a frame
const STEP5 := 0.00641025649            # 0x3bd20d21 (1 / 156): mode 5's phase a frame
const RADIUS5 := 0.0431999937           # 0x3d30f27a
const KEEP5 := 0.994999945              # 0x3f7eb851
const LIFT5 := 0.00499999989            # 0x3ba3d70a
const YAW5 := 0.00195868942             # 0x3b005d5b
const DIST5 := 0.00224358984            # 0x3b130931
const PITCH5 := 7.12250694e-05          # 0x38955eab
# FUN_0021b138
const FOLLOW_GAP := 0.049999997
const FOLLOW_RATE := 0.199999988
const FOLLOW_PITCH := [0.00499999989, 0.125]
const FOLLOW_DIST := [0.049999997, 3.0]
const FOLLOW_FAR := 7.0
# FUN_0021bc68 / FUN_0021baf8
const EYE_FLOOR := 0.549999952          # 0x3f0ccccc: FUN_00134028's camera +0x68 (mode +100 = 2), every director caller's literal
const RECORD_TOP := 2.0                 # the target height's cap
const RECORD_FLOOR := 0.5               # the target's lowest height
const RECORD_PITCH_STEP := 0.00277777761  # 0x3b360b60: the pitch moves at most 1/360 turn a frame
const RECORD_PITCH_MIN := -0.0199999996  # 0xbca3d70a: the first pitch's floor
const F_OPPONENT := 0x22cc
const F_MOTION := 0x2320                 # (s16) +0x2320 / +0x2322

## A fresh AttentionCamera as the base reset FUN_00131f88 and the reset FUN_00134120 leave it [C] (camera_director2.json's sub-camera
## 5 at the victory camera's start, word for word but the vtable +0, the slot +0x130, the name +0x134 and the pointer +0x1cc): the
## floats, then the raw words (+0x68 0.3, +0x178 / +0x17c the pitch range, as the code writes them).  CAMERA_SIZE: the object's
## bytes (the views lie that far apart).
const CAMERA_HEAD := {0x4: 617.67999, 0x8: 1.0, 0x60: 3.0, 0x74: 1.0, 0x78: 1.0, 0x7c: 1.0, 0x8c: 1.0,
		0x174: 1.0, 0x18c: 1.0, 0x19c: 1.0, 0x1a8: 0.5, 0x1ac: 250.0, 0x1c0: 0.01, 0x1c4: 0.01}
const CAMERA_WORDS := {0x20: 1, 0x64: 1, 0x144: 1, 0x148: 1, 0x68: 0x3e999999, 0x178: 0xbe7fffbe, 0x17c: 0x3e7ffd60}   # +100 = 1: no eye floor
const CAMERA_SIZE := 0x2f0

var m: EeMem
var rng: GameRng                        # the draws' generator (a Callable does not keep its object alive)
var rand_int: Callable                  # sc3_ai_rand(n): 0 .. n - 1
var rand_unit: Callable                 # FUN_00155298: [0, 1) (23 bits)
var rand_libc: Callable                 # FUN_00154d30: (rand() & 0x7fff) / 32768
var show := Callable()                  # FUN_001e1c20 of the host's round (RoundFlow.show: fighter, on, weapon); else its words alone
var ground := Callable()                # (x, z) -> the stage's floor for the cameras' eye floor (BoutCamera.ground), else 0


func _init(mem: EeMem, rng: GameRng = null) -> void:
	m = mem
	self.rng = rng if rng != null else GameRng.seeded(0)
	rand_int = self.rng.ai_rand
	rand_unit = self.rng.mrg_float
	rand_libc = self.rng.libc_float


static func g(a10: int) -> int:
	return BoutCamera.g(a10)


## FUN_00131f88 + FUN_00134120: `cam` (CAMERA_SIZE bytes) as a fresh AttentionCamera.
static func fresh_camera(mem: EeMem, cam: int) -> void:
	for o in range(0, CAMERA_SIZE, 4):
		mem.w32(cam + o, 0)
	for o in CAMERA_HEAD:
		mem.wf(cam + o, CAMERA_HEAD[o])
	for o in CAMERA_WORDS:
		mem.w32(cam + o, CAMERA_WORDS[o])


## A stand-alone director in `mem` for the viewer: the views object with its root at `at` (0x320 bytes: its blend camera
## +0x120, CameraBlend), sub-camera 3 at `at` + 0x1000
## in the AttentionCamera state FUN_00134120 leaves (the values the attract's sub-camera 3 holds, camera_director1.json),
## the showcase slot (type 6, active) and the request.  Returns [director, slot object, camera].
static func setup(mem: EeMem, at: int, request: int, rng: GameRng = null) -> Array:
	CameraShake.ready(mem)
	for r in [[g(SLOTS), 0x1d90], [g(REQUEST) & ~0xf, 0x10], [at, 0x320], [at + 0x1000, 0x300]]:
		if not mem.has(r[0], r[1]):
			mem.alloc(r[0], r[1])
	var cam := at + 0x1000
	mem.w32(g(VIEWS) + 0x10, at)
	mem.w32(at + 0xf8 + 4 * SHOWCASE_VIEW, cam)
	fresh_camera(mem, cam)
	mem.w32(g(SLOTS) + 4 * SHOWCASE_VIEW, SHOWCASE_TYPE)
	var o := slot(SHOWCASE_VIEW)
	mem.w32(o + 0x10, 1)
	mem.w32(o + 0x2c, -1 if request < 0 else 0)
	set_request(mem, request)
	return [CameraDirector.new(mem, rng), o, cam]


## DAT_005237b4 (FUN_001a7a20 reads it): the showcase's requested sub-mode, -1 none; the attract director writes it
## (AttractDirector.REQUESTS).
static func set_request(mem: EeMem, value: int) -> void:
	if not mem.has(g(REQUEST), 4):
		mem.alloc(g(REQUEST) & ~0xf, 0x10)
	mem.w32(g(REQUEST), value)


static func f(x: float) -> float:
	return EeMem.f(x)


## The slot k's object.
static func slot(k: int) -> int:
	return g(SLOTS) + SLOT_STRIDE * k + SLOT_OBJ


## The views object's sub-camera k (root +0xf8 + 4 k).
func view(k: int) -> int:
	return m.u32(m.u32(g(VIEWS) + 0x10) + 0xf8 + 4 * k)


func _paused() -> bool:
	return m.has(g(BoutCamera.PAUSE), 4) and m.u32(g(BoutCamera.PAUSE)) != 0


func _body(fighter: int) -> Vector3:
	var b := fighter + BoutCamera.F_BODY
	return Vector3(m.f32(b), m.f32(b + 4), m.f32(b + 8))


func _yaw(fighter: int) -> float:
	return m.f32(fighter + F_YAW)


func _obj(fighter: int, o: int) -> float:
	return m.f32(m.u32(fighter + F_OBJ) + o)


## FUN_001a4a40: x - trunc(x), folded into [-0.5, 0.5] on its own side.
static func fold(x: float) -> float:
	var v := BoutCamera.frac(x)
	if x > 0.0:
		return f(v - 1.0) if v > 0.5 else v
	return f(v + 1.0) if v < -0.5 else v


## FUN_00100e58 / FUN_00100d88: exp(0.9 ln x) (the game's polynomial log and exp) [L: library precision].
static func _soft(x: float) -> float:
	return 0.0 if x == 0.0 else f(pow(x, 0.9))


## The attention camera's own update (FUN_001344d0 with no free control: FUN_00132b20) and its eye (FUN_00133090).
func camera_step(cam: int) -> void:
	var c := BoutCamera.new(m, cam)
	c.ground = ground
	c._base()
	c.eye()


# ---- type 6: the showcase (FUN_0021c868) ------------------------------------------------------------------------

func _sf(o: int, k: int) -> float:
	return m.f32(o + k)


func _sw(o: int, k: int, v: float) -> void:
	m.wf(o + k, v)


## FUN_0021c268 (director mode 7's start): the showcase `o` in its free sub-mode 0 with the counter 0 and the limit 180, its
## target at the origin (it glides to its point at SMOOTH a frame) and goals drawn around the camera's yaw: the pitch
## -0.0051 .. 0.1149, the yaw within 0.1 turn, the distance 4 .. 6 and the rate 0.005 .. 0.055 (FUN_00155298 twice, then
## FUN_00154d30 twice) [C code B03 0x21c268; C capture camera_director2.json: both bouts' phase 1 and phase 2 frame 0].
func showcase_init(o: int) -> void:
	var cam := view(SHOWCASE_VIEW)
	for k in [0x30, 0x34, 0x38]:
		_sw(o, k, 0.0)
	_sw(o, 0x18, f(f(rand_unit.call() * 0.119999997) - 0.00509999972))
	var yaw := f(m.f32(cam + 0x44) - 0.0999999940)
	_sw(o, 0x1c, f(yaw + f(rand_unit.call() * 0.199999988)))
	var r: float = rand_libc.call()
	_sw(o, 0x20, f(f(r + r) + 4.0))
	var r2: float = rand_libc.call()
	m.w32(o + 0x28, SHOWCASE_LIMIT)
	m.w32(o, 0)
	m.w32(o + 0x2c, 0)
	_sw(o, 0x24, f(f(r2 * 0.049999997) + 0.00499999989))


## FUN_0021d068: the free mode's goals at random around the camera's yaw.
func _free_goals(o: int) -> void:
	var cam := view(SHOWCASE_VIEW)
	_sw(o, 0x18, f(f(rand_unit.call() * 0.119999997) - 0.00509999972))
	var yaw := f(m.f32(cam + 0x44) + rand_unit.call())
	_sw(o, 0x1c, BoutCamera.frac(yaw))
	var r: float = rand_libc.call()
	_sw(o, 0x24, 1.0)
	_sw(o, 0x20, f(f(r + r) + 5.0))
	m.w32(o, 0)
	m.w32(o + 0x28, int(rand_int.call(160)) + 0x5a)


## FUN_0021d148: enter sub-mode `mode` (0 .. 2 free around the midpoint / P1 / P2, 3 / 4 the fighters' close-ups,
## 5 the arena sweep, 6 .. 8 the slow turns; -1 leaves an intro mode for a random free one).
func set_mode(o: int, mode: int) -> void:
	var p1 := BoutCamera.P1
	var p2 := BoutCamera.P2
	match mode:
		3, 4:
			var fi := p1 if mode == 3 else p2
			var b := _body(fi)
			m.w32(o + 0x2c, mode)
			_sw(o, 0x34, INTRO_HEIGHT)
			_sw(o, 0x30, b.x)
			_sw(o, 0x18, -0.0138888881)
			_sw(o, 0x38, b.z)
			var third := 0.333333313
			_sw(o, 0x1c, fold(f(_yaw(fi) - third) if mode == 3 else f(_yaw(fi) + third)))
			_sw(o, 0x20, 2.5)
			_sw(o, 0x24, 1.0)
			m.w32(o + 0x28, 0x3c)
			m.w32(o, 0)
		5:
			var a := m.f32(g(0x419dd8))
			_sw(o, 0x18, -0.00555555522)
			_sw(o, 0x20, 2.0)
			_sw(o, 0x24, 1.0)
			_sw(o, 0x1c, f(0.277777761 - a))
			var sc := _sincos(a)
			var b := _body(p1)
			_sw(o, 0x30, f(b.x - sc.y))
			_sw(o, 0x38, f(b.z - sc.x))
			m.w32(o + 0x2c, mode)
			m.w32(o, 0)
			_sw(o, 0x34, f(_obj(p1, 0x174) - 0.049999997))
		6:
			_sw(o, 0x18, 0.0694444403)
			m.w32(o + 0x2c, mode)
			_sw(o, 0x1c, fold(f(_yaw(p2) - 0.25)))
			_sw(o, 0x20, 2.5)
			_sw(o, 0x24, 1.0)
		7, 8:
			_sw(o, 0x18, 0.0694444403)
			m.w32(o + 0x2c, mode)
			_sw(o, 0x1c, fold(f(_yaw(p1) + 0.25)))
			_sw(o, 0x20, 3.5)
			_sw(o, 0x24, 0.0199999996)
		-1:
			if m.s32(o + 0x2c) > 4:
				m.w32(o + 0x2c, int(rand_int.call(3)))
				_free_goals(o)
		_:
			m.w32(o + 0x2c, mode)
			_free_goals(o)


## FUN_00100ae0: (sin, cos) of an angle in turns (written to its first / second pointer) [L: order].
static func _sincos(a: float) -> Vector2:
	return Vector2(BoutCamera.sin_t(a), BoutCamera.sin_t(f(a + 0.25)))


## FUN_0021c868: one frame of the showcase slot `o` on sub-camera 3.
func showcase(o: int) -> void:
	if m.u32(o + 0x10) == 0 or _paused():
		return
	var cam := view(SHOWCASE_VIEW)
	var want := m.s32(g(REQUEST)) if m.has(g(REQUEST), 4) else -1
	var mode := m.s32(o + 0x2c)
	if mode < 5:
		var n := m.s32(o) + 1
		m.w32(o, n)
		if m.s32(o + 0x28) < n:
			m.w32(o, 0)
			want = int(rand_int.call(3))
			mode = m.s32(o + 0x2c)
	if mode != want:
		set_mode(o, want)
		mode = m.s32(o + 0x2c)
	if mode < 0 or mode >= 9:
		return                                  # the game reads an unset point here [L: never reached]
	var p1 := _body(BoutCamera.P1)
	var p2 := _body(BoutCamera.P2)
	var point := Vector3.ZERO
	match mode:
		0:
			point = Vector3(f(f(p1.x + p2.x) * 0.5), LOOK_HEIGHT, f(f(p1.z + p2.z) * 0.5))
			_sw(o, 0x24, FREE_RATE)
		1, 2:
			var b := p1 if mode == 1 else p2
			point = Vector3(b.x, LOOK_HEIGHT, b.z)
			_sw(o, 0x24, FREE_RATE)
		3, 4:
			var fi := BoutCamera.P1 if mode == 3 else BoutCamera.P2
			var b := p1 if mode == 3 else p2
			var t := f(float(2 * (0x3c - m.s32(o))) / 360.0)
			_sw(o, 0x20, 2.0)
			_sw(o, 0x18, -0.0138888881)
			point = Vector3(b.x, INTRO_HEIGHT, b.z)
			_sw(o, 0x1c, fold(f(_yaw(fi) - t) if mode == 3 else f(_yaw(fi) + t)))
			_sw(o, 0x24, INTRO_RATE)
		5:
			point = _sweep(o)
		6, 7, 8:
			_sw(o, 0x1c, f(_sf(o, 0x1c) + SPIN))
			if mode == 6:
				point = Vector3(p2.x, LOOK_HEIGHT, p2.z)
			elif mode == 7:
				point = Vector3(p1.x, LOOK_HEIGHT, p1.z)
			else:
				point = Vector3(p1.x, _obj(BoutCamera.P1, 0x74), p1.z)
	for i in 3:
		var s := _sf(o, 0x30 + 4 * i)
		_sw(o, 0x30 + 4 * i, f(s + f(f(point[i] - s) * SMOOTH)))
	for i in 3:
		m.wf(cam + 0x50 + 4 * i, _sf(o, 0x30 + 4 * i))   # vtable +0x8c (FUN_00133a58): the target
	var rate := _sf(o, 0x24)
	var dp := f(f(_sf(o, 0x18) - m.f32(cam + 0x40)) * rate)
	if not (m.f32(cam + 0x14) > EYE_CAP) or not (dp > 0.0):
		m.wf(cam + 0x40, f(m.f32(cam + 0x40) + dp))
	m.wf(cam + 0x44, f(m.f32(cam + 0x44) + f(f(_sf(o, 0x1c) - m.f32(cam + 0x44)) * rate)))
	m.wf(cam + 0x60, f(m.f32(cam + 0x60) + f(f(_sf(o, 0x20) - m.f32(cam + 0x60)) * rate)))
	_fighters_drawn()


## The end of FUN_0021c868: both fighters drawn or hidden (FUN_001e1c28) by the distance of their body point to the blended eye
## (the views' root +0x10, x and z), and in the battle phase 5 the second one hidden [C code; C camera_director3.json /
## camera_director4.json].
func _fighters_drawn() -> void:
	var root := m.u32(g(VIEWS) + 0x10)
	var ex := m.f32(root + 0x10)
	var ez := m.f32(root + 0x18)
	var victory := m.has(MotionVM.g(MotionVM.G_PHASE), 4) and m.s32(MotionVM.g(MotionVM.G_PHASE)) == VICTORY_PHASE
	for k in 2:
		var fi: int = [BoutCamera.P1, BoutCamera.P2][k]
		var b := _body(fi)
		var dx := f(ex - b.x)
		var dz := f(ez - b.z)
		var on := not (f(sqrt(f(f(dx * dx) + f(dz * dz)))) < HIDE_NEAR) and not (victory and k == 1)
		var weapon := -1
		if on and victory and m.s16(fi + F_MOTION) == NO_WEAPON_ID:
			weapon = m.s32(fi + RoundFlow.F_WEAPON_SHOWN)
		if show.is_valid():
			show.call(fi, on, weapon)
		else:
			RoundFlow.draw_words(m, fi, on, weapon)


## Mode 5 (A10 0x21cb80): the target swings over the arena on a sine ramp while the goals drift.
func _sweep(o: int) -> Vector3:
	var sc := _sincos(m.f32(g(0x419dd8)))
	var n := m.s32(o) + 1
	m.w32(o, n)
	var ph := f(f(f(float(n) * STEP5) * 0.75) - 0.25)
	var w := 0.0
	if ph < 0.25:
		ph = f(f(BoutCamera.sin_t(ph) + 1.0) * 0.5)
		w = 1.0
	else:
		ph = BoutCamera.sin_t(ph)
		w = _soft(ph)
	ph = _soft(ph)
	var x := f(_sf(o, 0x30) + f(f(sc.y * RADIUS5) * ph))
	var z := f(_sf(o, 0x38) + f(f(sc.x * RADIUS5) * ph))
	_sw(o, 0x30, x)
	_sw(o, 0x38, z)
	_sw(o, 0x1c, f(_sf(o, 0x1c) - f(w * YAW5)))
	_sw(o, 0x18, f(_sf(o, 0x18) + f(w * PITCH5)))
	_sw(o, 0x20, f(_sf(o, 0x20) - f(w * DIST5)))
	var y := f(f(_sf(o, 0x34) * KEEP5) + f(f(_obj(BoutCamera.P2, 0x174) - 0.099999994) * LIFT5))
	_sw(o, 0x34, y)
	return Vector3(x, y, z)


# ---- type 5: the follow camera (FUN_0021b138) ------------------------------------------------------------------

## FUN_0021b138: slot `o` eases toward the fighters' midpoint and aims sub-camera 7 there.
func follow(o: int) -> void:
	if m.u32(o + 0x10) == 0:
		return
	var cam := view(FOLLOW_VIEW)
	var p1 := _body(BoutCamera.P1)
	var p2 := _body(BoutCamera.P2)
	for i in 3:
		var d := f(f(f(p1[i] + p2[i]) * 0.5) - _sf(o, 0x20 + 4 * i))
		if absf(d) > FOLLOW_GAP:
			_sw(o, 0x20 + 4 * i, f(_sf(o, 0x20 + 4 * i) + f(d * FOLLOW_RATE)))
	if m.u32(o + 0x18) != 0:
		m.wf(cam + 0x40, clampf(m.f32(cam + 0x40), FOLLOW_PITCH[0], FOLLOW_PITCH[1]))
		_sw(o, 0x24, clampf(_sf(o, 0x24), FOLLOW_DIST[0], FOLLOW_DIST[1]))
	var t := g(FIGHTER_TABLE)
	if m.has(t, 8) and m.u32(t) != 0 and m.u32(t + 4) != 0 and m.u32(o + 0x1c) != 0:
		var lo := f(f(m.f32(m.u32(t) + F_SIZE) * 0.5) + 1.5)
		var dist := m.f32(cam + 0x60)
		m.wf(cam + 0x1a8, minf(lo, dist))
		m.wf(cam + 0x1ac, maxf(dist, FOLLOW_FAR))
	for i in 3:
		m.wf(cam + 0x50 + 4 * i, _sf(o, 0x20 + 4 * i))


# ---- type 8: the record-driven fighter camera (FUN_0021bc68, mode 10) --------------------------------------------

## FUN_0021bac0: the opponent's scale over the fighter's, less 0.05, at most 0.2.
func _scale_lift(fi: int) -> float:
	var opp := m.u32(fi + F_OPPONENT)
	var d := f(f(m.f32(opp + BoutCamera.F_SCALE) - m.f32(fi + BoutCamera.F_SCALE)) - FOLLOW_GAP)
	return minf(d, 0.199999988)


## The record's matrix slot of the fighter's current array (+0xb90 picks one of three) and the array's slot-1 height.
func _record_point(fi: int, rec: int) -> Array:
	var arr := fi + BoutCamera.F_ARRAYS + 0x4000 * m.s32(fi + 0xb90)
	var at := arr + 0x40 * m.s32(rec)
	return [Vector3(m.f32(at + 0x30), m.f32(at + 0x34), m.f32(at + 0x38)), m.f32(arr + 0x74)]


## FUN_0021baf8: the first frame puts sub-camera 5 at the record's start (distance +0x14, height add +0x1c, yaw offset
## +0x24 mirrored for side 2, pitch max(+0x2c, -0.02)) around the record's matrix slot and marks the slot active.
func _record_start(o: int) -> void:
	var fi := m.u32(o + 0x1c)
	var rec := m.u32(o + 0x18)
	var cam := view(RECORD_VIEW)
	var pitch := maxf(m.f32(rec + 0x2c), RECORD_PITCH_MIN)
	var yaw_off := m.f32(rec + 0x24)
	if m.u8(fi + BoutCamera.F_SIDE) != 0:
		yaw_off = -yaw_off
	m.wf(cam + 0x60, m.f32(rec + 0x14))
	var pt: Array = _record_point(fi, rec)
	var p: Vector3 = pt[0]
	m.wf(cam + 0x50, p.x)
	m.wf(cam + 0x54, f(f(maxf(float(pt[1]), p.y) + _scale_lift(fi)) + m.f32(rec + 0x1c)))
	m.wf(cam + 0x58, p.z)
	m.wf(cam + 0x44, BoutCamera._wrap_half(f(m.f32(fi + F_YAW) + yaw_off)))
	m.wf(cam + 0x40, pitch)
	m.w32(o + 0x10, 1)


## FUN_00131bd0(x, rate, limit, 0): x rate clamped to [-limit, limit].
static func _step(x: float, rate: float, limit: float) -> float:
	return clampf(f(x * rate), -limit, limit)


## FUN_0021bc68: one frame of slot `o` (+0x18 the camera record, +0x1c the fighter, +0x20 an id) on sub-camera 5: the target
## eases (rate +4) toward the record's matrix slot (+0) of the fighter, its height the higher of that slot and slot 1 plus
## the scale lift and +0x20, at most 2 and at least 0.5; the yaw toward the fighter's facing (rate +0xc), the pitch toward
## +0x30 (rate +0x10, at most 1/360 turn a frame), the distance toward +0x18 (rate +8).
func record_step(o: int) -> void:
	if m.u32(o) == 0:
		_record_start(o)
	if m.u32(o + 0x10) == 0:
		return
	if not _paused():
		m.w32(o, m.u32(o) + 1)
	var cam := view(RECORD_VIEW)
	m.w32(cam + 100, 2)                                 # FUN_00134040
	m.wf(cam + 0x68, EYE_FLOOR)                  # FUN_00134028
	var fi := m.u32(o + 0x1c)
	var rec := m.u32(o + 0x18)
	var pt: Array = _record_point(fi, rec)
	var p: Vector3 = pt[0]
	var lift := _scale_lift(fi)
	var top := minf(RECORD_TOP, f(f(maxf(float(pt[1]), p.y) + lift) + m.f32(rec + 0x20)))
	var turn := 0.0                                     # +-0 by side and state (the sign of a zero only) [C]
	var special := m.s16(fi + F_MOTION) == 6 and m.u16(g(0x419d1e)) == 0x1b and m.u32(fi + 0x39d8) != 0
	if special:
		turn = 0.00799999945                            # 0x3c03126e
	var yaw_rate := m.f32(rec + 0xc)
	var d := BoutCamera._wrap_half(f(f(m.f32(fi + F_YAW) + turn) - m.f32(cam + 0x44)))
	var lim := maxf(RECORD_TOP, f(f(yaw_rate * 0.0199999996) * RECORD_PITCH_STEP))
	m.wf(cam + 0x44, f(m.f32(cam + 0x44) + _step(d, yaw_rate, lim)))
	var pitch_goal := m.f32(rec + 0x30)
	if special:
		pitch_goal = f(pitch_goal + 0.0417649969)       # 0x3d2b11c6
	var dp := BoutCamera._wrap_half(f(pitch_goal - m.f32(cam + 0x40)))
	m.wf(cam + 0x40, f(m.f32(cam + 0x40) + _step(dp, m.f32(rec + 0x10), RECORD_PITCH_STEP)))
	m.wf(cam + 0x60, f(m.f32(cam + 0x60) + f(f(m.f32(rec + 0x18) - m.f32(cam + 0x60)) * m.f32(rec + 8))))
	var rate := m.f32(rec + 4)
	m.wf(cam + 0x50, f(m.f32(cam + 0x50) + f(f(p.x - m.f32(cam + 0x50)) * rate)))
	m.wf(cam + 0x54, f(m.f32(cam + 0x54) + f(f(top - m.f32(cam + 0x54)) * rate)))
	m.wf(cam + 0x58, f(m.f32(cam + 0x58) + f(f(p.z - m.f32(cam + 0x58)) * rate)))
	m.wf(cam + 0x54, maxf(m.f32(cam + 0x54), RECORD_FLOOR))

