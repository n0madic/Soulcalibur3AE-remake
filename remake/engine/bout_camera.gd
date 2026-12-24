class_name BoutCamera
extends RefCounted
## The bout camera: a port of the `GameCamera` (A10 vtable 0x4b3dc8; init FUN_00228cf8, update FUN_002291d8, then the camera
## base FUN_00132b20, the eye FUN_00133090 and the matrix FUN_00132138; docs/05-rendering-audio-ui.md 3 "Bout camera").
## The camera object lives in EE-style memory (`m`, A10 field offsets) with the fighters at the VM's addresses (B03 P1 / P2) and
## the globals at A10 addresses through `SHIFT` (B03 = A10 - 0x600), so a captured state runs unchanged (tests/test_bout_camera.gd).
## The camera orbits a target (+0x50..+0x58) at a distance (+0x60) with pitch / yaw / roll (+0x40..+0x48, turns); the base
## smooths them into +0x100..+0x128 at the rates +0x78 / +0x7c (1 for this camera) and places the eye on the sphere.

const SHIFT := -0x600
const P1 := 0x3dd380                    # B03 fighter objects (A10 0x3dd980 / 0x3fbb00)
const P2 := 0x3fb500
const STEP := 0x399570                  # DAT_00399570: the frames counted since the last update (1, 2 when it lags)
const PAUSE := 0x419d74                 # the pause controller 0x419d54 +0x20 (FUN_001997d0)
const COUNT_16 := 0x3995a0              # u32: every 16th VSync counted (Bout.tick_counters); while its low byte is 0 (16 frames of 4096) the
                                        # follow rates rise as if something moved
const PAL := 0x399562                   # (char) the 50 Hz flag: other smoothing rates
const ORDER_MODE := 0x419d28
const RING_READY := 0x425b59            # FUN_001bca48: the stage collision is loaded
const RING_LEVEL := 0x425d98            # s32[side]: the ring-edge level under each fighter (stage_push.gd)
const RULE_FAR1 := 71                   # FUN_002291d8's zoom-out: battle rules 71 / 79 on either side (BattleRules; the port read
const RULE_FAR2 := 79                   # their words 0x4660f0 / 0x46627c, 0x466110 / 0x46629c as cabinet input bits before 2026-11-22)
const VIEWS_ROOT := 0x445830            # DAT_00445830: the camera root (its eye +0x10 / +0x18 orders the fighters)
const SPECIAL := 0x5239f0               # FUN_001d5d48: u32[side]
const F_SIDE := 0x22c0
const F_CAM_POINT := 0x3d70             # the fighter's camera point (followed at the rates +0x2e0 / +0x2e4)
const F_BODY := 0x4450
const F_HEIGHT := 0x4378
const F_SCALE := 0x1544
const F_ARRAYS := 0x54d0                # the matrix arrays (+0xb90 picks one; slot 1's y at +0x74)
const PROJECTION := 617.67999          # 0x441a6b85: the vtable +0x18 setter's value (camera +4)
const SCREEN_HALF := 224.0
## The render context's y factor +0xe34 (1.0266667, = +0xe30's 1.1 x the 14 / 15 of 448 lines shown at 4:3): FUN_001079d8 (A10)
## builds the projection and the cull planes from the camera's distance over (448 / +0xe34) / 2, so the y focal is the distance x
## this (634.15 for 617.68; every save state's projection, docs/05 3.1); the same pair as GsDepth.CONTEXT_ASPECT (+0x388 / +0x38c).
const Y_FACTOR := 1.02666652
const GS_PIXEL_SHIFT := Vector2(0.5, 0.5)   # set_gs_fov: the GS's pixel points against Godot's pixel centres, in game pixels
const VIEW_0 := 0xf8                    # the root's pointer to view 0, the bout's GameCamera
const KIND_SIDE := 6                    # +0x20 = 6: the "side" variant (+0x278 = 1 / 2)
const EYE_RISE := 0.049999997           # FUN_00132b20's eye modes other than 1 / 2: the eye's height eases up by 0.05 a frame
const EYE_CLEARANCE := 0.29999998       # FUN_00133090's height over the floor

var m: EeMem
var cam: int                            # the camera object's address in `m`
var ground := Callable()                # (x, z, the query's mode := 1) -> the stage's floor (FUN_001c28b0) for the eye modes other than 1 / 2
										# and the StareCamera's eye (mode 0); without it 0


func _init(mem: EeMem, at: int) -> void:
	m = mem
	cam = at


static func g(a10: int) -> int:
	return a10 + SHIFT


func r(o: int) -> float:
	return m.f32(cam + o)


func w(o: int, v: float) -> void:
	m.wf(cam + o, v)


func _gf(a10: int) -> float:
	return m.f32(g(a10)) if m.has(g(a10), 4) else 0.0


func _gb(a10: int) -> int:
	return m.u8(g(a10)) if m.has(g(a10), 1) else 0


