class_name FightStart
extends RefCounted
## Fighter start positions of a bout: a port of FUN_001aef88 (docs/06-combat-logic.md 2.3; A10 addresses, identical in B03).
##
## The stage start record (table 0x423020, one row per stage id) gives an angle and a centre; in round 1 the fighters stand
## HALF metres either side of the centre along `angle + 0.5` turn and face each other.  Later rounds start around the previous
## round's midpoint of the two fighters, clamped to `rx` / `rz` (0.1 m) from the centre, lined up through it.  The caller puts
## the fighter on the floor: the engine takes the highest of three floor probes 0.1 m around (x, z) on the collision table
## (FUN_001c2980, start_floor), 0 below -0.5.
## Angles are in turns; positions are Godot Vector3 in the world frame (the engine's coordinates map one to one), y = 0.

const HALF := 1.6999999                 # 0x3fd9999a: half distance between the fighters
const HALF_SPECIAL := 1.3599998         # DAT_00419d1c = 1 or 2
const HALF_ARG := [0.48, 0.79999995, 1.5, 2.5]     # distance argument 0..3
const FAR := 30.0                       # |x| or |z| beyond: x = -side * half, z = 0
const PROBE := 0.1                      # floor probe radius (FUN_001c2980)
const FLOOR_MIN := -0.5                 # a lower floor reads as 0
const BACK_TURNED := 0.5                # battle rule 0x4f of the side (BattleRules)
## Facing offsets by the facing argument 1..6 (P1, P2), DAT_00523790 / 94.
const FACING_ARG := [Vector2.ZERO, Vector2(0, 0.25), Vector2(0.25, 0), Vector2(0, 0.5), Vector2(0.5, 0), Vector2(0, -0.25),
	Vector2(-0.25, 0)]
## First a4 slot of each stage id (s16[56] at 0x42a438): slot = base + 7 * layout (docs/04-content-tables.md 3.1).
const STAGE_BASE := [0, 14, 40, 54, 74, 88, 102, 116, 130, 150, 176, 202, 216, 236, 250, 270, 284, 310, 324, 344, 358, 372, 386,
	400, 414, 428, 442, 474, 488, 508, 522, 536, 550, 564, 578, 592, 606, 626, 640, 660, 674, 688, 702, 710, 718, 726, 734, 742,
	750, 764, 778, 792, 806, 814, 822, 830]
## Layouts per stage id (s16[56] at 0x42a4a8; 0 = unused id).
const STAGE_LAYOUTS := [1, 3, 1, 2, 1, 1, 1, 1, 2, 3, 3, 1, 2, 1, 2, 1, 3, 1, 2, 1, 1, 1, 1, 1, 1, 1, 4, 1, 2, 1, 1, 1, 1, 1, 1, 1,
	2, 1, 2, 1, 1, 1, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 0, 0, 0, 0]
