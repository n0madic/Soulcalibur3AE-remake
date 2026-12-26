class_name StageWind
extends RefCounted
## Stage wind: a port of the EE wind root `WindRoot` (FUN_001efc38) and its two standing emitters (docs/formats/model.md 5.6;
## A10 addresses, identical in B03).  The result is the wind W that `SwingSystem.step` adds to the springs (fighter + 0xc40).
##
## Source: the stage's wind object (a4 node record type 5, `extras.sc3_wind` of the stage glb): direction, strength, period.
## FUN_001f09e0 turns it into the angles of a `WindPara` emitter (FUN_001ed010); WindRoot also creates a `WindRing` emitter
## (FUN_001ed460), an updraft that blows with the fighter's ring-edge level (FUN_001eda98: the collision polygon under the fighter
## carries 1..3 in bands at the ring edge, FUN_001bcbf0; the music manager 0x425be0 keeps it and uses it for the danger music).  Each emitter is procedural noise: six
## oscillators with a random phase jitter drive elevation, azimuth and strength; a negative strength is a calm with
## probability `calm`; the vector `(0, 0, m / 600)` turned by the angles is smoothed into the emitter's output.
## Transient emitters: `WindShok` gusts (a moving cone of the same noise wind, `add_gust`; spawned by weapon swings in the
## demonstration modes, `enbu`, which the arcade never reaches, and by attacks, `attack_gust`) and `WindLBom` blasts (a growing sphere, `add_blast`).
## The draws come from the game's generators (GameRng; `share` hands the root the bout's or the flow's one state): an emitter's
## set-up draws its base elevation and azimuth from TT800, a negative strength from taus88, its oscillator phases from the MRG
## (elevation), taus88 (azimuth) and Park-Miller (strength); every phase step draws TT800 (FUN_001ecee0), the calm test the
## MRG; the rebuild's ring azimuth Park-Miller x taus88 (FUN_001f03f8); a blast draws MT19937 [C: A10 FUN_001ed010,
## FUN_001ed460, FUN_001ed7e8, FUN_001ee500, FUN_001ee9b0, FUN_001ef218, FUN_001ef368, FUN_001f03f8].
## Angles are in turns; vectors are Godot Vector3 in the world frame (the engine's row vectors map one to one).

const CLAMP := 12.0                     # |W| limit of FUN_001efc38
const SMOOTH := 0.765                   # FUN_00103050 lerp factor of the emitter update (0x3f43d70a)
const PER_FRAME := 0.0016666664         # 1 / 600: strength -> metres per frame
const GUST_POW := 1.2247448             # 0x3f9cc470 = sqrt(1.5)
const AVG := 0.6666666                  # the 2/3 factor of the oscillator sums
const BASE_FREQ := [1.0, 5.0]           # 0x4c4ec0 / 0x4c4ec8: base frequency of oscillator 0 / 1 of a group
const RING_EL := -0.19999999            # FUN_001f03f8: the ring emitter blows upwards
const RING_STRENGTH := 4.0
const COMPRESS_KNEE := {0x10: 3.0, 10: 6.0}   # FUN_001f09e0: game mode -> the strength above which ...
const COMPRESS := 0.25                        # ... the excess counts this much (`compressed`)
const SCALE_BATTLE := 1.0               # WindRoot + 0x54: 1 in the bout (0.2 while the battle load poses: BattleLoad.wind)
const SCALE_NEW := 0.0                  # sc3_wind_root_create: +0x54 = 0 (the battle set-ups, the select's init and event 4055 write it)
const SCALE_SELECT := 1.0               # sc3_scene0b_init_battle_load (A10 0x265620): +0x54 = clamp(1, 0, 128) (FUN_0012f658)
const FAR_POINT := Vector3(0, 64, 0)    # FUN_001efc38: the root's default sample point
const FPS := 60.0                       # DAT_0039955f (ticks per second, 60 Hz mode)
const TICK := 1.0                       # DAT_00399570 (tick multiplier, 60 Hz mode)
const GUST_SPEED := 0.019999996         # FUN_001ee8d0: a gust moves strength * this per frame
const ENBU_MIN_SPEED := 5.0             # FUN_001ef5c8: m/s of a point before it spawns a gust
const ENBU_LIFE := 5.0
const STEEP := 0.14999999               # |elevation| above which a gust uses the vertical preset
## FUN_001ef5c8 sample points per resource fighter id (fighter + 0x2322): [bone, local point or null = origin, weight].
const LIMBS := [[7, null, 0.32999998], [11, null, 0.32999998], [15, null, 0.32999998], [19, null, 0.32999998]]
## FUN_001e8190: (elevation, azimuth) by attack direction (attack record +0x34 & 0xf), table 0x42a280.
const ATTACK_DIR := [Vector2(-0.0277777761220932, 0), Vector2(0, -0.1111111044883728), Vector2(0, 0.1111111044883728),
	Vector2.ZERO, Vector2(0.0555555522441864, 0), Vector2(0.0555555522441864, -0.1111111044883728),
	Vector2(0.0555555522441864, 0.1111111044883728), Vector2.ZERO, Vector2(-0.0833333283662796, 0),
	Vector2(-0.0833333283662796, -0.1111111044883728), Vector2(-0.0833333283662796, 0.1111111044883728),
	Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]


