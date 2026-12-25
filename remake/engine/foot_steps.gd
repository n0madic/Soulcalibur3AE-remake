class_name FootSteps
extends RefCounted
## The fighters' steps on the floor: a port of the music manager's foot part (A10, struct 0x425be0; docs/06-combat-logic.md
## 8.0.10): FUN_001bcce0 (the world step, before the ground pass) measures the ankles (slots 21 / 17) over the root (+0x100 + side
## x 8, less 0.13 x the hip scale +0x194) and their moves (+0x40 + side x 0x20); FUN_001bdbc8 (in the follow FUN_001e60b0) sums
## the slid distance and past 0.4 m kicks dust at the ankles and plays SE 0x67 (SE_SLIDE) once until the fighter stops;
## FUN_001bcef0 (after the world task) runs each foot's contact state FUN_001bce30 (lifted above the resource's threshold
## DAT_00425a98[0] mm -> 4, landed below [1] mm -> 1, with hysteresis) while the fighter stands (flag 0x16, not 0x13) and its
## body point 0x25 is over 0.3 m above both ankles' floors: a landing plays the stage step FUN_0027b040(foot, surface, 0x5e) (stage bank entry
## 19 surface + (frames since the side's last step < 8), 19 surface + foot + 1 with value 10 = 1) and kicks the floor dust
## FUN_0029e558 at the ankle (on grass, surface 5, also a blade of the particle pool "Grass" FUN_002813a8, engine/grass_pool.gd, every other
## frame: not ported, its texture source unresolved).  The
## events go to the caller (sound requests of the stage bank, the dust's smokes for FighterFx.spawn).  On stage 15 from layout
## 8 the hands, elbows, knees and head kick dust on surface 10 too.  FUN_002811b8 (the grass) is empty in the arcade build.
## FUN_00281d30 [B03 0x281778] (the feet task, after the steps) runs the tip of the weapon in an active attack (`weapon`): over
## grass it throws up blades, and the four longest arms (Ivy, Kilik, Nightmare, Astaroth) strike sparks and a sound off a wall.
## Under the K.O. replay's freeze the fighters' own tasks run all three on the restored matrices (`replay_frame`).
## Each dust kick is the K.O. replay's record 5 first (FUN_00284370: the side, the slot's bit 0, the surface; `on_replay`);
## its playback FUN_002843f0 kicks FUN_0029e558 at slot 0 / 1 by that bit (`replay`) [quirk: not at the recorded slot].

const MGR := 0x425be0
const SETUP_ZEROS := [0x158, 0x160, 0x168, 0x170, 0x178, 0x180, 0x188, 0x1a8, 0x1b0, 0x200]   # + side x 4, FUN_001bca58
const RING_RESET := [[0x1b8, 0], [0x1c0, 3], [0x1c8, 0], [0x1d0, 0]]   # + side x 4: FUN_001bcb90
const FEET := [21, 17]                    # DAT_004c2f00: the ankles
const BODY := [0x25, 0x26]                # the probes 0x424b30 / 0x424b50: 0.1 m either side of slot 2
const LIFT := [[15, 10], [15, 10], [15, 10], [15, 10], [15, 10], [65, 62], [15, 10], [15, 10], [15, 10], [15, 10], [15, 10],
		[15, 10], [15, 10], [15, 10], [35, 30], [15, 10], [15, 10], [15, 10], [25, 20], [15, 10], [15, 10], [15, 10], [15, 10],
		[15, 10], [15, 10], [15, 10], [15, 10], [15, 10], [15, 10], [15, 10], [15, 10], [15, 10], [25, 20], [15, 10], [35, 30],
		[30, 25], [15, 10], [15, 10], [15, 10], [35, 30], [15, 10], [15, 10], [15, 10], [15, 10], [15, 10], [15, 10], [15, 10],
		[15, 10], [15, 10], [15, 10]]   # DAT_00425a98: per resource id (lift, land) in mm
