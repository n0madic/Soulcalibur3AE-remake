class_name CommandFx
extends RefCounted
## The effects of the motion scripts' commands 5000 .. 5023, 6000 .. 6015 and 6027 (docs/formats/motion-commands.md 5 "The effect commands
## 5000 .. 6015"; sc3_cmd_exec's cases, B03 addresses): tasks (FxTask) on the bones of the command's set, in the effect root's
## shared group 2 and the sides' own groups, one host for both fighters.  A case that reads the bone itself sees the
## matrices the command found (`Source.seen`), a task's init and update those of the frame.  Ported:
## * 5000 (set, [time, size, colour]): glitter on the set's first bone (FxStar).
## * 5001 (set, life, size, [height, colour, ALPHA]): the dome (FxDome).
## * 5007 (x, y, z) and 5009 (0, active / 1, radius factor), which no pack calls: the Twister (FxTwister).
## * 5008 (set, life, size): Abyss's aura (FxSwarm.Aura).
## * 5010 (set, [not read]): the explosion (FxBlast).
## * 5012 (set, a puff's life, life, colour, [speed, size, yaw, pitch]): the mist (FxSwarm.Mist).
## * 5015 (set): the lens and the rings (FrameWarp).
## * 5017 (set, yaw, pitch, time, speed, half width, [flags, colour, ALPHA]): the beam (FxBeam).
## * 5019 (set, life, radius, pull, spread, size, [flags 4]): the inhale (FxInhale) toward the opponent.
## * 6000 / 6001 (set, [colour, ALPHA, thickness, radius, growth, speed, life, sheet]): the wave of six cones (FxShapes.Wave).
## * 6002 (set, [colour, speed, life]): the sweat (FxSweat).
## * 6012 (set, [colour, ALPHA, height, rate, far radius, rate, base radius, rate, life, sheet]): the pillar (FxShapes.Pillar).
## * 6014 (set, [size, speed, life]): rocks, dust (FxRocks) and a pillar.
## * 6015 (set, [colour, ALPHA, size, speed, life]): the spark mesh (FxShapes.SparkMesh).
## * 6027 (set, [colour, ALPHA, size, rate]): a tear (FxTear); the dust of 6016 .. 6026 is FighterFx's.
## An argument count below a command's full one leaves the rest at the defaults of its case.  The draws go through one FxDraw in the
## order of the game's ordering table.  libc `rand` is drawn in the order of the game's passes within each group; the lens's
## rings and the hit effects (EffectObjects) draw apart, so in a frame with both the values change hands, the state after it not.

const STAR := 5000
const DOME := 5001
const TWISTER := 5007
const AURA := 5008
const TWISTER_SET := 5009
const BLAST := 5010
const MIST := 5012
const WARP := 5015
const BEAM := 5017
const INHALE := 5019
const WAVE_BONE := 6000
const WAVE_HIT := 6001
const SWEAT := 6002
const PILLAR := 6012
const ROCKS := 6014
const MESH := 6015
const TEAR := 6027

const TICK := 1.0                         # the effect root's dt (+0x3c)
const SHARED := 0                         # the effect root's group 2; the sides' (2 side + 4) follow
const GROUPS := 3
const COLOUR_KEEP := 0xfe                 # the command's default colour
## Table 0x439e50 (an ALPHA register per index); the scripts pass 0, 1 and (6027) 4.
const ALPHAS := {0: FxDraw.ADD, 1: FxDraw.SUB, 4: FxDraw.LIGHT, 5: FxDraw.MIX}
const DEGREE := 0.0027777776              # 1 / 360
const PER_SECOND := 0.016666666           # 1 / 60


## The fighter whose script runs the command.
class Source:
	var fx: FighterFx                       # its ids, bone tables, last frame's matrices and whether it is drawn
	var world: Callable                     # (slot) -> Transform3D: this frame's matrices
	var foe: Callable                       # its opponent's current array, as `seen`
	var side := 0
	var posed := false                      # the command ran with this frame's matrices written

	func _init(of: FighterFx, matrices: Callable, opponent := Callable(), which := 0) -> void:
		fx = of
		world = matrices
		foe = opponent
		side = which

	func slots(k: int) -> Array:
		return FighterFx.set_slots(k, fx.resource_id)

	## The frame before's matrices (the fighter's previous array +0xb98).
	func before(slot: int) -> Transform3D:
		return fx.last_world(slot, world)

	## What a command's own case reads (the current array +0xb94): a fighter's step runs its scripts before its frame's pose; the
	## scripts a hit reaction starts or ends run after it (HitReact.task_2nd) [C capture], as the K.O. replay's stream (KoReplay.play_step).
	func seen(slot: int) -> Transform3D:
		return world.call(slot) if posed else before(slot)