func _ff(f: int, o: int) -> float:
	return m.f32(f + o)


static func sin_t(x: float) -> float:
	return EeMem.f(sin(x * TAU))


static func atan_t(y: float, x: float) -> float:
	return EeMem.f(atan2(y, x) / TAU)


## FUN_0022caf0 / FUN_00131a98: x - trunc(x).
static func frac(x: float) -> float:
	return EeMem.f(x - float(int(x)))


## FUN_00131f08: an angle difference wrapped into (-0.5, 0.5].
static func wrap_turn(x: float) -> float:
	var v := frac(x)
	if x > 0.0:
		return v - 1.0 if v > 0.5 else v
	return v + 1.0 if v < -0.5 else v


func _rule(id: int) -> bool:
	return BattleRules.on_mem(m, 0, id) or BattleRules.on_mem(m, 1, id)


## FUN_00131f88 + FUN_00228cf8: the GameCamera's initial state (the director then snaps it, +0x228 = 1).
func reset() -> void:
	for o in range(0x10, 0x300, 4):
		m.w32(cam + o, 0)
	w(0x1a8, 3.0)                       # the distance range
	w(0x1ac, 250.0)
	w(0x178, -0.24999902)               # the pitch range (0xbe7fffbe / 0x3e7ffd60)
	w(0x17c, 0.24998999)
	w(0x54, 0.97999996)                 # the target height goal
	w(0x60, 10.0)
	for o in [0x74, 0x78, 0x7c]:
		w(o, 1.0)
	w(4, PROJECTION)
	w(8, 1.0)
	w(0x44, _ff(P1, 0x43d4) - 0.25)     # yaw: P1's facing - 1/4
	w(0x40, 0.00124999997)
	w(0x48, 0.0)
	w(0x1d0, r(0x40))
	w(0x1d4, r(0x44))
	w(0x1d8, r(0x48))
	w(0x23c, 0.00277777761)
	w(0x1e8, 0.375)
	w(0x1e0, 0.375)
	w(0x1e4, 0.375)
	w(0x1f8, 0.02)
	w(0x1f0, 0.02)
	w(0x1f4, 0.02)
	w(0x280, 0.79999995)
	m.w32(cam + 0x278, 0)               # FUN_00228fa0(-1): no side, +0x27c the previous
	w(0x284, 0.79999995)                # FUN_00228fd8
	w(0x2e4, 1.0)
	w(0x2e0, 1.0)
	m.w32(cam + 0x2e8, P1)
	m.w32(cam + 0x2ec, P2)
	m.w32(cam + 0x228, 1)
	m.w32(cam + 0x22c, 1)


## The camera between the bouts: every scene's start resets the director (FUN_0021fab8), and until the scene sets a camera of
## its own the GameCamera, alone at weight 1, goes on framing the blocks the last bout left [C capture: four titles' dark frames,
## docs/03 2.4 "The logos and the title"].  -> {points: the fighters' bodies, poses: its first `frames` frames with P1 / P2 as
## the left one (`left_first` tells which)}.  It ends the bout's use of `mem`; `at`: 0x300 bytes for the camera; `floor_from`: the
## frame from which the new scene's collision table is loaded: only then the fighters' ring-edge levels, which no scene clears,
## pitch the camera up [C capture title_ring2.json].
static func park(mem: EeMem, at: int, frames: int, floor_from: int) -> Dictionary:
	var out := {points = [], poses = [[], []]}
	for f: int in [P1, P2]:
		out.points.append(Vector3(mem.f32(f + F_BODY), mem.f32(f + F_BODY + 4), mem.f32(f + F_BODY + 8)))
		# the inits of the scenes RANKING, NAMCO and TITLE run the match reset FUN_0019a4d8: of what the camera reads it clears
		# the status flags (FUN_001d6800), the matrix array's index (sc3_fighter_init_round), the pause, the battle phase
		# (which takes the order back) and the battle rules' slots
		for i in MotionVM.FLAGS:
			mem.w8(f + MotionVM.F_FLAGS + i, 0)
		if mem.has(f + 0xb90, 4):
			mem.w32(f + 0xb90, 0)
	for a10: int in [PAUSE, ORDER_MODE, BattleRules.SLOT_MASKS]:
		if mem.has(g(a10), 4):
			mem.w32(g(a10), 0)
	for left in 2:
		var c := BoutCamera.new(mem, at)
		c.reset()
		mem.w32(at + 0x230, 1 if left else -1)
		for i in frames:
			if mem.has(g(RING_READY), 1):
				mem.w8(g(RING_READY), 1 if i >= floor_from else 0)
			c.update()
			out.poses[left].append(c.transform())
	return out