## One emitter (WindPara / WindRing): oscillators at +0x90 (phase, frequency, jitter, amplitude), base angles +0xf0 / +0xf4,
## strength +0xf8, calm probability +0xfc, current angles / magnitude +0x130..+0x138, output +0x70.
class Emitter:
	var phase := PackedFloat64Array([0, 0, 0, 0, 0, 0])   # groups: 0, 1 elevation; 2, 3 azimuth; 4, 5 strength
	var freq := PackedFloat64Array([0, 0, 0, 0, 0, 0])
	var jitter := PackedFloat64Array([0, 0, 0, 0, 0, 0])
	var amp := PackedFloat64Array([0, 0, 0, 0, 0, 0])
	var el0 := 0.0
	var az0 := 0.0
	var strength := 0.0
	var calm := 0.0
	var el := 0.0
	var az := 0.0
	var mag := 0.0
	var out := Vector3.ZERO

	## Largest deviation of elevation / azimuth from the base and the range of the shaped magnitude (before the 1 / 600).
	func envelope() -> Dictionary:
		var s := AVG * (amp[4] + 0.5 * amp[5])
		return {"el": AVG * (amp[0] + 0.5 * amp[1]), "az": AVG * (amp[2] + 0.5 * amp[3]),
				"mag": Vector2(StageWind.shape(strength * (1.0 - s)), StageWind.shape(strength * (1.0 + s)))}


## A `WindShok` gust (set-up FUN_001ee500 + preset FUN_001eefb8 / FUN_001ef0a0, start FUN_001ee8d0, update FUN_001ee9b0,
## force FUN_001eee18): oscillators 0, 1 elevation, 2 azimuth, 3, 4 strength; it moves along `vel`, its range grows with the
## distance travelled, its strength fades out over `life` frames; the force is the output inside a cone (local -z, half
## widths 1 - `f0` / 1 - `f4` of the normalised local x / y, range `reach`), else a fall-off within `fc` of its position.
class Gust:
	var phase := PackedFloat64Array([0, 0, 0, 0, 0])
	var freq := PackedFloat64Array([0, 0, 0, 0, 0])
	var jitter := PackedFloat64Array([0, 0, 0, 0, 0])
	var amp := PackedFloat64Array([0, 0, 0, 0, 0])
	var el0 := 0.0
	var az0 := 0.0
	var strength := 0.0
	var calm := 0.66599995
	var pos := Vector3.ZERO         # +0x110
	var prev := Vector3.ZERO        # +0x180
	var vel := Vector3.ZERO         # +0x120 after the start
	var life := 0.0                 # +0x100
	var left := 0.0                 # +0x84
	var count := 0                  # +0x28
	var reach := 1.0                # +0xf8
	var f0 := 0.5
	var f4 := 0.173
	var fc := 0.5
	var axes := Basis()             # +0x140 rows a, b, n as columns
	var framed := false             # the frame is set by the first update (zero before)
	var el := 0.0
	var az := 0.0
	var mag := 0.0
	var out := Vector3.ZERO
	var dead := false