const STAGE15_POINTS := [[7, 11], [9, 13], [8, 12], [16, 20], [5, 4]]   # DAT_00425b98
const STEP := 0x5e
const SLIDE_SE := 0x67
const SLIDE_RUN := 0.39999998
const SURF_GRASS := 5                    # FUN_002813a8: the "Grass" particle pool (kind 4)
const SURF_SPECIAL := 10
const DOWN := 0.29999998
const MM := 0.0009999999
const ATTACKING := 0x1b                  # the fighter's flag of an active attack (+0x238b)
const TIP_LOW := 0.34999996              # the weapon's tip counts as in the grass under this height
const TIP_BLADES := 4
const TIP_EVERY := 10                    # frames that must pass between two of its blades' or wall sounds' starts
const WALL_SE := {0xb: 0x32, 0xc: 0x34, 0x11: 0x33, 0x12: 0x33}   # by resource id (+0x2322): DAT_00464c70 of Ivy's, Kilik's, Nightmare's and Astaroth's
const WALL_SKIP := 0xf                   # the surface class the tip's segment passes
const WALL_QUIET := [0xc, 0xe]           # ... and a hit on ring-out or class 14 does nothing
const DUST_BUSY := 9                     # FUN_0029e558: 9 < DAT_00469638 draws whether to skip the dust
const DUST_FULL := 0x13                  # 0x13 < DAT_00469638 ends it

var vm: MotionVM
var m: EeMem
var push: StagePush
var frame := 0                            # DAT_00399590: once a game frame (`tick`)
var last_step := [-100, -100]             # DAT_00464e18: the frame of the side's last step
var tips := [Vector3.ZERO, Vector3.ZERO]  # DAT_0053c910: each side's weapon tip a frame ago (on the floor where it was over grass)
var tip_grass := [-100, -100]             # DAT_00465cc0: the frame of its last blades,
var tip_wall := [-100, -100]              # DAT_00465cb8: and of its last touch of a wall
var events: Array = []                    # each {fighter, kind ...}: [{kind: "sound", index, foot, surface} | {kind: "slide_sound" | "wall_sound", id, volume}
                                          # | {kind: "dust", smokes: [...]} | {kind: "grass", at, n} | {kind: "wall_sparks", at}]
var prev_pos := {}                        # fighter -> {slot: its origin a frame ago} (the previous matrix array +0xb98 of FUN_0029e558)
var on_replay := Callable()               # (record): FUN_00284370's record of the K.O. replay's stream (KoReplay.event)
var smokes: FighterFx                     # the host's smoke pool (FUN_0029f158, its count DAT_00469638): the dust goes there
                                          # as it is drawn; null: the events carry the smokes
var older_pos := {}                       # the same a frame earlier: what a script's dust sees before its frame's pose
const SCRIPT_DUST := 2007                 # the motion command, and its slots DAT_004d5a78 [B03]
const SCRIPT_SLOTS := [1, 5, 9, 13, 16, 17, 20, 21]
const TRACKED := [1, 4, 5, 7, 8, 9, 11, 12, 13, 16, 17, 20, 21]   # the slots the dust reads


func _init(machine: MotionVM, stage_push: StagePush) -> void:
	vm = machine
	m = machine.m
	push = stage_push
	StagePush.map_globals(m)


## The floor under (x, z): the collision table's (FUN_001c28d8), the flat floor 0 without one; [height, polygon].
func _floor(x: float, z: float) -> Array:
	return push.floor_query(x, z, 0) if push.loaded(StagePush.LOADED_FLOOR) else [0.0, 0]


func _mgr() -> int:
	return MotionVM.g(MGR)


