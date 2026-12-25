class_name Petals
extends RefCounted
## The cherry blossoms of a4/0358 and 0508 (stage effect type 0, docs/formats/stage-geometry.md 3.1 "Cherry blossoms"; B03):
## `Kuroko` (init FUN_00164220, update FUN_001647f8), its petals `Sakura` (init FUN_00163260, update FUN_00163478, draw 0x163ba0) and
## their shadows `Kuro` (FUN_00163be8, FUN_00163d18, FUN_00163e58).  tests/test_petals.gd checks them step by step on captures.
##
## A task's draw follows its update in the same frame (sc3_task_run), and FUN_00113388 leaves the inverse of its ordering table key in
## the header's +0x2c (`drawn_depth`: about 1.5 x the view depth + 0.5, -1 off the frame): the next update and draw read it (`depth`).
## A petal lying within `depth` 4.5 (2.7 m of the drawn view), or off its frame, fades; an unseen one is drawn with alpha 0 in its
## first frame back.

const CORNERS := [Vector3(-0.029999997, 0, -0.029999997), Vector3(0.06299999, 0, -0.029999997),
		Vector3(-0.029999997, 0, 0.06299999)]                       # B03 0x3dc9d0 + 0x40 i
const SHADOW_CORNERS := [Vector3(-0.041999996, 0, -0.041999996), Vector3(0.07499999, 0, -0.041999996),
		Vector3(-0.041999996, 0, 0.07499999)]                       # 0x3dca80 + 0x10 i
const UVS := [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1)]
## The triangles are flat (PRIM without IIP): the last vertex' colour, 0x3dca60 and 0x3dcb50.
const COLOUR := Vector3(1.2, 1.2, 1.2)
const SHADOW_COLOUR := Vector3(0.049999997, 0.02, 0.049999997)
const DEFAULT_LIMIT := 32
const DEFAULT_WARM := 150
static var FLOOR := Vector3(0, 0.0225, 0).y   # FUN_001631f8: inside the ring box; a float32, so that a petal put on it lies on it
const OUT := -8.0
const RING := Vector2(11.7, 8.599999)     # +0x94 / +0xa4
const PUSHED := Vector2(11.799999, 8.699998)   # +0x9c / +0xac: where the box puts what comes in from its side
const POST_X := 8.0
const POST_R := 0.5
const POST_PUSH := 1.125
const BOX_DEFAULT := [Vector3(11.669999, 6.7, 8.95), Vector3(3.87, 5.2999997, 0.0)]
const Z_START := 0.97999996               # the draw header's Z scale +0x28 (GsDepth)
const Z_LOW := 1.02
const Z_HIGH := 0.9
const Z_HIGH_Y := 5.0
const SHADOW_FROM := 1.0
const SHADOW_TO := 2.0
static var FADE := Vector3(0.016666666, 0, 0).x
const NEAR_DEPTH := 4.5
const FAR_DEPTH := 100.0
const REACH_SQUARED := 49.0               # m^2 from the cameras' weighted eye
static var HELD := Vector3(0.95, 0, 0).x
const HOLD_TIME := 120.0
static var LONG_FADE := Vector3(0.0027777776, 0, 0).x
const WARM_STEPS := 4
const ROUND_START := [0, 6, 7]            # the battle phases the warm petals fall through
const SPAWN_CHANCE := 0.32999998
const AHEAD := 0.79999995
const TRIES := 4
const NO_LIGHT := Vector4(0, -1, 0, 0.5)
const LIGHT_SCALE := 0.7