## FUN_00229090's test: P1 (at `a`, P2 at `b`) is the left one seen from `eye`.
static func left_first(a: Vector3, b: Vector3, eye: Vector3) -> bool:
	return not ((a.x - b.x) * (eye.z - b.z) - (a.z - b.z) * (eye.x - b.x) > 0.0)


## FUN_00229090: which fighter is +0x2e8: the left one seen from the camera root's eye for the bout's own GameCamera, for another
## kind (the K.O. replay's still camera) the one the bout's, view 0, has there [C capture: camera_replay1.json, the order turns with
## view 0's five times in one replay].  Regression: the still camera kept P1 on the left, and stood on the other side of the
## fighters for half the replay.
func _order() -> void:
	if m.s32(cam + 0x298) != 0:
		m.w32(cam + 0x298, 0)
		return
	var left := true
	var root := m.u32(g(VIEWS_ROOT)) if m.has(g(VIEWS_ROOT), 4) else 0
	if m.s32(cam + 0x20) != 0:
		var first := m.u32(root + VIEW_0) if root != 0 and m.has(root + VIEW_0, 4) else 0
		if first != 0:
			left = m.s8(m.u32(first + 0x2e8) + F_SIDE) == 0
	else:
		var ex := m.f32(root + 0x10) if root != 0 and m.has(root + 0x10, 12) else r(0x10)
		var ez := m.f32(root + 0x18) if root != 0 and m.has(root + 0x18, 4) else r(0x18)
		left = left_first(Vector3(_ff(P1, F_BODY), 0, _ff(P1, F_BODY + 8)), Vector3(_ff(P2, F_BODY), 0, _ff(P2, F_BODY + 8)),
				Vector3(ex, 0, ez))
	if left:
		m.w32(cam + 0x2e8, P1)
		m.w32(cam + 0x2ec, P2)
	else:
		m.w32(cam + 0x2e8, P2)
		m.w32(cam + 0x2ec, P1)


## FUN_0022c8e0 / FUN_0022c940: the lowest / highest of slots 1 .. 22's y in the current matrix array, -/+ 0.1.
func _extent(f: int) -> void:
	var a := f + F_ARRAYS + m.s32(f + 0xb90) * 0x4000
	var lo := m.f32(a + 0x74)
	var hi := lo
	for k in 21:
		var y := m.f32(a + 0xb4 + 0x40 * k)
		lo = minf(lo, y)
		hi = maxf(hi, y)
	m.wf(f + 0x3dcc, EeMem.f(lo - 0.099999994))
	m.wf(f + 0x3dd0, EeMem.f(hi + 0.099999994))