## FUN_001bca58 [B03 0x1bca30] (the stage set-up's, RoundFlow.stage_setup; `f1` / `f2` P1 / P2) per side: both feet on the ground
## (+0x110 + side x 8), the hip scales (+0x190 + side x 8: the pose object's +0x3c0 / +0x3c4), +0x138 = 8 (the surface the slide
## tests for 7), +0x1a0 = 1.0, +0x1f8 = -1 and the words SETUP_ZEROS cleared; then the ankles' last positions (+0x00 + side x 0x20:
## slots 21 / 17's translations of the current matrix array, w kept) and FUN_001bcb90's ring-edge levels (+0x1b8 = 0, +0x1c0 = 3,
## +0x1c8 / +0x1d0 = 0 per side, StagePush._ring_levels).  Words outside the mapped memory are skipped.  [C code]
static func stage_setup(mem: EeMem, f1: int, f2: int) -> void:
	var mgr := MotionVM.g(MGR)
	if not mem.has(mgr, 0x208):
		return
	for side in 2:
		var f := f1 if side == 0 else f2
		var mapped := mem.has(f + 0x1540, 8)
		for k in 2:
			mem.w32(mgr + 0x110 + side * 8 + 4 * k, 1)
		mem.w32(mgr + 0x138 + side * 4, 8)
		mem.wf(mgr + 0x190 + side * 8, mem.f32(f + 0x1540) if mapped else 0.0)
		mem.wf(mgr + 0x194 + side * 8, mem.f32(f + 0x1544) if mapped else 0.0)
		mem.wf(mgr + 0x1a0 + side * 4, 1.0)
		mem.w32(mgr + 0x1f8 + side * 4, -1)
		for o in SETUP_ZEROS:
			mem.w32(mgr + o + side * 4, 0)
		for k in 2:
			var src: int = f + WorldStep.ARRAYS + WorldStep.SLOT * int(FEET[k]) + 0x30
			if mem.has(f + 0xb90, 4):
				src += mem.s32(f + 0xb90) * WorldStep.ARRAY_STRIDE
			if mem.has(src, 12):
				for c in 3:
					mem.w32(mgr + side * 0x20 + 0x10 * k + 4 * c, mem.u32(src + 4 * c))
		for e in RING_RESET:
			mem.w32(mgr + e[0] + side * 4, e[1])


## FUN_001bcce0.
func measure(f: int) -> void:
	var side := m.s8(f + 0x22c0) & 1
	var a := _mgr() + side * 8
	var root_y := m.f32(f + MotionVM.F_POS + 4)
	var off := StageAnim.chop(m.f32(a + 0x194) * EeMem.f(0.13))
	var r := push.xf(f, 21).origin
	var l := push.xf(f, 17).origin
	m.wf(a + 0x100, StageAnim.fpu_add(StageAnim.fpu_add(r.y, -root_y), -off))      # the EE's FPU cuts the bits it drops
	m.wf(a + 0x104, StageAnim.fpu_add(StageAnim.fpu_add(l.y, -root_y), -off))
	var root := push.xf(f, 1).origin
	m.wf(_mgr() + side * 4 + 0x130, StageAnim.fpu_add(root.y, -float(_floor(root.x, root.z)[0])))
	var p := _mgr() + side * 0x20
	for k in 2:
		var now := r if k == 0 else l
		var old := Vector3(m.f32(p + 0x10 * k), m.f32(p + 0x10 * k + 4), m.f32(p + 0x10 * k + 8))
		for c in 3:
			m.wf(p + 0x40 + 0x10 * k + 4 * c, StageAnim.chop_add(now[c], -old[c]))     # FUN_00102e18 [B03]: VU0
			m.wf(p + 0x10 * k + 4 * c, now[c])


## FUN_001bce30: the foot's contact state; 3 lifted, 2 landed, 0 else.
func foot_state(f: int, k: int) -> int:
	var side := m.s8(f + 0x22c0) & 1
	var res := m.s16(f + 0x2322)
	var lim: Array = LIFT[res] if res >= 0 and res < LIFT.size() else LIFT[0]
	var h := m.f32(_mgr() + 0x100 + (side * 2 + k) * 4)
	var at := _mgr() + 0x110 + side * 8 + 4 * k
	var old := m.s32(at)
	if float(lim[0]) * MM < h:
		m.w32(at, 4)
		return 3 if old == 1 else 0
	if h < float(lim[1]) * MM:
		m.w32(at, 1)
		return 2 if old == 4 else 0
	return 0