class Petal:
	var p := Vector3.ZERO                  # +0xc0
	var v := Vector3.ZERO                  # +0xd0
	var fall := 0.0                        # +0xe0
	var e := Vector3.ZERO                  # +0xe4: the angles in turns
	var rate := Vector3.ZERO               # +0x100
	var floor := 0.0                       # +0xf0
	var h := 0.0                           # +0xf4: the height above it in the last airborne frame
	var k := 0.0                           # +0xf8: the wind's share
	var a := 1.0                           # +0xfc
	var timer := 0.0                       # +0x10c
	var warm := false                      # +0x114
	var landed := 0                        # +0x11c
	var steps := 0                         # +0x28
	var up := Vector3.UP                   # row 1 of the matrix made at the last update's end
	var basis := Basis.IDENTITY
	var z := Z_START                       # +0x78
	var depth := 0.0                       # +0x7c
	var alpha := 0.0                       # drawn with
	var made := false                      # its init has run
	var shadow: Shadow


class Shadow:
	var to := Transform3D.IDENTITY         # the petal's own matrix flattened along the light
	var depth := 0.0
	var alpha := 0.0


var limit := DEFAULT_LIMIT                # +0x54
var warm := DEFAULT_WARM                  # +0x58
var pairs: Array = []                     # [[centre, extents]]: the pairs the petals start from
var steps := 0                            # +0x5c: the points among them, twice the pairs (0 with the box' two alone)
var post_max := Vector3.ZERO              # +0xb8 / +0xb0 / +0xc0
var post_min := Vector3.ZERO              # +0xbc / +0xb4
var live: Array[Petal] = []
var due := false                          # +0x64 below 1: a petal starts in the next update
var shadows := 0                          # +0x6c: the shadows of the last frame
var light := NO_LIGHT                     # +0x80, w = +0xc8
var loaded := false
var tex: Texture2D
var mesh: MeshInstance3D


## `o`: the record's `a`, `b` and points.
func _init(o: Dictionary) -> void:
	limit = int(o.a) if int(o.a) != 0 else DEFAULT_LIMIT
	warm = int(o.b) if int(o.b) != 0 else DEFAULT_WARM
	var pts: Array = (o.points as Array).map(func(p: Array) -> Vector3: return Vector3(p[0], p[1], p[2]))
	steps = pts.size()
	post_max = BOX_DEFAULT[0]
	post_min = BOX_DEFAULT[1]
	if pts.size() >= 2:
		steps -= 2
		var a: Vector3 = (pts[-2] as Vector3).abs()
		var b: Vector3 = (pts[-1] as Vector3).abs()
		post_max = a.max(b)
		post_min = a.min(b)
	for i in range(0, maxi(steps, 2), 2):
		pairs.append([pts[i], pts[i + 1]])


## FUN_00164220: the petals of the load, `warm` that fall through the round's start alone (+0x114) and then the lasting ones, each
## kind up to its share of the count at every pair.
func _load(rng: GameRng) -> void:
	loaded = true
	var share := warm / maxi(steps, 1)
	var until := share
	for i in steps / 2:
		while live.size() < until:
			_start(_around(pairs[i], rng.pm_float(), rng.pm_float()), true)
		until += share
	for i in steps / 2:
		until += limit / steps
		while live.size() < until:
			_start(_around(pairs[i], rng.pm_float(), rng.pm_float()), false)
	due = live.is_empty()


## FUN_00163f28's point: the centre + (sin t, cos t, sin u) x the extents.
static func _around(pair: Array, t: float, u: float) -> Vector3:
	return (pair[0] as Vector3) + Vector3(sin(t * TAU), cos(t * TAU), sin(u * TAU)) * (pair[1] as Vector3)


## FUN_00163fd0: a point of a random pair whose centre lies ahead of the drawn view `cam`, the last of four tries otherwise; the
## third extent's sine unsigned.
func spawn_point(cam: Transform3D, rng: GameRng) -> Vector3:
	var pick: Array
	for t in TRIES:
		pick = pairs[int(float(steps / 2) * rng.tt_float())]
		var v: Vector3 = cam.affine_inverse() * (pick[0] as Vector3)
		if AHEAD < -v.normalized().z:
			break
	var t := rng.tt_float()
	var u := rng.tt_float()
	return (pick[0] as Vector3) + Vector3(sin(t * TAU), cos(t * TAU), absf(sin(u * TAU))) * (pick[1] as Vector3)