## FUN_002291d8 then FUN_00132b20(cam, 0): one frame.
func update() -> void:
	var step := _gf(STEP) if m.has(g(STEP), 4) else 1.0
	var snap := m.s32(cam + 0x228) != 0
	var paused := false
	if m.has(g(PAUSE), 4) and m.s32(g(PAUSE)) != 0:
		paused = not snap
	m.w32(cam + 100, 2)                 # FUN_00134040: the eye stays above +0x68
	w(0x68, 0.29999998)
	var f1: int
	var f2: int
	if not snap:
		f1 = m.u32(cam + 0x2e8)
		f2 = m.u32(cam + 0x2ec)
		var moving := _gb(COUNT_16) == 0
		for f in [f1, f2]:
			if _ff(f, 0x4390) > 0.0001 or _ff(f, 0x4394) > 0.0001:
				moving = true
		if _special(f1) or _special(f2):
			for f in [f1, f2]:
				if _ff(f, 0x4490) > 0.0001 or _ff(f, 0x4498) > 0.0001:
					moving = true
		if _rule(RULE_FAR1):
			moving = true
		var guard := not (m.s16(f1 + 0x412) == -1 and m.s16(f2 + 0x412) == -1)
		var b3 := m.u8(f1 + 0x2373) != 0 and (m.u16(f1 + 0x2574) - 6) & 0xffff < 2
		var b4 := m.u8(f2 + 0x2373) != 0 and (m.u16(f2 + 0x2574) - 6) & 0xffff < 2
		if (m.u16(f2 + 10) != 0 and not b4) or (m.u16(f1 + 10) != 0 and not b3) or guard or moving:
			w(0x2e0, minf(EeMem.f(r(0x2e0) + 0.099999994), 1.0))
			w(0x2e4, minf(EeMem.f(r(0x2e4) + 0.099999994), 1.0))
		else:
			w(0x2e0, maxf(EeMem.f(r(0x2e0) - 0.0765), 0.0))
			w(0x2e4, maxf(EeMem.f(r(0x2e4) - 0.0765), 0.0))
	else:
		w(0x234, 0.0)
		for o in [0x74, 0x78, 0x7c]:
			w(o, 1.0)
	if m.s32(g(ORDER_MODE)) == 2 and not snap and m.u8(P1 + 0x238c) == 0 and m.u8(P2 + 0x238c) == 0:
		m.w32(cam + 0x230, 0)
	var order := m.s32(cam + 0x230)
	if order == 0:
		_order()
	elif order == -1:
		m.w32(cam + 0x2e8, P1)
		m.w32(cam + 0x2ec, P2)
	else:
		m.w32(cam + 0x2e8, P2)
		m.w32(cam + 0x2ec, P1)
	f1 = m.u32(cam + 0x2e8)
	f2 = m.u32(cam + 0x2ec)
	# the two followed points
	if m.s32(cam + 0x244) == 0:
		if not snap:
			var k1 := r(0x2e0)
			var k2 := r(0x2e4)
			for i in 3:
				w(0x2c0 + 4 * i, r(0x2c0 + 4 * i) + (_ff(f1, F_CAM_POINT + 4 * i) - r(0x2c0 + 4 * i)) * k1)
				w(0x2d0 + 4 * i, r(0x2d0 + 4 * i) + (_ff(f2, F_CAM_POINT + 4 * i) - r(0x2d0 + 4 * i)) * k2)
		else:
			for i in 3:
				w(0x2c0 + 4 * i, _ff(f1, F_BODY + 4 * i))
				w(0x2d0 + 4 * i, _ff(f2, F_BODY + 4 * i))
	else:
		for i in 3:
			w(0x2c0 + 4 * i, r(0x200 + 4 * i))
			w(0x2d0 + 4 * i, r(0x210 + 4 * i))
	w(0x280, r(0x284))
	var x1 := r(0x2c0)
	var z1 := r(0x2c8)
	var dx := EeMem.f(r(0x2d0) - x1)
	var dz := EeMem.f(r(0x2d8) - z1)
	var kk := EeMem.f(r(0x284) * 0.5 * 0.5 + 0.5)
	var mx := EeMem.f(x1 + dx * 0.5)
	var mz := EeMem.f(z1 + dz * 0.5)
	var off := 0.0
	if m.s32(cam + 0x20) == KIND_SIDE:
		var side := m.s32(cam + 0x278)
		var near := -1
		if side == 1:
			near = 0 if f1 == P1 else 1
		elif side == 2:
			near = 1 if f2 != P1 else 0
		if near == 0:
			mx = EeMem.f(x1 + dx * kk)
			mz = EeMem.f(z1 + dz * kk)
			off = EeMem.f(r(0x280) * -0.125)
		elif near == 1:
			mx = EeMem.f(x1 + dx * (1.0 - kk))
			mz = EeMem.f(z1 + dz * (1.0 - kk))
			off = EeMem.f(r(0x280) * 0.125)
	# the target x / z: eased in at a rate that grows while it lags
	if not paused:
		if absf(r(0x50) - mx) < 0.03:
			w(0x1e0, maxf(EeMem.f(r(0x1e0) - step * 0.06), 0.0))
		else:
			w(0x1e0, minf(EeMem.f(r(0x1e0) + step * 0.02), 0.375))
		if absf(r(0x58) - mz) < 0.03:
			w(0x1e8, maxf(EeMem.f(r(0x1e8) - step * 0.06), 0.0))
		else:
			w(0x1e8, minf(EeMem.f(r(0x1e8) + step * 0.02), 0.375))
		if not snap:
			w(0x50, r(0x50) + (mx - r(0x50)) * r(0x1e0))
			w(0x58, r(0x58) + (mz - r(0x58)) * r(0x1e8))
		else:
			w(0x50, mx)
			w(0x58, mz)
	# the distance goal from the fighters' gap and heights
	var d := EeMem.f(sqrt(dx * dx + dz * dz))
	var dd := d
	if d < 7.0:
		var s := sin_t(EeMem.f(0.25 - d * 0.035714284))
		w(0x26c, s)
		dd = EeMem.f(d + s)
	var goal := maxf(EeMem.f(maxf(_ff(P1, F_SCALE), _ff(P2, F_SCALE)) * 3.1999998), EeMem.f(dd * 0.375 * 3.4874098))
	var y1 := r(0x2c4)
	var y2 := r(0x2d4)
	var hd := EeMem.f(absf(maxf(y1, 1.1999999) - maxf(y2, 1.1999999)) - 0.35999998)
	hd = minf(EeMem.f(maxf(hd, 0.0) * 1.5), 3.7649999)
	var q := EeMem.f(d - 2.0)
	var rate := maxf(EeMem.f(1.0 / (q * q * q * q) * step), 0.0)
	var dh := EeMem.f(hd - r(0x234))
	if dh > 0.0:
		dh = EeMem.f(dh * minf(rate, 1.0))
	if not snap:
		w(0x234, r(0x234) + dh * (0.046875 if dh < 0.0 else 0.415) * step)
	else:
		w(0x234, hd)
	var fh1 := _ff(f1, F_HEIGHT)
	var fh2 := _ff(f2, F_HEIGHT)
	# the target height
	var lim := 30.0 if _rule(RULE_FAR2) else 7.5
	lim -= 3.0
	var sep := EeMem.f(sqrt(pow(absf(r(0x2c0) - r(0x2d0)), 2) + pow(absf(r(0x2c8) - r(0x2d8)), 2)) - 3.0)
	sep = minf(maxf(sep, 0.0), lim)
	if not paused:
		w(0x274, r(0x274) + (0.0 - r(0x274)) * 0.125 * step)
	var base := 2.0
	if (_ff(f1, 0x3b30) < 1.1999999 and (m.u8(f1 + 0x2390) != 0 or m.u8(f2 + 0x2390) != 0)) \
			or m.u8(f1 + 0x2374) != 0 or m.u8(f2 + 0x2374) != 0:
		base = 1.0
	var low := maxf(EeMem.f(minf(y1, y2) - base), 0.0)
	if not paused:
		if not snap:
			w(0x238, r(0x238) + (low - r(0x238)) * 0.25 * step)
		else:
			w(0x238, low)
		w(0x54, r(0x274) + 1.0799999 + (sep * sep) / (lim * lim) * 1.0 + 0.0 + r(0x234) * 0.19999999 + r(0x238))
	var sc := minf(maxf(_ff(f1, F_SCALE), _ff(f2, F_SCALE)), 1.02)
	goal = EeMem.f(goal * sc)
	goal = maxf(goal, EeMem.f(sc * 3.7649999))
	var far := 10.764999
	if _rule(RULE_FAR1):
		far = 18.765
	if _rule(RULE_FAR2):
		far = 30.0
	goal = minf(far, goal)
	if not paused:
		if not snap:
			var e := EeMem.f(goal - r(0x60))
			var k := 0.0
			if absf(e) > 0.06999999:
				k = step * (0.1765 if e >= 0.0 else 0.0625)
			var v := EeMem.f(e * minf(k, 1.0) + r(0x234) * 0.0765)
			v = minf(v, 0.19999999) if absf(v) > 0.0 else maxf(v, -0.19999999)
			w(0x60, r(0x60) + v)
		else:
			w(0x60, goal)
	_extent(f1)
	_extent(f2)
	var overlap := _ff(f1, 0x3dcc) <= _ff(f2, 0x3dd0) and _ff(f2, 0x3dcc) <= _ff(f1, 0x3dd0)
	var thr := 0.39999998 if overlap else 1.0
	m.w32(cam + 0x1c0, m.u8(f1 + 0x23a2))
	m.w32(cam + 0x1c4, m.u8(f2 + 0x23a2))
	var none := m.u32(cam + 0x1c0) == 0 and m.u32(cam + 0x1c4) == 0
	if none:
		for o in [0x244, 0x250, 0x258, 0x24c, 0x254, 0x268, 0x260, 0x25c]:
			m.w32(cam + o, 0)
	var st := m.s32(cam + 0x244)
	if none and st == 0:
		# the yaw turns toward the fighters' line seen side on
		if not paused and thr < d:
			var ang := 0.0
			if dx != 0.0 or dz != 0.0:
				ang = frac(EeMem.f(atan_t(dx, dz) - 0.25 + off))
			var yaw := frac(r(0x44))
			w(0x44, yaw)
			var diff := EeMem.f(frac(ang) - yaw)
			if diff >= 0.5:
				diff -= 1.0
			elif diff <= -0.5:
				diff += 1.0
			diff = wrap_turn(diff)
			if not snap:
				var sgn := 1.0 if diff >= 0.0 else -1.0
				var mag := maxf(EeMem.f(absf(diff) - 0.049999997), 0.0)
				var spd := r(0x23c)
				if spd < 0.02222222:
					spd = EeMem.f(spd + 0.005555555)
					w(0x23c, spd)
				mag = EeMem.f(mag * mag * step * 6.0)
				w(0x44, r(0x44) + sgn * minf(mag, spd))
			else:
				w(0x44, r(0x44) + diff)
		m.w32(cam + 0x244, 0)
		for o in [0x250, 0x258, 0x24c, 0x254, 0x268]:
			m.w32(cam + o, 0)
	elif st == 0:
		# a fighter's 0x23a2 starts a swing around (the throws' camera turn)
		for i in 3:
			w(0x200 + 4 * i, _ff(f1, F_BODY + 4 * i))
			w(0x210 + 4 * i, _ff(f2, F_BODY + 4 * i))
		var turn := 0.123825
		m.w32(cam + 0x248, 1)
		if m.u32(cam + 0x1c0) != 0:
			m.w32(cam + 0x248, 0)
			turn = -0.123825
		w(0x260, step * turn)
		w(0x25c, 0.0)
		w(0x264, r(0x40))
		w(0x268, r(0x44))
		m.w32(cam + 0x244, 1)
	elif st == 1:
		w(0x258, minf(EeMem.f(r(0x258) + step * 0.00016499999), 0.765))
		w(0x250, r(0x250) + (r(0x260) - r(0x250)) * r(0x258))
		w(0x44, r(0x268) - r(0x250))
	# the pitch goal
	var tilt := EeMem.f(r(0x24c) + 0.0076499996)
	var p := minf(-atan_t(EeMem.f(r(0x234) * 0.79999995), r(0x60)), 0.0009999999)
	w(0x2b0, p)
	var cur := r(0x2ac)
	var arr1 := f1 + F_ARRAYS + m.s32(f1 + 0xb90) * 0x4000
	var arr2 := f2 + F_ARRAYS + m.s32(f2 + 0xb90) * 0x4000
	var sy1 := m.f32(arr1 + 0x74)
	var sy2 := m.f32(arr2 + 0x74)
	if absf(p - cur) > 0.01:
		w(0x2b4, minf(EeMem.f(r(0x2b4) + step * 0.0076499996), 0.765))
	else:
		if absf((sy1 - fh1) - (sy2 - fh2)) > 0.099999994:
			w(0x2b4, minf(EeMem.f(r(0x2b4) + step * 0.0076499996), 0.765))
		else:
			w(0x2b4, maxf(EeMem.f(r(0x2b4) - step * 0.0765), 0.0))
		if sy1 < fh1 + 3.1999998 and sy2 < fh2 + 3.1999998:
			w(0x2b4, maxf(EeMem.f(r(0x2b4) - step * 0.0765), 0.0))
	cur = EeMem.f(cur + (r(0x2b0) - cur) * r(0x2b4))
	w(0x2ac, cur)
	var pitch := EeMem.f(tilt + cur + 0.0)
	if not snap:
		var lv := 0
		if _gb(RING_READY) != 0:
			lv = maxi(m.s32(g(RING_LEVEL) + 4 * m.s8(f1 + F_SIDE)), m.s32(g(RING_LEVEL) + 4 * m.s8(f2 + F_SIDE)))
		var kq := 0.00390625 if dd < 4.0 else 0.03125
		var t := maxf(EeMem.f(1.0 - dd * dd * kq), 0.01)
		var gl := EeMem.f(float(lv) * 0.02 * t)
		var dv := EeMem.f((gl - r(0x270)) * 0.0009999999 / (gl + 0.02))
		if dv < 0.0:
			dv = EeMem.f(dv * (0.43527526 if _gb(PAL) == 0 else 0.5))
		w(0x270, maxf(EeMem.f(r(0x270) + dv), 0.0))
		pitch = EeMem.f(pitch + r(0x270))
	pitch = maxf(pitch, -0.0765)
	var lift := clampf(EeMem.f((dd - 4.0) / 5.0 * 0.79999995), 0.0, 0.79999995)
	w(0x240, r(0x240) + (lift - r(0x240)) * (0.074999996 if _gb(PAL) != 0 else 0.0625))
	if not snap:
		w(0x54, r(0x54) + r(0x240))
		w(0x54, maxf(r(0x54), 0.19999999))
	else:
		w(0x54, r(0x54) + lift)
	if not snap:
		w(0x224, goal)
		w(0x2a4, 1.0)                   # the rate it computes is overwritten with 1
		w(0x40, r(0x40) + (pitch - r(0x40)) * r(0x2a4))
	else:
		w(0x40, pitch)
	if r(0x40) < 0.0:
		var h := EeMem.f(r(0x54) - absf(r(0x60) * sin_t(absf(r(0x40)))))
		if h < 0.765:
			w(0x54, r(0x54) + (0.765 - h))
	if snap:
		for o in [0x74, 0x78, 0x7c]:
			w(o, 1.0)
		w(0x120, r(0x40))
		w(0x124, r(0x44))
		w(0x128, r(0x48))
		w(0x100, r(0x50))
		w(0x104, r(0x54))
		w(0x108, r(0x58))
		w(0x110, r(0x60))
	m.w32(cam + 0x228, 0)
	m.w32(cam + 0x22c, 0)
	_base()