## FUN_0027b040 for the steps (0x5e): the stage-bank entry and the side's last step frame.
func step_index(f: int, k: int, surface: int, kind := STEP) -> int:
	var side := m.s8(f + 0x22c0) & 1
	var before: int = last_step[side]
	last_step[side] = frame
	if m.s16(f + MotionVM.F_VALUES + 20) == 1:
		kind = 0x5f
	if kind == 0x5f:
		return surface * 19 + k + 1
	return surface * 19 + int(frame - before < 8)


## FUN_001bdbc8 (from the follow): the slide's dust and sound.
func slide(f: int) -> void:
	var side := m.s8(f + 0x22c0) & 1
	var acc := MotionVM.g(0x425bc0) + 4 * side
	var flag := MotionVM.g(0x425b90) + 4 * side
	var moved := m.f32(f + 0x438c)
	if m.f32(acc) > SLIDE_RUN and m.u8(f + 0x23a4) == 0:
		var pts := [17, 21]                           # DAT_00425ba8: 17, 21, then 5, 1, 9 on surface 7 (+0x425bb0 = 5, else -1)
		if m.s32(_mgr() + 0x138 + 4 * side) == 7:
			pts += [5, 1, 9]
		var smokes := []
		for p in pts:
			smokes += dust(f, p, m.s32(_mgr() + 0x120 + (side * 2 + (p & 1)) * 4))
		events.append({fighter = f, kind = "dust", smokes = smokes})
		if m.s32(flag) == 0:
			events.append({fighter = f, kind = "slide_sound", id = SLIDE_SE, volume = 0.59999996})
			m.w32(flag, 1)
		m.wf(acc, 0.0)
		moved = m.f32(f + 0x438c)
	if moved < 0.01 and m.s32(flag) != 0:
		m.w32(flag, 0)
		m.wf(acc, 0.0)
		moved = m.f32(f + 0x438c)
	m.wf(acc, EeMem.f(m.f32(acc) + moved))
	m.wf(f + 0x438c, 0.0)


## FUN_001bcef0.  The height test reads the body probe 0x25 alone, over the floor of each foot; 0x26 only tells which of the two is
## higher.  Regression: it held 0x26 against the left foot's floor, and a fighter on his side lost the step (stats_slams1).
func contacts(f: int) -> void:
	push.root_floor(f, 1)
	var side := m.s8(f + 0x22c0) & 1
	var a := push.point(f, BODY[0])
	var b := push.point(f, BODY[1])
	m.w32(_mgr() + side * 4 + 0x158, m.u8(f + 0x2374))
	m.w32(_mgr() + side * 4 + 0x160, 0)
	m.w32(_mgr() + side * 4 + 0x178, int(a.y < b.y))
	var floors := [push.root_floor(f, 0x15), push.root_floor(f, 0x11)]
	var stand := m.u8(f + MotionVM.F_FLAGS + 0x12)
	if m.u8(f + MotionVM.F_FLAGS + 0x16) != 0 and m.u8(f + MotionVM.F_FLAGS + 0x13) == 0 and a.y - float(floors[0]) > DOWN \
			and a.y - float(floors[1]) > DOWN:
		for k in 2:
			var surface := m.s32(_mgr() + 0x120 + side * 8 + 4 * k)
			if foot_state(f, k) == 2:
				events.append({fighter = f, kind = "sound", index = step_index(f, k, surface), foot = k, surface = surface})
				var p: Vector3 = push.xf(f, FEET[k]).origin
				if p.y - float(floors[k]) < DOWN:              # the ankle near the floor: the dust (and on grass the blades)
					if surface == SURF_GRASS and frame & 1:          # FUN_002813a8(point, 1): one blade of the pool "Grass"
						var res := m.s16(f + 0x2322)
						var lift: Array = LIFT[res] if res >= 0 and res < LIFT.size() else LIFT[0]
						events.append({fighter = f, kind = "grass", at = Vector3(p.x, p.y - float(lift[0]) * 0.0009999999, p.z)})
					events.append({fighter = f, kind = "dust", smokes = dust(f, FEET[k], surface)})
	m.w32(_mgr() + side * 4 + 0x170, stand)
	if vm.gs32(0x419c8c) == 0xf and vm.gs32(0x419c90) > 7:
		if frame & 1 == 0:
			for p in STAGE15_POINTS[(frame >> 1) % 5]:
				var q: Vector3 = push.xf(f, p).origin
				var fq := _floor(q.x, q.z)
				if q.y < 0.17999999 and fq[1] != 0 and push._surface(fq[1]) & 0x1f == SURF_SPECIAL:
					events.append({fighter = f, kind = "dust", smokes = dust(f, p, SURF_SPECIAL)})
		else:
			for k in 2:
				if m.s32(_mgr() + 0x120 + side * 8 + 4 * k) == SURF_SPECIAL and push.xf(f, FEET[k]).origin.y - float(floors[k]) < DOWN:
					events.append({fighter = f, kind = "dust", smokes = dust(f, FEET[k], SURF_SPECIAL)})