func _start(at: Vector3, is_warm: bool) -> void:
	var q := Petal.new()
	q.p = at
	q.warm = is_warm
	live.append(q)


## FUN_00163260, in a petal's first frame: the angles MT, Park-Miller, TT800, the rates TT800, Park-Miller, MT, the fall MRG, the wind's
## share TT800.
func make(q: Petal, wind: StageWind, rng: GameRng) -> void:
	q.made = true
	q.e = Vector3(rng.mt_float(), rng.pm_float(), rng.tt_float())
	q.rate = Vector3((rng.tt_float() + 0.5) * 0.43588987, (rng.pm_float() + 0.5) * 0.06431242, (rng.mt_float() + 0.5) * 0.33166248)
	q.v = wind.sample(q.p) if wind else Vector3.ZERO
	q.fall = (rng.mrg_float() - 0.099999994) * -0.03333333
	q.floor = floor_under(q.p)
	q.k = rng.tt_float() * 0.5


## FUN_001647f8, the shadows' light: the shadow directions +0x710 and the shares +0x151c of the evaluator's channels of the fighters
## shown (`shown`; halfway and the shares' sum with both), of the stage's channel with none.
static func shadow_light(lights: StageLights, shown: Array) -> Vector4:
	return light_of(lights.ev, shown) if lights else Vector4(NO_LIGHT.x, NO_LIGHT.y, NO_LIGHT.z, NO_LIGHT.w * LIGHT_SCALE)


static func light_of(ev: PackedByteArray, shown: Array) -> Vector4:
	var on := [1, 2].filter(func(c: int) -> bool: return shown[c - 1])
	if on.is_empty():
		on = [0]
	var dir := Vector4.ZERO
	var share := 0.0
	for c: int in on:
		dir += StageLights.gv(ev, StageLights.SHADOW_DIR + 0x10 * c) / on.size()
		share += StageLights.gv(ev, StageLights.SHADOW_COL + 0x10 * c).w
	return Vector4(dir.x, dir.y, dir.z, clampf(share * LIGHT_SCALE, 0.0, 1.0))


## One frame.  `cam`: the drawn view, `lim` its reach (GsDepth.reach); `eye`: the cameras' weighted eye; `phase`: the battle phase;
## `drawn`: whether the stage's effects are (not under a load's first part).
func step(cam: Transform3D, lim: Vector2, eye: Vector3, wind: StageWind, rng: GameRng, phase := 2, drawn := true) -> void:
	if not loaded:
		_load(rng)
	if due:
		_start(spawn_point(cam, rng), false)
		due = false
	elif live.size() + _shadow_count() + (shadows >> 1) < limit:
		due = rng.mt_float() < SPAWN_CHANCE
	for q: Petal in live.duplicate():
		if not q.made:
			make(q, wind, rng)
		if not update(q, wind.sample(q.p) if wind else Vector3.ZERO, eye, phase, rng):
			live.erase(q)
			continue
		if drawn:
			q.alpha = q.a * clampf(q.depth, 0.0, 1.0)
			q.depth = drawn_depth(cam, lim, Transform3D(q.basis, q.p), CORNERS, q.z)
	shadows = 0
	for q in live:
		if q.shadow == null:
			continue
		shadows += 1
		if SHADOW_TO < q.h:
			q.shadow = null
			continue
		q.shadow.to = flattened(q.floor) * Transform3D(q.basis, q.p)
		if drawn:
			q.shadow.alpha = maxf(q.a * light.w * minf(q.shadow.depth, 1.0), 0.0)
			q.shadow.depth = drawn_depth(cam, lim, q.shadow.to, SHADOW_CORNERS, Z_LOW)


