class_name BodyImpact
extends RefCounted
## The impact of a body, FUN_00280108 [B03; A10 FUN_002806c0] (docs/06-combat-logic.md 8.0.2 "The body's impact"): the falls, slams and
## throws of the motion scripts' commands 2018 / 2019 (set, size, strength, [SE id, [camera shake / 1000]]) and the fighter that flies into a
## wall (StagePush's `wall_hit`).  It makes dust bursts (HitBurst), blades on grass, a blast of the stage wind and hits the breakable
## pieces of the floor; its sound and its shake are BoutSound's and CameraShake's, under the same `silent`.
## Everything stands at one point: the root slot's (1), on the floor below it unless the set has the bit 0x1000; the set's bones only
## repeat it, but for the weapon tips 0x103 / 0x104, whose point the bones after them keep.
## Commands 2008, 2020 and 2021 run the same code with the kinds of their argument, 5 and 7: no script calls them, so their rows are not
## ported.

const COMMANDS := {2018: HitBurst.DUST, 2019: HitBurst.FLASH}   # the kind each ORs into its size argument
const SETS := {0x100: [0x11, 0x15], 0x101: [0x10, 0x14], 0x102: [8, 0xc], 0x105: [0xf, 0x13, 0xe], 0x106: [9, 0xd], 0x108: [0x17, 0x103],
		0x109: [0x18, 0x104], 0x10a: [1, 5, 3, 0x10, 0x14], 0x10b: [7, 0xb, 4]}
const TIPS := [0x103, 0x104]
const OFF_GROUND := 0x1000               # the set's bit: the point stays at the bone's height
const ROOT := 1
const TIP_RESOURCE := 0x12               # the resource id +0x2322 whose kind 8 is at the tip 0x103 whatever the set
const ONCE_RESOURCE := 0x17              # one burst of a row
const WALL_SET := 0x10a
const WALL_SIZE := 100
const WALL_STRENGTH := 50
const FULL := 100                        # sizes below are hundredths, from here on 1.25 + half of what is over
const FLASH_LARGER := [2.0, 1.6999999]   # the kind 8's bursts of the row FLASH_SMOKE
const GRASS := 5                         # the surface class with blades
const BLADES := 4
const BREAK_SE := 0x62                   # the SE id that hits the breakable pieces too
const SE_END := 0x10e
const F_FLAG_OUT := MotionVM.F_FLAGS + 0x33
const F_VALUE_9 := MotionVM.F_VALUES + 2 * 9
const VALUE_NONE := 0x11
const SLOT_SE := 4
const SLOT_SHAKE := 5


## What the impact reaches outside the effects; each may be left out.
class Reach:
	var ground: Callable                   # (x, z) -> Vector2: the floor's height and surface class, (-40, -1) without one
	var tip: Callable                      # (hand) -> Vector3: StagePush.weapon_tip
	var blades: Callable                   # (point, count): GrassPool.spawn
	var blast: Callable                    # (point): the WindLBom, at most one in 60 frames a side


## Whether the impact of fighter `f` does nothing: while its flag 0x33 is set, or its value 9 is 0x11 (a wall's impact asks the flag alone).
static func silent(m: EeMem, f: int, wall := false) -> bool:
	return m.u8(f + F_FLAG_OUT) != 0 or (not wall and m.s16(f + F_VALUE_9) == VALUE_NONE)


## A size or strength argument as its factor.
static func factor(k: int) -> float:
	return EeMem.f(k * 0.0099999998) if k < FULL else EeMem.f((k * 0.0099999998 - 1.0) * 0.5 + 1.25)


## The SE id a command asks for, -1 none.
static func sound(args: PackedInt32Array) -> int:
	if not COMMANDS.has(args[0]) or args.size() <= SLOT_SE:
		return -1
	var id := EeMem.s16v(args[SLOT_SE])
	return id if id >= 0 and id < SE_END else -1


## The shake a command asks for in thousandths of a metre, 0 none.
static func shake(args: PackedInt32Array) -> int:
	return maxi(EeMem.s16v(args[SLOT_SHAKE]), 0) if COMMANDS.has(args[0]) and args.size() == SLOT_SHAKE + 1 else 0


## Whether a command hits the breakable pieces of the floor under the root.
static func breaks(args: PackedInt32Array) -> bool:
	return sound(args) == BREAK_SE


## A command's bursts into `host`: `root` the root slot's point, `resource` the fighter's +0x2322.
static func command(host: CommandFx, args: PackedInt32Array, root: Vector3, resource: int, reach: Reach) -> void:
	if args.size() < SLOT_SE or args.size() > SLOT_SHAKE + 1:
		return
	var set_word := args[1] & 0xffff
	if resource == TIP_RESOURCE and COMMANDS[args[0]] == HitBurst.FLASH:
		set_word = set_word & OFF_GROUND | TIPS[0]
	_burst(host, COMMANDS[args[0]], set_word, args[2] & 0xfff, EeMem.s16v(args[3]), root, resource, reach, Vector3.ZERO)


## The wall's: FUN_00280108(f, 0x110a, 0xf064, 50, 0, 0, 1), `normal` the slam's.
static func wall(host: CommandFx, root: Vector3, resource: int, reach: Reach, normal: Vector3) -> void:
	_burst(host, HitBurst.DUST, WALL_SET | OFF_GROUND, WALL_SIZE, WALL_STRENGTH, root, resource, reach, normal)


static func _burst(host: CommandFx, kind: int, set_word: int, size_word: int, strength_word: int, root: Vector3, resource: int, reach: Reach,
		normal: Vector3) -> void:
	var size := factor(size_word)
	var strength := factor(strength_word)
	var bones: Array = SETS.get(set_word & 0xfff, [set_word & 0xfff])
	var at := root
	var surface := int((reach.ground.call(at.x, at.z) as Vector2).y) if reach.ground.is_valid() else -1   # DAT_00425720 [side]
	for bone: int in bones:
		if bone in TIPS and reach.tip.is_valid():
			at = reach.tip.call(TIPS.find(bone))
		if set_word & OFF_GROUND == 0 and reach.ground.is_valid():
			var floor_at: Vector2 = reach.ground.call(at.x, at.z)
			at.y = floor_at.x
			surface = int(floor_at.y)
		for k in (1 if resource == ONCE_RESOURCE else int(HitBurst.ROWS[kind].times)):
			host.burst(kind, at, size, strength, normal)
		if surface == GRASS and normal == Vector3.ZERO and reach.blades.is_valid():
			reach.blades.call(at, BLADES)
		if reach.blast.is_valid():
			reach.blast.call(at)
		if kind == HitBurst.FLASH:
			for k: float in (FLASH_LARGER.slice(0, 1) if resource == ONCE_RESOURCE else FLASH_LARGER):
				host.burst(HitBurst.FLASH_SMOKE, at, EeMem.f(size * k), EeMem.f(strength * k), normal)