var rng := GameRng.seeded(0):               # libc rand: the host's (BoutViewer)
	set(v):
		rng = v
		warp.rng = v
var ground: Callable                      # (x, z) -> Vector2: x the floor's height (FUN_001c28b0)
var on_mesh := Callable()                 # a spark mesh starts: the host's camera root (BoutCameras.shake_blend)
var camera := Transform3D.IDENTITY
var eye := Vector3.INF                    # the eye the domes and the tears sum themselves (FUN_00135d60); not set: the camera's
var half_tan := 0.5                       # the tangent of half the camera's vertical angle
var warp := FrameWarp.new()
var groups: Array = [[], [], []]          # FxTask
var made := 0                             # tasks made (FxTask.serial)
var twister := {}                         # 'TwisterM' DAT_00540970 (FxTwister) {center, active, radius, changed}, empty while there is none
var twister_turn := Vector2.ZERO          # DAT_004803b4, DAT_004803b8: its spirals' turns, never reset
var drawer := FxDraw.new()
var unported: Array[String] = []          # what the scripts asked for and no case here does


static func place_of(slot_world: Callable, slot: int) -> Vector3:
	return (slot_world.call(slot) as Transform3D).origin


func add(task: FxTask, group := SHARED) -> void:
	task.serial = made
	made += 1
	groups[group].append(task)


func floor_at(p: Vector3) -> float:
	return (ground.call(p.x, p.z) as Vector2).x if ground.is_valid() else 0.0


## FUN_0027fbf8: a burst of BodyImpact, none while HitBurst.MOST live.
func burst(row: int, at: Vector3, size: float, strength: float, wall := Vector3.ZERO) -> void:
	if groups[SHARED].filter(func(t: FxTask) -> bool: return t is HitBurst).size() < HitBurst.MOST:
		add(HitBurst.new(rng, row, at, size, strength, wall))


## 5007's call (FUN_002f17f8): a new point keeps the active byte and the radius factor for the grass, its own whirl starts with 1.
func start_twister(at: Vector3) -> void:
	twister = {center = at, active = twister.get("active", true), radius = twister.get("radius", 1.0), changed = twister.get("changed", false)}
	add(FxTwister.new(at))


## 5009's (FUN_002f18d8), nothing without a Twister.
func _twister_set(which: int, value: int) -> void:
	if twister.is_empty():
		return
	twister.changed = true
	if which == 0:
		twister.active = value & 0xff != 0
	elif which == 1:
		twister.radius = EeMem.half(value)


## A command of the motion VM (args[0] = its id; args.size() is the game's count) of the fighter `who`; true when this host
## runs it.
func command(args: PackedInt32Array, who: Source) -> bool:
	if args.size() < 2:
		return false
	match args[0]:
		STAR:
			_star(args, who)
		DOME:
			_dome(args, who)
		TWISTER:
			if args.size() == 4:
				start_twister(Vector3(EeMem.half(args[1]), EeMem.half(args[2]), EeMem.half(args[3])))
		TWISTER_SET:
			if args.size() == 3:
				_twister_set(args[1], args[2])
		AURA:
			if args.size() == 4:
				for slot: int in who.slots(args[1]):
					add(FxSwarm.Aura.new(self, who.world.bind(slot), EeMem.half(args[2]), EeMem.half(args[3])), 1 + who.side)
		BLAST:
			for slot: int in who.slots(args[1]):
				FxBlast.create(self, who.seen(slot).origin)
		MIST:
			_mist(args, who)
		WARP:
			if args.size() == 2:                              # another count runs nothing
				for slot: int in who.slots(args[1]):
					warp.start(place_of.bind(who.world, slot), who.seen(slot).origin)    # a Callable does not keep `who`
		BEAM:
			_beam(args, who)
		INHALE:
			_inhale(args, who)
		WAVE_BONE, WAVE_HIT:
			_wave(args, who)
		SWEAT:
			_sweat(args, who)
		PILLAR:
			_pillar(args, who)
		ROCKS:
			_rocks(args, who)
		MESH:
			_mesh(args, who)
		TEAR:
			_tear(args, who)
		_:
			return false
	return true