func _special(f: int) -> bool:
	return m.u32(g(SPECIAL) + 4 * m.s8(f + F_SIDE)) != 0 if m.has(g(SPECIAL), 8) else false


## FUN_00132b20(cam, 0): smooth the goals into +0x100 .. +0x128 and keep the eye above a floor: +100 = 1 none, 2 the height
## +0x68 (the eye set on it), any other (3: FUN_00134050) the stage's floor under last frame's eye (FUN_001c28b0 mode 1, at
## least 0) plus +0x68, the eye's height easing toward it by 0.05 a frame; the angles and distance then re-aimed at the target.
func _base() -> void:
	var r78 := clampf(r(0x78), 0.0, 1.0)
	w(0x78, r78)
	var r7c := clampf(r(0x7c), 0.0, 1.0)
	w(0x7c, r7c)
	w(0x1b0, r(0x1b0) + r(0x1b4))
	for i in 3:
		w(0x100 + 4 * i, r(0x100 + 4 * i) + (r(0x50 + 4 * i) - r(0x100 + 4 * i)) * r7c)
	var zoom := r(0x1b0)
	var dist := r(0x60)
	var nd := EeMem.f(dist + zoom)
	if (zoom < 0.0 and r(0x1a8) < nd) or (zoom >= 0.0 and nd < r(0x1ac)):
		dist = nd
	dist = maxf(minf(dist, r(0x1ac)), r(0x1a8))
	w(0x60, dist)
	w(0x110, r(0x110) + (dist - r(0x110)) * r7c)
	w(0x190, r(0x190) + r(0x194))
	w(0x44, r(0x44) + r(0x190))
	w(0x180, r(0x180) + r(0x184))
	w(0x1a0, r(0x1a0) + r(0x1a4))
	w(0x124, r(0x124) + wrap_turn(EeMem.f(r(0x44) - r(0x124))) * r(0x78))
	var dp := r(0x180)
	var np := EeMem.f(r(0x40) + dp)
	if (dp < 0.0 and r(0x178) < np) or (dp >= 0.0 and np < r(0x17c)):
		w(0x40, np)
	var pp := r(0x40)
	var sp := sin_t(EeMem.f(pp + 0.5))
	var dd := EeMem.f(r(0x110) + r(0xf0) * r7c)
	var mode := m.s32(cam + 100)
	if mode != 1:
		var tx := EeMem.f(r(0x100) + r(0xe0))
		var ty := EeMem.f(r(0x104) + r(0xe4))
		var tz := EeMem.f(r(0x108) + r(0xe8))
		var low := r(0x68)                          # mode 2: the floor +0x68 itself
		if mode != 2:                               # else the stage under last frame's eye (at least 0) plus +0x68
			var h: float = ground.call(r(0x10), r(0x18)) if ground.is_valid() else 0.0
			low = EeMem.f(maxf(h, 0.0) + r(0x68))
		if not (low < ty - dd * sp):
			var cp := sin_t(EeMem.f(pp + 0.75))
			var sy := sin_t(r(0x44))
			var cy := sin_t(EeMem.f(r(0x44) + 0.25))
			var ey := low if mode == 2 else EeMem.f(r(0x14) + EeMem.f(EeMem.f(low - r(0x14)) * EYE_RISE))
			var eye := Vector3(tx - dd * sy * cp, ey, tz - dd * cy * cp)
			w(0x10, eye.x)
			w(0x14, eye.y)
			w(0x18, eye.z)
			var a := _angles(Vector3(tx, ty, tz), eye)
			w(0x40, a.x)
			w(0x44, a.y)
			w(0x48, 0.0)
			w(0x60, a.z)
	w(0x40, maxf(minf(r(0x40), r(0x17c)), r(0x178)))
	w(0x120, r(0x120) + wrap_turn(EeMem.f(r(0x40) - r(0x120))) * r(0x78))
	w(0x128, r(0x128) + wrap_turn(EeMem.f(r(0x48) - r(0x128))) * r(0x78))