## A `WindLBom` blast (set-up FUN_001ef180, start FUN_001ef218, update FUN_001ef368, force FUN_001ef4b0): a sphere growing
## from `pos`, pushing outwards with a wandering bias direction, fading over `life` ticks.
class Blast:
	var pos := Vector3.ZERO         # +0x90
	var strength := 8.0             # +0xa0
	var life := 30.0                # +0xa4
	var speed := 10.0               # +0xa8 (m/s of the radius)
	var left := 0.0                 # +0x140
	var radius := 0.0               # +0x144
	var grow := 0.0                 # +0x148
	var u_el := 0.0                 # +0x14c
	var u_az := 0.0                 # +0x150
	var dir := Vector3.ZERO         # +0x130
	var amp := 0.0                  # +0x154
	var out := Vector3.ZERO
	var dead := false


var para: Emitter = null                # null: the stage has no wind object
var ring: Emitter = null                # null: a new root before its first rebuild
var scale := SCALE_BATTLE               # WindRoot + 0x54
var enabled := true                     # DAT_00419e10
var far := Vector3.ZERO                 # +0x100: this frame's wind at the default point, which the stage's springs take (FUN_001f0160)
var gusts: Array = []                   # Gust, oldest first
var blasts: Array = []                  # Blast, oldest first
var rng: GameRng
var queued := []                        # the record's commands of `queue`: [extras, special, mode], [] none


## extras: the stage glb's `sc3_wind` ({dir, strength, period}) or {} for none.  special: the override of FUN_001f09e0 when
## a fighter has the flag in DAT_00465fd0 (elevation 0.0555, strength 20, period 0).  mode: the game mode DAT_00419d1e
## (`compressed`), -1 none.
func _init(extras: Dictionary = {}, seed_value := 0, special := false, mode := -1) -> void:
	rng = GameRng.seeded(seed_value)
	rebuild(extras, special, mode)


## The arcade's one wind root as sc3_wind_root_create leaves it: no emitter (+0x50 = 0) and the scale 0 (+0x54), until a stage's
## wind record rebuilds it (`rebuild`) and a battle's set-up sets its scale (BattleLoad.wind).  The root is a top-level task
## (`sc3_task_create(0, ...)`): it outlives the scenes, so the select, the title, the mode select and the ranking share it
## (GameFlow.wind_root) and see the scale the last battle left; FUN_001f09e0 creates it at the first wind record when no battle
## did before.  [C code, A10 0x1efb10 / 0x1f09e0]
static func new_root(seed_value := 0) -> StageWind:
	var w := StageWind.new({}, seed_value)
	w.ring = null
	w.scale = SCALE_NEW
	return w


## A stage's wind record (`extras`, the stage glb's sc3_wind; {} none) on the root: FUN_001f09e0 -> FUN_001f05c0 queue the root's
## commands for its next update, FUN_001f0148 (+0x50 = 0, every child task killed: the Para, the Ring, the gusts and blasts)
## and FUN_001f03f8 (once the list is empty: a WindPara of the record, +0xe0 = -1 < 1, and a WindRing).  The scale (+0x54), the
## switch and the generators stay.  The new emitters' outputs start at 0, so the update after the record sums nothing either
## way: a view's stage calls this at once, a bout's load goes through `queue`.  `special` / `mode`: as `_init`.
## [C code, A10 0x1f05c0 / 0x1f0148 / 0x1f03f8]
func rebuild(extras: Dictionary, special := false, mode := -1) -> void:
	gusts.clear()
	blasts.clear()
	para = null
	if not extras.is_empty() or special:
		var a := angles(_v3(extras.get("dir", [0, 0, 1])))
		var strength := float(extras.get("strength", 0.0))
		var period := float(extras.get("period", 0.0))
		if special:
			a = Vector2(0.0555555522441864, 0.0)
			strength = 20.0
			period = 0.0
		para = make_para(compressed(strength, mode), a.x, a.y, period, special, rng)
	var az := para.az0 if para else rng.pm_float()
	ring = make_ring(RING_STRENGTH, RING_EL, az * (rng.taus_float() - 0.5) * 0.049999997, rng)