## FUN_002071d0: the colour of code `code` over the case's HSV `base` (hue in sixths of a turn): below 0xc0 a hue of code / 32,
## 0xc0 / 0xc1 no saturation, 0xff the fighter's hue; then FUN_0011aed0 (channels 0 .. 1).  The fixed colours (codes below 0 and
## above 0xff) are in no arcade script.
static func colour_of(code: int, base: Vector4, fighter_id: int) -> Color:
	var h := base.x
	var s := base.y
	if code == FighterSprites.HUE_OWN:
		h = WeaponTrail.HUES[fighter_id] if fighter_id >= 0 and fighter_id < WeaponTrail.HUES.size() else 0.0
	elif code >= FighterSprites.WHITE_FIRST and code <= FighterSprites.COLOUR_KIND:
		s = 0.0
	elif code < FighterSprites.WHITE_FIRST:
		h = code * FighterSprites.HUE_STEP
	var c := WeaponTrail.hsv(h, s, base.z, base.w)
	return Color(minf(c.r, 1.0), minf(c.g, 1.0), minf(c.b, 1.0), c.a)


## FUN_0029d258: the effect set's sprite of a command's sheet argument.
static func sheet_of(k: int) -> int:
	if k >= 1 and k <= 4 or k == 0x24 or k == 0x2e or k == 0x2f:
		return k
	if k >= 5 and k <= 0x18:
		return k + 1
	if k >= 0x1c and k <= 0x23:
		return k - 1
	return {0x19: 0x1a, 0x1a: 0x1a, 0x1b: 0x1b, 0x25: 0x25, 0x26: 0x25, 0x27: 0x25, 0x28: 0x25, 0x29: 0x26, 0x2a: 0x26, 0x2b: 0x27,
			0x2c: 0x2d, 0x2d: 0x2a, 0x32: 0x2b, 0x33: 0x2c}.get(k, 0)


## Argument `i` as a half float, `normal` when the script passes fewer.
static func _half(args: PackedInt32Array, i: int, normal: float) -> float:
	return EeMem.half(args[i]) if args.size() > i else normal


static func _sheet(args: PackedInt32Array, i: int, normal: int) -> int:
	return sheet_of(args[i]) if args.size() > i else normal


func _blend(args: PackedInt32Array, i: int) -> int:
	if args.size() <= i:
		return FxDraw.ADD
	if not ALPHAS.has(args[i]):
		unported.append("%d: ALPHA %d" % [args[0], args[i]])
	return ALPHAS.get(args[i], FxDraw.ADD)


func _star(args: PackedInt32Array, who: Source) -> void:
	var slots := who.slots(args[1])
	if slots.is_empty() or args.size() > 5:
		return
	var colour := Color(0, 0, 1)
	if args.size() > 4 and args[4] != COLOUR_KEEP:
		colour = colour_of(args[4], Vector4(0.0, 0.79999995, 1.0, 1.0), who.fx.fighter_id)
	add(FxStar.new(who.seen(slots[0]).origin, args[2] if args.size() > 2 else 1, _half(args, 3, 0.29999998), colour))


func _beam(args: PackedInt32Array, who: Source) -> void:
	if args.size() < 7 or args.size() > 10:
		return
	var colour := Color.WHITE
	if args.size() > 8 and args[8] != COLOUR_KEEP:
		colour = colour_of(args[8], Vector4(0.0, 1.0, 1.0, 1.0), who.fx.fighter_id)
	var turn := StageAnim.euler(0.0, EeMem.half(args[2]) * DEGREE, EeMem.half(args[3]) * DEGREE)
	var speed := turn * Vector3(EeMem.half(args[5]) * PER_SECOND, 0.0, 0.0)
	for slot: int in who.slots(args[1]):
		add(FxBeam.new(who.seen(slot), who.world.bind(slot), speed, EeMem.half(args[6]), EeMem.half(args[4]),
				args[7] if args.size() > 7 else 0, colour, _blend(args, 9)))