## FUN_00131cc0: pitch, yaw (turns) and distance of the eye seen from the target.
static func _angles(t: Vector3, e: Vector3) -> Vector3:
	var d := t - e
	var dist := EeMem.f(sqrt(d.x * d.x + d.y * d.y + d.z * d.z))
	var p := _wrap_half(-atan_t(d.y, sqrt(d.x * d.x + d.z * d.z)))
	var y := _wrap_half(EeMem.f(atan_t(e.z - t.z, d.x) - 0.25))
	return Vector3(p, y, dist)


## FUN_00131898: into (-0.5, 0.5].
static func _wrap_half(x: float) -> float:
	var v := frac(EeMem.f(frac(EeMem.f(x + 1.0)) + 1.0))
	return v - 1.0 if v > 0.5 else v


## FUN_00133090(cam, `above`): the eye from the smoothed target, angles and distance; `above` (the StareCamera's, B03 FUN_0037c680:
## the other cameras' vtables pass 0) keeps it EYE_CLEARANCE over the stage's floor under it (FUN_001c28b0 mode 0, at least 0).
func eye(above := false) -> Vector3:
	var p := EeMem.f(r(0x120) + r(0xd0) * r(0x78))
	var yaw := EeMem.f(r(0x124) + r(0xd4) * r(0x78))
	var dd := EeMem.f(r(0x110) + r(0xf0) * r(0x7c))
	var sp := sin_t(EeMem.f(p + 0.5))
	var cp := sin_t(EeMem.f(p + 0.75))
	var e := Vector3(EeMem.f(r(0x100) + r(0xe0) - dd * sin_t(yaw) * cp), EeMem.f(r(0x104) + r(0xe4) - dd * sp),
			EeMem.f(r(0x108) + r(0xe8) - dd * sin_t(EeMem.f(yaw + 0.25)) * cp))
	if above:
		var h: float = ground.call(e.x, e.z, 0) if ground.is_valid() else 0.0
		e.y = maxf(e.y, EeMem.f(maxf(h, 0.0) + EYE_CLEARANCE))
	w(0x10, e.x)
	w(0x14, e.y)
	w(0x18, e.z)
	return e