const LABYRINTH := 16                   # stage 16 layouts 1 / 2 use rows LABYRINTH_ROW + layout
const LABYRINTH_ROW := 0x25
## Stage start records (0x423020, 0x14 bytes): angle (turns), centre x, centre z, radius x, radius z (<= 0: circle of radius x).
const STAGE_START := [
	[0.0, 0.0, 0.0, 0.1, 0.1], [-0.25, 0.0, 0.0, 0.1, 0.1], [0.375, 0.0, 0.0, 0.1, 0.1], [0.5, 0.0, 0.0, 0.1, 0.1],
	[0.5, 0.0, 0.0, 0.1, 0.1], [0.5, 0.0, 0.0, 0.1, 0.1], [0.5, 0.0, 0.0, 0.1, 0.0], [0.5, 0.0, 0.0, 0.1, 0.1],
	[0.25, 0.0, 0.0, 0.1, 0.1], [0.0, 0.0, 0.0, 0.1, 0.1], [0.5, 0.0, 0.0, 0.1, 0.1], [0.5, 0.0, 0.0, 0.1, 0.0],
	[0.5, 0.0, 0.0, 0.1, 0.1], [0.0, 0.0, 0.0, 0.1, 0.1], [0.52777779, 0.0, 0.0, 0.1, 0.1], [0.33333334, 0.0, 0.0, 0.1, 0.0],
	[0.5, 0.0, 0.0, 0.1, 0.1], [0.5, 0.0, 0.0, 0.1, 0.0], [0.5, 0.0, 0.0, 0.1, 0.1], [0.5, 0.0, 0.0, 0.1, 0.0],
	[0.5, 0.0, 0.0, 0.1, 0.0], [0.0, 0.0, 0.0, 0.1, 0.0], [0.5, 0.0, 0.0, 0.1, 0.0], [0.0, 0.0, 0.0, 0.1, 0.0],
	[0.0, 0.0, 1.0, 0.1, 0.0], [0.5, 0.0, 0.0, 0.1, 0.0], [0.5, 0.0, 0.0, 0.1, 0.0], [0.5, 0.0, 0.0, 0.1, 0.0],
	[0.5, 0.0, 0.0, 0.1, 0.0], [0.0, 0.0, 0.0, 0.1, 0.0], [0.5, 0.0, 0.0, 0.1, 0.0], [0.0, 0.0, 0.0, 0.1, 0.0],
	[0.0, 0.0, 0.0, 0.1, 0.0], [0.0, 0.0, 0.0, 0.1, 0.0], [0.0, 0.0, 0.0, 0.1, 0.0], [0.5, 0.0, 0.0, 0.1, 0.0],
	[0.5, 0.0, 0.0, 0.1, 0.0], [0.5, 0.0, 0.0, 0.1, 0.0], [0.5, 0.0, 0.0, 0.1, 0.1], [0.25, 0.0, 0.0, 0.1, 0.1],
]


## Stage id and layout of an a4 slot (the container slot of `stage_NNNN.glb`), Vector2i(-1, -1) for other slots.
static func stage_of_slot(slot: int) -> Vector2i:
	for id in STAGE_BASE.size():
		var d: int = slot - STAGE_BASE[id]
		if d >= 0 and d % 7 == 0 and d / 7 < STAGE_LAYOUTS[id]:
			return Vector2i(id, d / 7)
	return Vector2i(-1, -1)


## The stage id and layout of a stage glb named stage_NNNN (its a4 slot), Vector2i(-1, -1) for another file.
static func stage_of_path(path: String) -> Vector2i:
	var n := path.get_file().get_basename().trim_prefix("stage_")
	return stage_of_slot(n.to_int()) if path.get_file().begins_with("stage_") and n.is_valid_int() else Vector2i(-1, -1)


## The record `place` takes for a row of -1, a stage the table holds none for: the usual one (angle 0.5, centre at the origin, a circle of
## 0.1 m), which puts the fighters HALF metres either side of the origin along x, facing each other.  FUN_001aef88 does not bound the
## stage id, so the game reads other tables' bytes as the records of the ids 40, 41 and 48 .. 51 (the console-only arenas, no arcade
## path reaches them, docs/04 3.2): there is nothing to port, and an arbitrary centre would only put the fighters off the arena.
const DEFAULT_START := [0.5, 0.0, 0.0, 0.1, 0.0]

## Row of the stage start table for a stage id and layout (FUN_001aef48), -1 when the stage has none (place(-1) is the fallback).
static func start_row(id: int, layout := 0) -> int:
	var row := LABYRINTH_ROW + layout if id == LABYRINTH and layout > 0 else id
	return row if id >= 0 and row < STAGE_START.size() else -1


## Engine atan2 in turns (FUN_00100c28(y, x)).
static func atan2_turns(y: float, x: float) -> float:
	return VuTrig.atan_t(EeMem.f(y), EeMem.f(x))