## A record in a running battle load: its commands wait in the root's queue (B03 0x1ef700: +0x58, +0xd8, +0xdc) for the root's next
## update (`flush`, B03 0x1ef750), the frame after the stage load's; the emitters of the scene before blow through the load's own
## frame [C code; C capture `load_tasks0074.json` / `load_tasks0324.json` / `load_tasks0344.json`: the stage at step 165, its
## emitters at 166].
func queue(extras: Dictionary, special := false, mode := -1) -> void:
	queued = [extras, special, mode]


## The queued record's commands, at the start of the root's update.
func flush() -> void:
	if not queued.is_empty():
		var q := queued
		queued = []
		rebuild(q[0], q[1], q[2])


## The host's generator from now on (the game's one state of each generator: the bout's or the flow's).
func share(shared: GameRng) -> void:
	rng = shared


## FUN_001f09e0's strength in the game modes of COMPRESS_KNEE: above the knee (3 in mode 0x10, 6 in mode 10, the
## demonstration) the excess counts a quarter, after the special override; the other modes keep it.  The same modes create the
## EnbuWind task (the viewer's `--enbu`).  Both modes are dead in the arcade (docs/formats/model.md 5.6).  [C code]
static func compressed(strength: float, mode: int) -> float:
	if not COMPRESS_KNEE.has(mode):
		return strength
	var knee: float = COMPRESS_KNEE[mode]
	return (strength - knee) * COMPRESS + knee if strength > knee else strength


## FUN_001f09e0: base elevation / azimuth (turns) of a stage wind direction.  The elevation divides by |(x^2, 0, z^2)|, not by
## the horizontal length (engine quirk, kept: the captured wind of stage 0358 is centred on it).
static func angles(d: Vector3) -> Vector2:
	var h := sqrt(d.x * d.x * d.x * d.x + d.z * d.z * d.z * d.z)
	return Vector2(_atan2_turns(-d.y, h), _atan2_turns(d.x, d.z))


## FUN_001ed010 (WindPara set-up): strength, base angles, period of the strength oscillators (s; 0 = default).
static func make_para(strength: float, el: float, az: float, period: float, special: bool, r: GameRng) -> Emitter:
	var e := _make(strength, el, az, 10.0, 10.0, 22.589998 if period <= 0.0 else period * 60.0, 0.71, 0.78999996, r)
	e.calm = 1.0 if special else 0.66599995
	return e


## FUN_001ed460 (WindRing set-up): same oscillators with wider angles, fixed period and calm 0.777.
static func make_ring(strength: float, el: float, az: float, r: GameRng) -> Emitter:
	var e := _make(strength, el, az, 15.0, 33.0, 22.589998, 0.77, 0.86999995, r)
	e.calm = 0.77699995
	return e


static func _make(strength: float, el: float, az: float, el_amp: float, az_amp: float, period: float, jitter_s: float,
		amp_s: float, r: GameRng) -> Emitter:
	var e := Emitter.new()
	# the set-up randomises angles above 1 turn and negative strengths
	e.el0 = -(r.tt_float() * 0.049999997) if el > 1.0 else el
	e.az0 = r.tt_float() if az > 1.0 else az
	e.strength = r.taus_float() * 0.015 + 1.0 if strength < 0.0 else strength
	var s := e.strength
	var j := [(s * 4.0 + 43.0) * 0.01, (s * 4.0 + 31.0) * 0.01, jitter_s]
	var grow := [1.4142135, 1.4142153, 1.4142135]
	var per := [60.0, 30.0, period]
	var a := [(s * 0.5 + el_amp) * 0.01, (s * 0.5 + az_amp) * 0.01, amp_s]
	var draw: Array[Callable] = [r.mrg_float, r.taus_float, r.pm_float]
	for g in 3:
		for i in 2:
			var k := 2 * g + i
			e.phase[k] = draw[g].call()
			e.freq[k] = BASE_FREQ[i] / per[g]
			e.jitter[k] = j[g]
			e.amp[k] = a[g]
			j[g] = clampf(j[g] * grow[g], 0.0, 1.0)
	return e