## The vertical field of view (degrees) of the projection distance +4 (617.68, set at the init): fov_of.
func fov() -> float:
	return fov_of(r(4))


## The vertical field of view (degrees) of a projection distance (PROJECTION when it is not positive): the 448 lines over the y
## focal `pr x Y_FACTOR`, 38.91 degrees for 617.68.
static func fov_of(pr: float) -> float:
	return rad_to_deg(2.0 * atan(SCREEN_HALF / ((pr if pr > 0.0 else PROJECTION) * Y_FACTOR)))


## A port camera on the game's projection of the vertical field `fov` (degrees, `fov_of`) on the GS's pixel grid.  The GS draws
## and samples the pixel (i, j) at the integer point (i, j) of the projection (2048 - XYOFFSET = (320, 224) the centre) and the
## display shows it over [i, i + 1) x [j, j + 1), while Godot's rasterizer samples a pixel at its centre: the frustum moved by
## GS_PIXEL_SHIFT game pixels (right and down) puts the point (i, j) at the centre of its displayed pixel, so the port's frame is
## the GS's (its edges, StageGlow's and StageHaze's grids, docs/05 3.1 "The projection").  `x_over_y`: the x focal over the y
## focal (0: the render context's 1.1 / 1.0266667, GsDepth.CONTEXT_ASPECT).  The camera's `fov` stays set for its readers (the
## culls and the game's own screen tests use the projection without the shift); call it after `near` and `far` are set.
## Regression: the port's frame lay half a game pixel up and left of the GS's (0778's glow mask, its alpha write's edges).
static func set_gs_fov(cam: Camera3D, fov: float, x_over_y := 0.0) -> void:
	var r := x_over_y if x_over_y > 0.0 else GsDepth.CONTEXT_ASPECT.x / GsDepth.CONTEXT_ASPECT.y
	var t := tan(deg_to_rad(fov) * 0.5)
	var fy := SCREEN_HALF / t                         # the y focal in game pixels
	cam.fov = fov
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	cam.set_frustum(2.0 * cam.near * t, Vector2(-GS_PIXEL_SHIFT.x / (fy * r), GS_PIXEL_SHIFT.y / fy) * cam.near, cam.near, cam.far)