func _shadow_count() -> int:
	return live.reduce(func(n: int, q: Petal) -> int: return n + int(q.shadow != null), 0)


## FUN_00163478 with the wind `w` at the petal: false when it ends.
func update(q: Petal, w: Vector3, eye: Vector3, phase: int, rng: GameRng) -> bool:
	var k := q.k
	if q.landed == 0:
		w *= 1.5
		if 0.0 < w.y:
			w.y *= 1.5
	else:
		var l := w.length()
		w = Vector3(w.x * 0.25, 0.0 if l < 0.02 else q.e.y * l + l, w.z * 0.25)
		k = (k + 1.0) * 0.5
	w *= absf(q.up.dot(w.normalized())) * 2.0 + 0.099999994
	if q.p.z < 0.75:
		k *= 0.25
	q.v = q.v.lerp(w, k)
	var g := 0.12749998 if q.v.y <= 0.0 else 0.05233333
	q.fall = clampf(q.fall - g * (0.765 - absf(q.up.y)), -0.03166666254401207, 0.0)
	var move := q.v + Vector3(0, q.fall, 0)
	q.p = keep_out(q.p + move)
	q.floor = floor_under(q.p)
	if q.p.y <= q.floor and q.floor - q.p.y <= 0.049999997:
		_lie(q, eye, rng)
	else:
		if q.p.y <= q.floor:                                # deep under it: back out of the step
			q.p.x -= move.x + move.x
			q.p.z -= move.z + move.z
			q.fall *= 0.25
		if not _tumble(q, phase):
			return false
	if not q.warm and FAR_DEPTH < q.depth:
		q.a = StageAnim.fpu_add(q.a, -FADE)
	if q.a < 0.0:
		return false
	q.basis = StageAnim.euler(q.e.x, q.e.y, q.e.z)
	q.up = q.basis.y
	return true


func _lie(q: Petal, eye: Vector3, rng: GameRng) -> void:
	q.p.y = q.floor
	q.landed = 4
	q.fall = 0.0
	q.v = Vector3.ZERO
	q.e = Vector3(q.e.x * 0.25, turn(q.e.y + q.rate.y * 0.01), q.e.z * 0.25)
	if q.depth < NEAR_DEPTH or HELD < q.a or REACH_SQUARED < eye.distance_squared_to(q.p):
		q.a = StageAnim.fpu_add(q.a, -FADE)
		return
	if HOLD_TIME <= q.timer:
		q.a = StageAnim.fpu_add(q.a, -LONG_FADE)
	elif q.a < HELD:
		q.a = StageAnim.fpu_add(q.a, FADE)
	q.timer += rng.mt_float() + 1.0


## The airborne half; false when a warm petal's time is over.
func _tumble(q: Petal, phase: int) -> bool:
	q.h = q.p.y - q.floor
	if q.h < SHADOW_FROM and not q.warm and q.shadow == null:
		q.shadow = Shadow.new()
	q.z = z_scale(q.h, q.p.y)
	var speed := q.v.length() * 64.0 + 0.125
	if q.landed == 0:
		q.timer *= 0.5
		speed *= absf(q.up.y) * 0.5 + 0.5
		if q.p.y < -1.0:
			q.a = StageAnim.fpu_add(q.a, -FADE)
		elif q.a < 1.0:
			q.a = StageAnim.fpu_add(q.a, FADE)
	else:
		speed *= 0.01
		q.landed -= 1
	q.e = Vector3(turn(q.e.x + q.rate.x * speed), turn(q.e.y + q.rate.y * speed), turn(q.e.z + q.rate.z * speed))
	if q.warm:
		q.steps += 1
		return q.steps <= WARM_STEPS or phase in ROUND_START
	return true


## An airborne petal's Z scale at height `h` above the floor and `y`.
static func z_scale(h: float, y: float) -> float:
	if h < SHADOW_FROM:
		return Z_LOW
	return Z_HIGH if Z_HIGH_Y < y else 1.0