## FUN_001ed7e8: one frame of an emitter (skipped while the game is paused, DAT_00419d00).
static func update(e: Emitter, r: GameRng) -> void:
	var w := 1.0
	var de := 0.0
	var da := 0.0
	var ds := 0.0
	for i in 2:
		for k in [i, 2 + i, 4 + i]:     # FUN_001ecee0: phase += f * (1 + jitter * (2 r - 1))
			e.phase[k] += e.freq[k] * ((2.0 * r.tt_float() - 1.0) * e.jitter[k] + 1.0)
		de += _sin_turns(e.phase[i]) * e.amp[i] * w
		da += _sin_turns(e.phase[2 + i]) * e.amp[2 + i] * w
		var sn := _sin_turns(e.phase[4 + i])
		ds += absf(sn) * sn * e.amp[4 + i] * w
		w *= 0.5
	ds *= AVG
	ds = ds + 1.0 if ds >= 0.0 or r.mrg_float() >= e.calm else 0.0
	e.el = e.el0 + de * AVG
	e.az = e.az0 + da * AVG
	e.mag = shape(e.strength * ds)
	e.out = e.out.lerp(direction(e.el, e.az) * (e.mag * PER_FRAME), SMOOTH)


## Gust shaping of FUN_001ed7e8: smooth start below 2, then a power law.
static func shape(m: float) -> float:
	if m <= 0.0:
		return 0.0
	if m >= 2.0:
		return pow(m - 1.0, GUST_POW) + 1.0
	return _sin_turns(m * 0.125 + 0.75) * m + m


## (0, 0, 1) turned by FUN_00101638(el, az, 0) = Ry(az) Rx(el).
static func direction(el: float, az: float) -> Vector3:
	var ce := cos(el * TAU)
	return Vector3(sin(az * TAU) * ce, -sin(el * TAU), cos(az * TAU) * ce)


## One frame of WindRoot: the wind at `pos` (the fighter position, fighter + 0x4450) of a fighter whose ring-edge level is
## `level` (DAT_00425d98[side], 0..3, the previous frame's value; 0 while no collision table is loaded: FUN_001bca48 returns DAT_00425b59).  The root sums the emitters' outputs before their own updates run
## (children follow their parent in the task list, sc3_task_create).  Both fighters': `fighters_step`.
func step(pos := FAR_POINT, level := 0) -> Vector3:
	flush()
	var w := sample(pos, level)
	far = sample(FAR_POINT)
	if para:
		update(para, rng)
	if ring:
		update(ring, rng)
	for g: Gust in gusts:
		update_gust(g, rng)
	for b: Blast in blasts:
		update_blast(b, rng)
	gusts = gusts.filter(func(g: Gust) -> bool: return not g.dead)
	blasts = blasts.filter(func(b: Blast) -> bool: return not b.dead)
	return w


## The root's frame for both fighters: the wind at each point of `at` with that side's ring-edge level, then the step.
func fighters_step(at: Array, levels: Array) -> Array[Vector3]:
	flush()
	var out: Array[Vector3] = [sample(at[0], levels[0]), sample(at[1], levels[1])]
	step()
	return out


## The emitters' sum at `pos` without stepping them (FUN_001efee0, the query of the stage effects; level 0 there).
func sample(pos: Vector3, level := 0) -> Vector3:
	var w := Vector3.ZERO
	if enabled:
		if para:
			w += para.out                                   # FUN_001eda68
		if ring:
			w += ring.out * (0.25 * level)                  # FUN_001eda98
		for g: Gust in gusts:
			w += gust_force(g, pos)
		for b: Blast in blasts:
			w += blast_force(b, pos)
		w *= scale
		var n := w.length()
		if n > CLAMP:
			w *= CLAMP / n
	return w