func _wave(args: PackedInt32Array, who: Source) -> void:
	var like := EffectObjects.Piece.new()
	like.colour = Color(1, 1, 1, 0.5)
	like.whole = args[0] == WAVE_BONE
	if args.size() > 2:
		like.colour = colour_of(args[2], Vector4(0.0, 1.0, 1.0, 0.5), who.fx.fighter_id)
		if like.whole:
			like.colour.a *= 0.5
	like.thick = _half(args, 4, 0.5)
	like.radius = _half(args, 5, 1.5)
	like.growth = _half(args, 6, 0.0)
	like.speed = _half(args, 7, 0.0625)
	like.total = _half(args, 8, 20.0)
	like.sprite = _sheet(args, 9, EffectObjects.SPRITE_NORMAL)
	for slot: int in who.slots(args[1]):
		add(FxShapes.Wave.new(who.world.bind(slot), like, _blend(args, 3)))
		like = _copy(like)


static func _copy(p: EffectObjects.Piece) -> EffectObjects.Piece:
	var q := EffectObjects.Piece.new()
	for k: String in ["colour", "whole", "thick", "radius", "growth", "speed", "total", "sprite"]:
		q.set(k, p.get(k))
	return q


func _pillar(args: PackedInt32Array, who: Source) -> void:
	for slot: int in who.slots(args[1]):
		var p := FxShapes.Pillar.new()
		p.bone = who.world.bind(slot)
		if args.size() > 2:
			p.colour = colour_of(args[2], Vector4(0.0, 1.0, 1.0, 1.0), who.fx.fighter_id)
		p.blend = _blend(args, 3)
		p.height = _half(args, 4, 2.0)
		p.rise = _half(args, 5, -0.03)
		p.far = _half(args, 6, 1.25)
		p.spread = _half(args, 7, 0.03)
		p.base = _half(args, 8, 0.0)
		p.widen = _half(args, 9, 0.0)
		p.life = _half(args, 10, 60.0)
		p.sheet = _sheet(args, 11, 0xb)
		add(p)


func _mesh(args: PackedInt32Array, who: Source) -> void:
	var colour := Color(1.0, 0.75, 0.25)
	if args.size() > 2:
		colour = colour_of(args[2], Vector4(0.0, 0.5, 1.0, 1.0), who.fx.fighter_id)
	for slot: int in who.slots(args[1]):
		add(FxShapes.SparkMesh.new(who.world.bind(slot), colour, _blend(args, 3), _half(args, 4, EffectObjects.MESH_SIZE),
				_half(args, 5, EffectObjects.MESH_SPEED), _half(args, 6, EffectObjects.MESH_LIFE)))


## The case passes on every count but only 4 .. 7 make a dome.
func _dome(args: PackedInt32Array, who: Source) -> void:
	if args.size() < 4 or args.size() > 7:
		return
	var tone := FxDome.TONE
	if args.size() > 5 and args[5] != COLOUR_KEEP:
		tone = colour_of(args[5], Vector4(0.0, 0.79999995, 0.79999995, 1.0), who.fx.fighter_id)
	for slot: int in who.slots(args[1]):
		FxDome.create(self, who.world.bind(slot), _half(args, 2, 20.0), _half(args, 3, 2.0), _half(args, 4, 1.0), tone, _blend(args, 6))


func _mist(args: PackedInt32Array, who: Source) -> void:
	if args.size() < 5 or args.size() > 9:
		return
	var tone := Color(0, 1, 0)
	if args[4] != COLOUR_KEEP:
		tone = colour_of(args[4], Vector4(0.0, 0.79999995, 0.79999995, 1.0), who.fx.fighter_id)
	var frames := EeMem.half(args[2])
	# the case reads both angles as whole degrees, though the scripts pass half floats (22944 for 180): 264 degrees
	var turn := StageAnim.rot_y(args[7] * DEGREE if args.size() > 7 else 0.0) \
			* StageAnim.euler(0.0, 0.0, args[8] * DEGREE if args.size() > 8 else 0.0)
	for slot: int in who.slots(args[1]):
		var cloud := FxSwarm.Cloud.new(frames, _half(args, 5, 9.0) * PER_SECOND, _half(args, 6, 1.0) * 0.5, tone)
		add(FxSwarm.Mist.new(who.world.bind(slot), EeMem.half(args[3]), cloud, turn), 1 + who.side)