## FUN_00281d30 for fighter `f`.  The tip (StagePush TIPS of hand 0 by the resource id, in slot 23's frame) of an active attack:
## under TIP_LOW it goes onto the floor below it, and grass there throws up TIP_BLADES blades, more than TIP_EVERY frames after
## the last ones; the arms of WALL_SE cast slot 23 .. tip against the walls of the grid column of the tip a frame ago: every frame
## of a hit strikes sparks at the wall (FUN_002aad18), and one more than TIP_EVERY frames after the last hit sounds [C code].
func weapon(f: int) -> void:
	var side := m.s8(f + 0x22c0) & 1
	var res := mini(m.s16(f + 0x2322), 0x30)
	if not m.has(StagePush.g(StagePush.TIPS), 0x10):   # no stage push has set its tables
		return
	var hand := push.xf(f, 23)
	var tip := StageAnim.vu_point(hand, m.v3(StagePush.g(StagePush.TIPS) + 0x10 * res))
	if m.u8(f + MotionVM.F_FLAGS + ATTACKING) != 0:
		if tip.y < TIP_LOW:
			var surface := 0                                  # FUN_001bf720
			if push.loaded(StagePush.LOADED_FLOOR):
				var under := push.floor_query(tip.x, tip.z, 0)
				tip.y = under[0]
				surface = push._surface(under[1]) if under[1] != 0 else -1
			else:
				tip.y = 0.0 if absf(tip.x) <= 15.0 and absf(tip.z) <= 15.0 else StagePush.NONE
			if surface == SURF_GRASS and frame - int(tip_grass[side]) > TIP_EVERY:
				events.append({fighter = f, kind = "grass", at = tip, n = TIP_BLADES})
				tip_grass[side] = frame
		if WALL_SE.has(res):
			var hit := push.cast(push.column((tips[side] as Vector3).x), hand.origin, tip, false, WALL_SKIP, WALL_SKIP)
			if int(hit[0]) > 0 and not push._surface(push._poly(hit[0])) in WALL_QUIET:
				if frame - int(tip_wall[side]) > TIP_EVERY:
					events.append({fighter = f, kind = "wall_sound", id = WALL_SE[res], volume = 1.0})
				events.append({fighter = f, kind = "wall_sparks", at = hit[1]})
				tip_wall[side] = frame
	tips[side] = tip


## The fighters' 1ST tasks (B03 0x1d7288) under the K.O. replay's freeze: each fighter's ankles, steps and weapon on the matrices
## the playback restored, and the frame counted.
func replay_frame(fs: Array) -> void:
	for f in fs:
		measure(f)
		contacts(f)
		weapon(f)
	tick(fs)