## FUN_001ee500 + FUN_001eefb8 (vertical) / FUN_001ef0a0 (horizontal) + FUN_001ee8d0: a gust at `pos` with noise around
## (el, az) moving along (el_move, az_move); angles above 32 turns are replaced (random base, or the base for the move).
func add_gust(strength: float, el: float, az: float, life: float, el_move: float, az_move: float, pos: Vector3,
		vertical: bool) -> Gust:
	var g := Gust.new()
	var r := rng
	g.pos = pos
	g.el0 = -(r.tt_float() * 0.049999997) if el > 32.0 else el
	g.az0 = r.tt_float() if az > 32.0 else az
	g.strength = r.taus_float() * 0.015 + 9.0 if strength < 0.0 else strength
	var s := g.strength
	var j := (s * 4.0 + 43.0) * 0.01
	for i in 2:
		g.phase[i] = r.mrg_float()
		g.freq[i] = BASE_FREQ[i] / 60.0
		g.jitter[i] = j
		g.amp[i] = (s * 0.19999999 + 3.0) * 0.01
		j = clampf(j * 1.4142135, 0.0, 1.0)
	g.phase[2] = r.taus_float()
	g.freq[2] = BASE_FREQ[0] * 0.03333333
	g.jitter[2] = (s * 4.0 + 31.0) * 0.01
	g.amp[2] = (s * 0.099999994 + 2.0) * 0.01
	j = 0.71
	for i in 2:
		g.phase[3 + i] = r.pm_float()
		g.freq[3 + i] = BASE_FREQ[i] / 22.589998
		g.jitter[3 + i] = j
		g.amp[3 + i] = 0.29
		j = clampf(j * 1.4142135, 0.0, 1.0)
	g.life = life
	if vertical:
		g.fc = 1.6999999
		g.f0 = 0.35
		g.f4 = 0.02
	else:
		g.fc = 1.5
		g.f0 = 0.049999997
		g.f4 = 0.39999998
	g.reach = 1.0
	# start (FUN_001ee8d0)
	g.prev = g.pos
	g.left = g.life
	g.vel = direction(el_move if absf(el_move) <= 32.0 else el, az_move if absf(az_move) <= 32.0 else az) * (s * GUST_SPEED)
	gusts.append(g)
	return g


## FUN_001ee9b0.
static func update_gust(g: Gust, r: GameRng) -> void:
	var fade := 1.0
	if g.left > 0.0:
		fade = _sin_turns(g.left * 0.25 / g.life + 0.75) + 1.0
		g.left -= 1.0
		if g.left <= 0.0:
			g.dead = true
			return
	g.pos += g.vel
	g.reach += (g.pos - g.prev).length() * (g.left / g.life)
	g.prev = g.pos
	_advance(g, 2, r)
	var da := _sin_turns(g.phase[2]) * g.amp[2]
	var w := 1.0
	var de := 0.0
	var ds := 0.0
	for i in 2:
		_advance(g, i, r)
		_advance(g, 3 + i, r)
		de += _sin_turns(g.phase[i]) * g.amp[i] * w
		var sn := _sin_turns(g.phase[3 + i])
		ds += absf(sn) * sn * g.amp[3 + i] * w
		w *= 0.5
	var young := g.count < 4
	g.count += 1
	ds *= AVG
	ds = ds + 1.0 if young or ds >= 0.0 or r.mrg_float() >= g.calm else 0.0
	g.el = g.el0 + de * AVG
	g.az = g.az0 + da
	g.mag = shape(g.strength * ds) * fade
	g.out = g.out.lerp(direction(g.el, g.az) * (g.mag * PER_FRAME), SMOOTH)
	var n := g.vel.normalized()
	n.y = clampf(n.y, -0.9999, 0.9999)
	var a := n.cross(Vector3.UP)
	g.axes = Basis(a, a.cross(n), n)            # columns = the engine's rows a, b, n
	g.framed = true


static func _advance(g: Gust, k: int, r: GameRng) -> void:
	g.phase[k] += g.freq[k] * ((2.0 * r.tt_float() - 1.0) * g.jitter[k] + 1.0)


## FUN_001eee18: the gust's output at `p`, gated by its cone and near field.  The engine maps the offset with the rows of
## its frame (`r.x a + r.y b + r.z n`), not with their transpose (kept).
static func gust_force(g: Gust, p: Vector3) -> Vector3:
	if not g.framed:
		return Vector3.ZERO                     # not updated yet: zero output
	var l := g.axes * (p - g.pos)
	var dist := l.length()
	if dist < EPS:
		return g.out
	l /= dist
	var k := 1.0
	if l.z >= 0.0 or g.reach <= dist or 1.0 - absf(l.x) <= g.f0 or 1.0 - absf(l.y) <= g.f4:
		k = 0.0
	var near := 0.0
	if k < 0.5 and g.fc > 0.0 and dist < g.fc and dist / g.fc != 1.0:
		near = pow(1.0 - dist / g.fc, SMOOTH)   # FUN_00100d88(FUN_00100e58(x) * 0.765)
	return g.out * maxf(k, near)