## Its arguments past the size (flags without 4, angles, colour, ALPHA) are in no arcade script.
func _inhale(args: PackedInt32Array, who: Source) -> void:
	if args.size() < 7 or args.size() > 12:
		return
	if args.size() > 7:
		unported.append("5019: %d arguments" % args.size())
	for slot: int in who.slots(args[1]):
		var sw := FxInhale.Swirl.new(who.world.bind(slot), who.fx.is_shown, rng)
		sw.fx.radius = EeMem.half(args[3])
		sw.fx.pull = EeMem.half(args[4])
		sw.fx.spread = args[5] * DEGREE * 0.5
		sw.fx.size = EeMem.half(args[6])
		if who.foe.is_valid():
			sw.fx.turn = FxInhale.facing(who.seen(slot).origin, (who.foe.call(InhaleFx.SLOT) as Transform3D).origin)
		add(FxInhale.new(EeMem.half(args[2]), sw), 1 + who.side)


func _sweat(args: PackedInt32Array, who: Source) -> void:
	if args.size() > 5:
		return
	var tone := Color(0.0, 0.5, 1.0)
	if args.size() > 2:
		tone = colour_of(args[2], Vector4(0.0, 1.0, 1.0, 1.0), who.fx.fighter_id)
	for slot: int in who.slots(args[1]):
		add(FxSweat.new(who.world.bind(slot), who.before(slot).origin, tone, _half(args, 3, 0.049999997), _half(args, 4, 15.0)))


func _tear(args: PackedInt32Array, who: Source) -> void:
	if args.size() > 6:
		return
	var tone := Color(0.0, 0.5, 1.0)
	if args.size() > 2:
		tone = colour_of(args[2], Vector4(0.0, 1.0, 1.0, 1.0), who.fx.fighter_id)
	var blend := _blend(args, 3) if args.size() > 3 else FxDraw.MIX
	for slot: int in who.slots(args[1]):
		add(FxTear.new(who.seen(slot).origin, tone, blend, _half(args, 4, FxTear.SIZE), _half(args, 5, FxTear.RATE)))


## The one script passes a set with FighterFx.SET_MIDPOINT: the slot of `set_slots` (FUN_0020ce80; the point it gives beside the slot
## is overwritten by each task's init).
func _rocks(args: PackedInt32Array, who: Source) -> void:
	if args.size() > 5:
		return
	var size := _half(args, 2, 0.25)
	var speed := _half(args, 3, 0.099999994)
	var frames := _half(args, 4, 60.0)
	for slot: int in who.slots(args[1]):
		var bone := who.world.bind(slot)
		add(FxRocks.new(bone, size, speed * 0.79999995, frames, Color.WHITE))
		add(FxRocks.Dust.new(bone, size * 0.75, speed, frames, Color.WHITE))
		var p := FxShapes.Pillar.new()
		p.bone = bone
		p.polar = true
		p.sheet = 0x26
		p.blend = FxDraw.MIX
		p.height = size * 0.049999997
		p.rise = size * 0.125
		p.spread = speed * 1.5
		p.widen = speed
		p.life = frames * 0.5
		add(p)


## One pass of the groups; `tint` = StageFx.tint.
func step(tint := Color(0, 0, 0, 0), dt := TICK) -> void:
	warp.tint = tint
	warp.step(dt)
	for g in GROUPS:
		var tasks: Array = groups[g]
		var i := 0
		while i < tasks.size():                               # a task made in the pass runs in it
			var t: FxTask = tasks[i]
			if not t.started:
				t.started = true
				t.start(self)
			if not t.dead:
				t.step(self, dt)
			i += 1
		for t: FxTask in tasks:
			if t.dead:
				t.stop(self)
		groups[g] = tasks.filter(func(t: FxTask) -> bool: return not t.dead)
	if not twister.is_empty():
		twister.changed = false


## The frame's draws with the effect set's `sheets` and `palettes` (WeaponTrail.load_pack) under `parent`.
func draw(parent: Node, sheets: Dictionary, palettes := {}) -> void:
	collect()
	drawer.flush(parent, sheets, palettes)


## The frame's draws into `drawer`; a task made after its group's pass has not run yet.
func collect() -> void:
	drawer.begin(camera, half_tan, eye)
	for tasks: Array in groups:
		for t: FxTask in tasks:
			if t.started:
				t.draw(drawer)


## FUN_002101a8: with side `side`'s fighter its group ends, without one every shared effect.
func clear(side := -1) -> void:
	if side < 0:
		warp.clear()
		twister = {}
	var g := SHARED if side < 0 else 1 + side
	for t: FxTask in groups[g]:
		t.stop(self)
	groups[g] = []


func clear_all() -> void:
	clear()
	for s in GROUPS - 1:
		clear(s)