## Start placement of both sides (FUN_001aef88): [{pos, facing}, {pos, facing}] for P1 and P2, pos.y = 0 (put on the floor
## by the caller).  first = round 1 or game mode 7 / 8; prev_mid = the fighters' midpoint (x, z) at the end of the previous
## round; distance / facing_arg = -1 for the defaults; special = DAT_00419d1c is 1 or 2; back_turned = battle rule 0x4f.
static func place(row: int, first := true, prev_mid := Vector2.ZERO, distance := -1, facing_arg := -1, special := false,
		back_turned := [false, false]) -> Array:
	var s: Array = STAGE_START[row] if row >= 0 and row < STAGE_START.size() else DEFAULT_START
	var c := Vector2(s[1], s[2])
	var o := Vector2.ZERO
	var a := 0.0
	if first:
		a = s[0]
	else:
		o = prev_mid - c
		if s[4] > 0.0:              # ellipse rx, rz
			var q := Vector2(o.x / s[3], o.y / s[4])
			if q.length() > 1.0:
				q /= q.length()
			o = Vector2(q.x * s[3], q.y * s[4])
		elif o.length() > s[3]:     # circle rx
			o *= s[3] / o.length()
	a += 0.5 - atan2_turns(o.x, o.y) if o != Vector2.ZERO else 0.5
	var d: float = HALF_SPECIAL if special else HALF
	if distance >= 0 and distance < HALF_ARG.size():
		d = HALF_ARG[distance]
	var dir := Vector2(cos(a * TAU), sin(a * TAU)) * d
	var off: Vector2 = FACING_ARG[facing_arg] if facing_arg > 0 and facing_arg < FACING_ARG.size() else Vector2.ZERO
	var out := []
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var p := c + o + side * dir
		if absf(p.x) > FAR or absf(p.y) > FAR:
			p = Vector2(-side * d, 0.0)
		var facing := 0.25 - a + 0.5 * i + (off.x if i == 0 else off.y)
		if back_turned[i]:
			facing += BACK_TURNED
		out.append({"pos": Vector3(p.x, 0.0, p.y), "facing": facing})
	return out


## FUN_001aef88's put of one side (its loop's body around the position): the flags 0x33 / 0x31 / 0x32 / 0x34 off (ring out,
## the water, the K.O. pose and 0x34: RoundFlow.ROUND_FLAGS, sc3_set_flag mode 0xf), then FUN_001e3330 (FighterMotion.put and
## the facing).  Regression: the port's placement put the fighter without the flags; a round that skips the phases 4 / 5
## (training: RoundFlow._round_flags_off never runs) kept flag 0x32 of a ring out, the stance's script took its ring-edge
## branch on the next frame, read the last round's pose (point 21 over the sea, query 0x7d2) and fell back to the ring-out
## spot every round.  [C code]
static func put_side(vm: MotionVM, f: int, pos: Vector3, facing: float) -> void:
	for fl in RoundFlow.ROUND_FLAGS:
		vm.set_flag(f, fl, 0, 0xf)
	FighterMotion.put(vm.m, f, pos, facing)


## Godot yaw (radians about +Y) of an engine facing: the root's Z axis (sin, 0, cos) of 2 pi facing.
static func yaw(facing: float) -> float:
	return facing * TAU


## The start floor under p (FUN_001aef88): FUN_001c2980 with radius PROBE and mode 0 on the stage's collision table
## (StagePush.floor3: per probe the first floor polygon of the (x, z) cell, not ring-out or water); below FLOOR_MIN, or no
## floor, reads as 0.
static func start_floor(floors: StagePush, p: Vector3) -> float:
	var y := floors.floor3(p.x, p.z, PROBE, 0)
	return y if y >= FLOOR_MIN else 0.0


## A stage push holding only the stage's collision `table` (its floor queries), for placing the fighters before a bout runs;
## without a table the floor queries answer FUN_001bea68's (0 inside +-15 m).
static func table_floors(table: PackedByteArray) -> StagePush:
	var sp := StagePush.new(MotionVM.new())
	if not table.is_empty():
		sp.load_table(table, FighterMotion.STAGE_TABLE_AT)
	return sp