## FUN_001ef180 + FUN_001ef218: a blast at `pos` (negative arguments take the defaults 8, 30, 10).  A blast that starts
## within 0.5 m of another one with more than half its life left is muted.
func add_blast(pos: Vector3, strength := -1.0, life := -1.0, speed := -1.0) -> Blast:
	var b := Blast.new()
	b.pos = pos
	b.strength = 8.0 if strength < 0.0 else strength
	b.life = 30.0 if life < 0.0 else life
	b.speed = 10.0 if speed < 0.0 else speed
	b.left = b.life
	for o: Blast in blasts:
		if o.pos.distance_to(b.pos) < 0.49999997 and o.left / o.life > 0.5:
			b.left = 0.0
	b.grow = b.speed / FPS
	b.u_az = rng.mt_float()
	b.u_el = rng.mt_float()
	blasts.append(b)
	return b


## FUN_001ef368.
static func update_blast(b: Blast, r: GameRng) -> void:
	b.radius += b.grow
	b.u_az = fposmod(b.u_az + r.mt_float() * 0.25, 1.0)
	b.u_el = fposmod(b.u_el + r.mt_float() * 0.25, 1.0)
	var e := b.u_el * 0.099999994                       # FUN_00144690 mode 4: (cos az cos el, sin el, sin az cos el)
	b.dir = Vector3(cos(b.u_az * TAU) * cos(e * TAU), sin(e * TAU), sin(b.u_az * TAU) * cos(e * TAU))
	b.grow *= 0.94
	b.amp = b.strength * b.left / b.life / FPS
	b.left -= TICK
	if b.left <= 0.0:
		b.dead = true


## FUN_001ef4b0: outwards inside the radius, stronger along the bias direction, with less lift.
static func blast_force(b: Blast, p: Vector3) -> Vector3:
	var r := p - b.pos
	var d := r.length()
	if d >= b.radius or d < EPS:
		b.out = Vector3.ZERO
		return b.out
	var n := r / d
	b.out = n * (b.amp * (n.dot(b.dir) + 1.0999999) * 0.5)
	b.out.y *= 0.75
	return b.out


## FUN_001ef5c8 (`EnbuWind`, created in game modes 10 and 0x10 for the fighter of FUN_001d4780; dead code in the arcade:
## neither mode is reached, docs/03 2.3, so only the viewer's `--enbu` runs it): every sample point of the fighter
## (`enbu_points`) that moved faster than 5 m/s since the previous frame starts a 5-frame gust along its motion.
## prev / cur: world matrices of the previous / this frame by engine bone index.
func enbu(prev: Dictionary, cur: Dictionary, points: Array) -> void:
	for pt in points:
		var b: int = pt[0]
		if not prev.has(b) or not cur.has(b):
			continue
		var a: Vector3 = _sample(prev[b], pt[1])
		var c: Vector3 = _sample(cur[b], pt[1])
		var v := c - a
		var speed := v.length() * 60.0
		if v == Vector3.ZERO or speed <= ENBU_MIN_SPEED:
			continue
		v = v.normalized()
		var az := _atan2_turns(v.z, v.x)                # sic: (z, x) and +y, unlike the stage record
		var el := _atan2_turns(v.y, sqrt(v.x * v.x + v.z * v.z))
		add_gust(speed * float(pt[2]) * 0.75, el, az, ENBU_LIFE, el, az, c, absf(el) > STEEP)


## FUN_001ef5c8 sample points by resource fighter id: dual weapons (Maxi, Voldo, Yoshimitsu, Cervantes, Talim, Cassandra,
## 0x1b, 0x1c) sample both weapon bones, Ivy (0xb) their origins, Kilik (0xc) both ends of the staff, the others the tip of
## `buki_1`; the four limb bones 7 / 11 / 15 / 19 always.
static func enbu_points(resource_id: int) -> Array:
	var x := Vector3(1, 0, 0)
	match resource_id:
		4, 5, 0xf, 0x14, 0x16, 0x17, 0x1b, 0x1c:
			return [[21, x, 0.32999998], [22, x, 0.32999998]] + LIMBS
		0xb:
			return [[21, null, 0.5], [22, null, 0.5]] + LIMBS
		0xc:
			return [[21, x, 0.32999998], [21, -x, 0.32999998]] + LIMBS
	return [[21, x, 0.5]] + LIMBS