## The game's screen point (640 x 448 pixels, the projection's centre (320, 224)) of the world point `p` through a port camera
## whose frame is `view` pixels: its place on the frame less a `set_gs_fov` camera's GS_PIXEL_SHIFT.
static func gs_screen(cam: Camera3D, p: Vector3, view: Vector2) -> Vector2:
	var s := cam.unproject_position(p) / view * Vector2(640.0, 2.0 * SCREEN_HALF)
	return s - GS_PIXEL_SHIFT if cam.projection == Camera3D.PROJECTION_FRUSTUM else s


## The x of the world point `p` on the game's 640 pixels through a port camera, whatever the window's shape: the game's 4:3 frame is the
## middle of a wider one.
static func game_x(cam: Camera3D, p: Vector3) -> float:
	var view := cam.get_viewport().get_visible_rect().size
	var x := 320.0 + (cam.unproject_position(p).x - view.x * 0.5) * 480.0 / view.y
	return x - GS_PIXEL_SHIFT.x if cam.projection == Camera3D.PROJECTION_FRUSTUM else x


## The view-space point at depth `d` in the middle of the displayed frame (the 2D layers' centre, (320, 224) of their pixel
## edges): the frustum's centre line (`set_gs_fov`), the view axis for a camera without the shift.
static func screen_centre(cam: Camera3D, d: float) -> Vector3:
	return Vector3(cam.frustum_offset.x, cam.frustum_offset.y, -cam.near) * (d / cam.near) if cam.projection == Camera3D.PROJECTION_FRUSTUM \
			else Vector3(0.0, 0.0, -d)


## The smoothed target the eye looks at.
func target() -> Vector3:
	return Vector3(r(0x100) + r(0xe0), r(0x104) + r(0xe4), r(0x108) + r(0xe8))


## The view as a Godot camera transform: from the eye toward the target, rolled by +0x128 (FUN_00132138 [L: roll sign]).
func transform() -> Transform3D:
	var e := eye()
	var t := Transform3D.IDENTITY.looking_at(target() - e, Vector3.UP)
	t.origin = e
	var roll := r(0x128) + r(0xd8)
	if roll != 0.0:
		t.basis = t.basis * Basis(Vector3.BACK, roll * TAU)
	return t