## FUN_0012f688(x, 1): x into 0 .. 1.
static func turn(x: float) -> float:
	return fmod(x, 1.0) if 0.0 <= x else 1.0 - fmod(-x, 1.0)


static func floor_under(p: Vector3) -> float:
	return FLOOR if absf(p.x) < RING.x and absf(p.z) < RING.y else OUT


## FUN_00163058: outside the ring the four posts at +-`post_max.x` / +-`post_min.x` (the nearer of the two to |x|), +-`post_max.z` push it
## out of their 0.5 m, inside the ring's box the space above `post_min.y` is shut: back out of the wall it is nearest to.
func keep_out(p: Vector3) -> Vector3:
	if RING.x <= absf(p.x) or RING.y <= absf(p.z):
		var post := Vector3(post_max.x if POST_X < absf(p.x) else post_min.x, p.y, post_max.z)
		var d := Vector3(-post.x if p.x < 0.0 else post.x, p.y, -post.z if p.z < 0.0 else post.z) - p
		var l := d.length()
		return p if POST_R <= l or l == 0.0 else p - d * (POST_PUSH - POST_R / l)
	if p.y < post_min.y:
		return p
	var side := Vector2(1.0 if 0.0 < p.x else -1.0, 1.0 if 0.0 < p.z else -1.0)
	if absf(RING.y * side.y - p.z) <= absf(RING.x * side.x - p.x):
		return Vector3(p.x, p.y, PUSHED.y * side.y)
	return p if p.y < post_max.y else Vector3(PUSHED.x * side.x, p.y, p.z)


## FUN_00163d18: the projection onto y = `level` along the light.
func flattened(level: float) -> Transform3D:
	if light.y == 0.0:
		return Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3(0, -INF, 0))
	var slope := Vector2(light.x, light.z) / light.y
	return Transform3D(Vector3.RIGHT, Vector3(-slope.x, 0, -slope.y), Vector3.BACK, Vector3(slope.x * level, level, slope.y * level))


## What FUN_00113388 leaves in the header's +0x2c: the inverse of the draw's key in the effects' ordering table, (sum of w - 1) /
## (n - 1) + the Z scale over the n vertices with GS coordinates (both sums start at -1, FxDraw.strip), so about 1.5 w for a whole
## triangle; the largest float for one vertex alone, -1 for none.
static func drawn_depth(cam: Transform3D, lim: Vector2, to: Transform3D, corners: Array, z: float) -> float:
	var sum := -1.0
	var n := -1
	var view := cam.affine_inverse() * to
	for c: Vector3 in corners:
		var p := view * c
		if GsDepth.on_frame(p, lim):
			sum -= p.z
			n += 1
	sum += z * n
	if sum <= 0.0:
		return -1.0
	return sum / n if n > 0 else StageAnim.FLOAT_MOST


## The frame's triangles for StageFx.fill_triangles, the far ones first as the effects' ordering table draws them (its key the mean 1 / w).
func triangles() -> Array:
	var out := []
	for q in live:
		if 0.0 < q.alpha and 0.0 < q.depth:
			out.append([q.depth, _triangle(Transform3D(q.basis, q.p), CORNERS, COLOUR, q.alpha, q.z)])
		if q.shadow and 0.0 < q.shadow.alpha and 0.0 < q.shadow.depth:
			out.append([q.shadow.depth, _triangle(q.shadow.to, SHADOW_CORNERS, SHADOW_COLOUR, q.shadow.alpha, Z_LOW)])
	out.sort_custom(func(a: Array, b: Array) -> bool: return b[0] < a[0])
	return out.map(func(t: Array) -> Array: return t[1])


static func _triangle(to: Transform3D, corners: Array, colour: Vector3, alpha: float, z: float) -> Array:
	var out := []
	for i in 3:
		out.append([to * (corners[i] as Vector3), UVS[i], alpha, z, colour])
	return out