## FUN_001e8190 with FUN_001b6770 (= the attack record's hit-zone mask, +0x00): matrix slot of the gust origin (bone = slot - 2;
## slot 1 = the root slot).
static func attack_slot(mask: int) -> int:
	if mask & 0x6000000:
		return 1
	if mask & 0x1500000:
		return 0x18 if mask & 0x400000 else 0x17
	if mask & 0x6f0c0:
		return 0x11 if mask & 0x25040 else 0x15
	return 9 if mask & 0x510 else 0xd


## sc3_motion_start (0x1b4710): attack class (fighter + 0x3b68) of a motion's attack record: 3 without weapon zones in the
## mask, else 2 when the level word (+0x4e & 0xbfff) is >= 0x10, else 1; 4 for kind 0x10 with group-0 yaw 0 and |pitch| < 20.
## For the raw clips of --vm=off alone: a bout's class is MotionVM.attack_class's, which also knows resource 0x1c with weapon 0xb
## (class 1) and the flags 0x22 / 0x39 at the start.
static func attack_class(rec: Dictionary) -> int:
	var mask := int(rec["mask"])
	if (mask >> 16) & 0xf0 == 0:
		return 3
	var level := int(rec["level"])
	var v := -1 if level == -1 else ((level & 0xbfff) << 48) >> 48     # as the engine's signed short
	var cls := 2 if v >= 0x10 else 1
	if int(rec["kind"]) & 0x10 and int(rec["yaw0"]) == 0 and absi(int(rec["pitch0"])) < 0x14:
		cls = 4
	return cls


## The wind gust of an attack record (motions glb `extras.sc3_attacks`) when its active window opens (FUN_001b5ed0).
## origins: matrix slot -> world position (slot 1 = root slot, others bone + 2); facing in turns.
func attack_gust_record(rec: Dictionary, facing: float, origins: Dictionary) -> Gust:
	var slot := attack_slot(int(rec["mask"]))
	if not origins.has(slot):
		return null
	return attack_gust(rec["speeds"], int(rec["kind"]) & 0xf, facing, origins[slot], attack_class(rec) == 2)


static func _sample(m: Transform3D, local: Variant) -> Vector3:
	return m.origin if local == null else m * (local as Vector3)


## FUN_001e8190 (attacks; skipped while the wind is off): strength from the largest of three attack-record values
## (+0x08, +0x0e, +0x26) + 100, at most 300, / 15; it lives 6 frames per unit of strength; noise around the direction of the
## attack (+0x34 & 0xf, table 0x42a280) turned by the facing (fighter + 0x43d4, turns); vertical preset when the fighter state
## +0x3b68 is 2 (the VM's bouts: BoutViewer._attack_opens, either fighter's attack).  `origin`: the origin FUN_001b6770's flags select (matrix slots 1, 9, 13, 17, 21, 23, 24 = the root block and the
## bones te_r 7, te_l 11, ashi_r 15, ashi_l 19, buki_1 21, buki_2 22).  The gust moves
## horizontally along the facing: move elevation 0, move azimuth = the facing (the register the code does not set explicitly
## still holds it: 29 of 29 captured attack gusts, model.md 5.6).
func attack_gust(values: Array, dir_index: int, facing: float, origin: Vector3, vertical: bool) -> Gust:
	if not enabled:
		return null
	var top := maxf(maxf(float(values[0]), float(values[1])), float(values[2])) + 100.0
	var s := minf(top, 300.0) * 0.06666666
	var d: Vector2 = ATTACK_DIR[dir_index & 0xf]
	var az := d.y + facing
	return add_gust(s, d.x, az, s * 0.099999994 * 60.0, 0.0, facing, origin, vertical)


static func _sin_turns(x: float) -> float:
	return sin(x * TAU)


static func _atan2_turns(y: float, x: float) -> float:
	return atan2(y, x) / TAU


const EPS := 1e-9


static func _v3(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))