## FUN_0029e558 at slot `slot`: smokes at the floor under it, moving with the fighter's air move (+0x4520) less the slot's move
## since last frame, count int(|v| s / 0.035) + 1 with s = 0.625 + weight / 400 (kg, at most 400), each 0.625 x slower,
## 0.75 x smaller and fainter (FUN_0029f158: size 0.1 s, life 60; one smoke 0.6 alpha, two 0.8).  The draws are libc rand's:
## with more than 9 smokes alive a draw of 0.5 or more skips the dust, every smoke after the first turns its velocity by
## (r - 0.5) / 8 turn, then the smoke is made (its constructor draws); more than 19 alive end it [C: A10 0x29e5d8 / 0x29ed50].
func dust(f: int, slot: int, surface: int, before := prev_pos) -> Array:
	if on_replay.is_valid():                              # FUN_00284370 (while recording)
		on_replay.call([KoReplay.EV_DUST, m.u8(f + 0x22c0) & 1, slot & 1, surface & 0xff])
	if smokes and smokes.smoke.size() > DUST_BUSY and vm.rng.libc_float() >= 0.5:
		return []
	var cur := push.xf(f, slot).origin
	var prev: Vector3 = (before.get(f, {}) as Dictionary).get(slot, cur)
	var floor_y := float(_floor(cur.x, cur.z)[0])
	var base := Vector3(cur.x, floor_y, cur.z)
	var v := Vector3(m.f32(f + 0x4520) - (cur.x - prev.x), m.f32(f + 0x4524) - (cur.y - prev.y), m.f32(f + 0x4528) - (cur.z - prev.z))
	var info := m.u32(f + 0x234c)
	var kg := minf(float(m.s16(info + 4)) if info != 0 and m.has(info + 4, 2) else 65.0, 400.0)
	var s := EeMem.f(kg * 0.0025 + 0.625)
	var size := EeMem.f(s * 0.099999994)
	var n := (int(v.length() * s / 0.034999996) + 1) & 0xff
	var alpha := 1.0
	if n < 2:
		alpha = 0.59999996
	elif n == 2:
		alpha = 0.79999995
	var out := []
	var k_size := 1.0
	for i in n:
		var vi := v * s
		if i != 0:
			vi = Basis(Vector3.UP, (vm.rng.libc_float() - 0.5) * 0.125 * TAU) * vi
		if smokes:
			smokes.spawn(size * k_size, 60.0, base, vi, Color(1, 1, 1, alpha), surface)
			if smokes.smoke.size() > DUST_FULL:
				break
		else:
			out.append({s = size * k_size, life = 60.0, p = base, v = vi, colour = Color(1, 1, 1, alpha), surface = surface})
		s *= 0.625
		k_size *= 0.75
		alpha *= 0.75
	return out


## FUN_00280750 [B03] (command 2007 of fighter `f`): dust at eight slots on the surface under the root (DAT_00425720 [side]).  A script
## runs before its frame's pose, so the current array is the last frame's and the previous one that before (`posed`: it ran after it).
func script_dust(f: int, posed: bool) -> void:
	var surface := StagePush.surface_under(m, m.s8(f + 0x22c0) & 1)
	var out := []
	for slot: int in SCRIPT_SLOTS:
		out += dust(f, slot, surface, prev_pos if posed else older_pos)
	events.append({fighter = f, kind = "dust", smokes = out})


## FUN_002843f0: the K.O. replay's dust record on fighter `f`, slot `bit` (0 / 1), surface `surface`.
func replay(f: int, bit: int, surface: int) -> void:
	events.append({fighter = f, kind = "dust", smokes = dust(f, bit, surface)})


## One game frame (DAT_00399590) of the fighters `fs`: their tracked slots' origins become last frame's.  Regression: called once
## per fighter it counted two frames a frame in a bout, so the 8 frames between two quick steps were 4 and only one side's steps
## fell on the odd ones, which throw up grass, and both fighters shared one set of origins.
func tick(fs: Array = []) -> void:
	frame += 1
	for f in fs:
		var at := {}
		for sl in TRACKED:
			at[sl] = push.xf(f, sl).origin
		older_pos[f] = prev_pos.get(f, at)
		prev_pos[f] = at
