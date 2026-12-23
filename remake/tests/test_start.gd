extends SceneTree
## Tests of remake/engine/start.gd (the bout start placement FUN_001aef88, docs/06-combat-logic.md 2.3) and of the floor queries
## on the collision table that the start and the viewer ask (engine/stage_push.gd).
##
##   godot --headless --path remake --script res://tests/test_start.gd
##
## Always: unit tests.  With SC3_START_CAPTURE=<tools/wind_capture.py JSON>: every round-1 start of the capture (root position
## +0x4420 and facing +0x43d4 in battle phase 1, the "ROUND n" announcer, before the fight) must match the port within POS_TOL /
## FACING_TOL on one of the phase's first PLACE_FRAMES captured frames, each side on its own: the stances then sway on their
## clips' root motion, some by millimetres (a retaken start_attract1.json: P2 up to 18 mm off within the phase).
## Reference: work/captures/start_attract1.json (B03 attract bout on stage 2, Clock Tower: P1 (-0.961, 0.962) facing 0.375).

const TOL := 1e-5
const PLACE_FRAMES := 10                 # phase 1's first captured frames a side must stand on its placement in
const POS_TOL := 1e-4               # m; the floor height of the capture is not compared (y = floor)
const FACING_TOL := 1e-4            # turns

var failures := 0


func _init() -> void:
	_unit_tests()
	var cap := OS.get_environment("SC3_START_CAPTURE")
	if cap != "":
		_capture_tests(cap)
	else:
		print("capture test skipped (set SC3_START_CAPTURE)")
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func near(a: Vector3, b: Vector3, tol := TOL) -> bool:
	return a.distance_to(b) < tol


func _unit_tests() -> void:
	check(FightStart.stage_of_slot(102) == Vector2i(6, 0), "a4 0102 = stage 6")
	check(FightStart.stage_of_slot(291) == Vector2i(16, 1), "a4 0291 = stage 16 layout 1")
	check(FightStart.stage_of_slot(428) == Vector2i(25, 0), "a4 0428 = stage 25")
	check(FightStart.stage_of_slot(109) == Vector2i(-1, -1), "a4 0109 is a camera track, not a stage")
	check(FightStart.start_row(16, 0) == 16 and FightStart.start_row(16, 2) == 0x27, "Grand Labyrinth layouts use rows 0x26 / 0x27")
	check(FightStart.start_row(40) == -1 and FightStart.start_row(51) == -1, "the console-only stages (40, 41, 48 .. 51) have no start row")
	_default_start()
	_put_side()
	_ground_words()
	# round 1 on stage 25 (angle 0.5): a = 1.0, P1 at -x facing +x
	var p := FightStart.place(25)
	check(near(p[0].pos, Vector3(-1.7, 0, 0)) and near(p[1].pos, Vector3(1.7, 0, 0)), "round 1 positions %s" % [p])
	check(is_equal_approx(fposmod(p[0].facing, 1.0), 0.25) and is_equal_approx(fposmod(p[1].facing, 1.0), 0.75), "round 1 facings")
	# the fighters face each other: P1's Z axis points at P2
	var z := Vector3(sin(FightStart.yaw(p[0].facing)), 0, cos(FightStart.yaw(p[0].facing)))
	check(near(z, (p[1].pos - p[0].pos).normalized(), 1e-4), "P1 faces P2 (%s)" % z)
	# stage 1 (angle -0.25): a = 0.25, the line runs along z
	p = FightStart.place(1)
	check(near(p[0].pos, Vector3(0, 0, -1.7), 1e-4) and near(p[1].pos, Vector3(0, 0, 1.7), 1e-4), "stage 1 along z %s" % [p])
	# a later round: the previous midpoint is clamped to the circle rx = 0.1 (row 0x19 has rz = 0) and the fighters line up through it
	p = FightStart.place(25, false, Vector2(0.5, 0))
	check(near(p[0].pos, Vector3(0.1, 0, -1.7), 1e-4) and near(p[1].pos, Vector3(0.1, 0, 1.7), 1e-4), "later round %s" % [p])
	check(is_equal_approx(p[0].facing, 0.0) and is_equal_approx(p[1].facing, 0.5), "later round facings")
	# ellipse rows (rz > 0) scale the midpoint into the ellipse
	p = FightStart.place(0, false, Vector2(1, 1))
	var mid: Vector3 = (p[0].pos + p[1].pos) * 0.5
	check(near(mid, Vector3(0.0707107, 0, 0.0707107), 1e-5), "ellipse clamp %s" % mid)
	# distance and facing arguments, special mode, back turned
	p = FightStart.place(25, true, Vector2.ZERO, 0, 4, false, [false, true])
	check(near(p[0].pos, Vector3(-0.48, 0, 0), 1e-5) and is_equal_approx(p[0].facing, -0.25) and is_equal_approx(p[1].facing, 0.25),
		"distance 0 / facing argument 4 / back turned %s" % [p])
	p = FightStart.place(25, true, Vector2.ZERO, -1, -1, true)
	check(near(p[1].pos, Vector3(1.36, 0, 0), 1e-5), "special mode half distance")
	# Silk Road Ruin: centre z = 1
	p = FightStart.place(0x18)
	check(near((p[0].pos + p[1].pos) * 0.5, Vector3(0, 0, 1), 1e-5), "stage 24 centre")
	_start_floor_unit()
	_floor_queries_unit()
	_start_floor_0250()


## FightStart.start_floor (FUN_001c2980 mode 0 on the collision table) on synthetic tables of one cell: each probe takes the
## first floor polygon of the cell's list, skipping ring-out (class 12) and water (4), not the highest one; a floor below
## -0.5, or none, reads 0.  Regression: the port took the highest polygon of all collision triangles, so on stage 14 (0250)
## the fighters started on a polygon 14 m up and dropped.
## FUN_001aef88's put of a side: the round flags 0x31 .. 0x34 off, the position and facing.  Regression: a training round after a
## ring out (no phases 4 / 5 to clear them) kept flag 0x32 and the fighter fell back to its ring-out spot every round.
func _put_side() -> void:
	var m := EeMem.new()
	m.alloc(MotionVM.P1, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.g(0x419c80), 0x424c00 - 0x419c80)
	var vm := MotionVM.new(m)
	var f := MotionVM.P1
	for fl in range(0x30, 0x36):
		m.w8(f + MotionVM.F_FLAGS + fl, 1)
	FightStart.put_side(vm, f, Vector3(1.5, 0.25, -2.0), 0.375)
	var off := true
	for fl in RoundFlow.ROUND_FLAGS:
		off = off and m.u8(f + MotionVM.F_FLAGS + fl) == 0
	check(off, "put_side: the flags 0x31 .. 0x34 off")
	check(m.u8(f + MotionVM.F_FLAGS + 0x30) == 1 and m.u8(f + MotionVM.F_FLAGS + 0x35) == 1, "put_side: the other flags kept")
	var pos := Vector3(m.f32(f + MotionVM.F_POS), m.f32(f + MotionVM.F_POS + 4), m.f32(f + MotionVM.F_POS + 8))
	var body := Vector3(m.f32(f + 0x4450), m.f32(f + 0x4454), m.f32(f + 0x4458))
	check(near(pos, Vector3(1.5, 0.25, -2.0)) and near(body, pos) and is_equal_approx(m.f32(f + MotionVM.F_FACING), 0.375),
			"put_side: FUN_001e3330's position and facing (%s, %s)" % [pos, body])


func _start_floor_unit() -> void:
	var at := Vector3(1, 0, 1)
	for c in [
			[[[0.0, 0], [14.0, 0]], 0.0, "the first floor of the list, not the higher one after it"],
			[[[14.0, 0], [0.0, 0]], 14.0, "the first floor of the list is the higher one"],
			[[[5.0, 12], [0.25, 0]], 0.25, "ring-out polygons (class 12) are skipped"],
			[[[3.0, 4], [1.0, 1]], 1.0, "water (class 4) is skipped"],
			[[[-0.75, 0]], 0.0, "a floor below -0.5 reads 0"],
			[[[-0.5, 0]], -0.5, "-0.5 is still a floor"],
			[[[2.0, 12]], 0.0, "no floor reads 0"]]:
		var y := FightStart.start_floor(FightStart.table_floors(_floor_table(c[0])), at)
		check(is_equal_approx(y, c[1]), "%s: %.3f (want %.3f)" % [c[2], y, c[1]])
	check(FightStart.start_floor(FightStart.table_floors(PackedByteArray()), at) == 0.0, "no table: the floor reads 0")
	# regression: the probes added GDScript's double 0.1 and sin 60, not the EE's float constants; at these coordinates the two
	# round to neighbouring floats (x + 0.1: -0.031103516 against the EE's -0.031103514)
	var px := -0.131103515625
	var pz := -0.11767578125
	var r32 := EeMem.f(FightStart.PROBE)
	var q := StagePush.probe_points(px, pz, FightStart.PROBE)
	check(q[0] == Vector2(EeMem.f(px + r32), pz) and q[0].x != EeMem.f(px + FightStart.PROBE), "probe 1 at x + f32(0.1): %.10f" % q[0].x)
	var dz := EeMem.f(r32 * EeMem.f(StagePush.SIN60))
	check(q[2].y == EeMem.f(pz + dz) and q[2].y != EeMem.f(pz + FightStart.PROBE * StagePush.SIN60), "probe 3 at z + f32(0.1) f32(sin 60): %.10f" % q[2].y)
	check(q[1] == Vector2(EeMem.f(px + EeMem.f(r32 * -0.5)), EeMem.f(pz - dz)) and q[2].x == q[1].x, "probe 2 mirrors probe 3")
	# a floor below NONE still wins when it is the highest probe (the EE keeps the first probe's height, not -40)
	check(is_equal_approx(FightStart.table_floors(_floor_table([[-50.0, 0]])).floor3(1, 1, FightStart.PROBE), -50.0), "a floor under -40 m reads as itself")


## The viewer's floor lookups on synthetic tables: FUN_001c28d8 mode 0 (springs, snow, rain, stage grass) and mode 1 (the throw
## camera, FUN_0022acb0), FUN_001bf720 (the smoke's floor and class), FUN_001c2ad0 + FUN_00170e38 (the breakable code) and
## FUN_001bcbf0's ring-edge level as sc3_stage_ground_query reads it.  Regression: the viewer asked a physics ray for the
## highest polygon, which on stages 14 / 26 is a ring-edge polygon (kind 3) 14 m up.
func _floor_queries_unit() -> void:
	var at := Vector2(1, 1)
	var t := func(polys: Array) -> StagePush: return FightStart.table_floors(_floor_table(polys))
	var stacked: StagePush = t.call([[14.0, 0, KIND3], [0.004, 2]])
	check(is_equal_approx(stacked.floor_at(at.x, at.y)[0], 0.004), "mode 0 skips the kind-3 polygon 14 m up: %.3f" % stacked.floor_at(at.x, at.y)[0])
	var wet: StagePush = t.call([[3.0, 4], [1.0, 1]])
	check(is_equal_approx(wet.floor_at(at.x, at.y, ThrowCamera.GROUND_MODE)[0], 3.0) and is_equal_approx(wet.floor_at(at.x, at.y)[0], 1.0),
			"the throw camera's mode 1 takes water, mode 0 skips it")
	check(stacked.ground_at(at.x, at.y).is_equal_approx(Vector2(0.004, 2)), "ground: the floor's height and class %s" % stacked.ground_at(at.x, at.y))
	check(t.call([[5.0, 12], [0.5, 3]]).ground_at(at.x, at.y).is_equal_approx(Vector2(0.5, 3)), "ground skips ring-out")
	check(t.call([[2.0, 12]]).ground_at(at.x, at.y) == Vector2(StagePush.NONE, -1), "no floor polygon: (-40, -1)")
	var bare := FightStart.table_floors(PackedByteArray())
	check(bare.ground_at(at.x, at.y) == Vector2(0, 0) and bare.ground_at(20, 0) == Vector2(StagePush.NONE, 0), "no table: FUN_001bea68's height, class 0")
	for c in [[[[0.0, 2, 0, StagePush.BREAK_ANY]], 2, "word 0xffff: the surface class"],
			[[[0.0, 3, 0, 2]], 3 + 32 * 2, "surface + 32 x the word"],
			[[[0.0, 3, 0, StagePush.BREAK_NONE]], -1, "word 0: none"],
			[[[14.0, 0, KIND3, StagePush.BREAK_ANY], [0.0, 2, 0, StagePush.BREAK_ANY]], 2, "the floor's code, not the kind-3 polygon's"],
			[[[2.0, 12, 0, StagePush.BREAK_ANY]], -1, "no floor polygon: none"]]:
		var code: int = t.call(c[0]).break_code_at(at.x, at.y)
		check(code == c[1], "break code, %s: %d (want %d)" % [c[2], code, c[1]])
	check(bare.break_code_at(at.x, at.y) == -1, "no table: no break code")
	for c in [[[[14.0, 0, KIND3 | 3 << 24], [0.0, 2]], 3, "a kind-3 polygon above the floor sets the level (0102's ring edge)"],
			[[[14.0, 0, KIND3 | 15 << 24], [0.0, 2, 2 << 24]], 2, "15 keeps: the floor's level"],
			[[[0.0, 2, 15 << 24], [14.0, 0, KIND3 | 3 << 24]], 15, "the scan stops at the floor polygon"],
			[[[1.0, 4, 15 << 24], [-0.5, 12, 15 << 24], [0.0, 2, 1 << 24]], 1, "water and ring-out are no floors: the scan goes on"]]:
		var lv: int = t.call(c[0]).ring_level_at(at.x, at.y)
		check(lv == c[1], "ring level, %s: %d (want %d)" % [c[2], lv, c[1]])
	check(stacked.ring_level_at(20, 0) == StagePush.RING_KEEP and bare.ring_level_at(at.x, at.y) == StagePush.RING_KEEP, "outside the grid or no table: keep")


## FUN_001bec48 (the K.O. replay's restored matrices; `StagePush.ground_words`): the floor polygon under the root slot gives
## the side's surface and words +0x2c / +0x2e and, but over ring-out, the ground point; a side byte above 1 and no table write
## nothing.
func _ground_words() -> void:
	var m := EeMem.new()
	m.alloc(MotionVM.P1, MotionVM.FIGHTER_SIZE)
	m.alloc(MotionVM.g(0x419c80), 0x427800 - 0x419c80)
	var vm := MotionVM.new(m)
	var f := MotionVM.P1
	var sp := StagePush.new(vm)
	m.w8(f + 0x22c0, 1)
	m.w32(f + 0xb90, 0)
	var at := f + WorldStep.ARRAYS + WorldStep.SLOT * 1 + 0x30
	for c in 3:
		m.wf(at + 4 * c, [1.0, 2.0, 1.5][c])
	var ground := MotionVM.g(StagePush.GROUND_POINT) + 0x10
	sp.ground_words(f)
	check(m.u32(MotionVM.g(0x425d20) + 4) == 0 and m.f32(ground) == 0.0, "no table: nothing")
	sp.load_table(_floor_table([[0.5, 3, 0, 7]]), FighterMotion.STAGE_TABLE_AT)
	sp.ground_words(f)
	check(m.u32(MotionVM.g(0x425d20) + 4) == 3 and m.u32(MotionVM.g(0x425d30) + 4) == 7
			and Vector3(m.f32(ground), m.f32(ground + 4), m.f32(ground + 8)).is_equal_approx(Vector3(1.0, 2.0, 1.5)),
			"side 1: the floor's class 3, word +0x2e 7, the root as the ground point")
	m.w8(f + 0x22c0, 2)
	m.w32(MotionVM.g(0x425d20) + 4, 0)
	sp.ground_words(f)
	check(m.u32(MotionVM.g(0x425d20) + 4) == 0, "a side byte above 1: skipped")
	var out := StagePush.new(vm)
	out.load_table(_floor_table([[0.5, StagePush.OUT, 0, 9]]), FighterMotion.STAGE_TABLE_AT)
	m.w8(f + 0x22c0, 0)
	out.ground_words(f)
	check(m.u32(MotionVM.g(0x425d20)) == 0 and m.f32(MotionVM.g(StagePush.GROUND_POINT)) == 0.0,
			"over ring-out only: no floor polygon, nothing written")


const KIND3 := 3                    # a polygon's word +0xc & 7: the ring-edge level carriers (answer floor modes 3 .. 5 only)


## A collision table of one column and one cell over x, z in -10 .. 10 whose list holds horizontal polygons [y, surface class,
## (other bits of word +0xc: kind 0..2, level nibble 24..27), (word +0x2e)] in order, each a triangle over the whole cell (the
## plane path of the height: +0x1c = 0, n = +y, d = -y).
static func _floor_table(polys: Array) -> PackedByteArray:
	var n := polys.size()
	var t := PackedByteArray()
	t.resize(0x30 + 0x10 + 0x40 + 0x40 * n)
	for k in 7:
		t.encode_float(4 * k, [20.0, -10.0, -10.0, 10.0, 10.0, 20.0, 20.0][k])
	t.encode_u16(0x1c, 1)
	t.encode_u16(0x1e, n)
	t.encode_u16(0x20, 1)
	t.encode_u16(0x22, 0x0301)
	t.encode_u32(0x24, t.size())
	for k in 5:
		t.encode_u16(0x30 + 2 * k, [0, 1, 1, 0, 1][k])
	t.encode_float(0x40, -10.0)
	t.encode_float(0x44, 10.0)
	for i in n:
		t.encode_u16(0x48 + 2 * i, i)
	t.encode_u16(0x48 + 2 * n, 0xffff)
	for i in n:
		var o := 0x80 + 0x40 * i
		var y: float = polys[i][0]
		var tri := [Vector3(-10, y, -10), Vector3(30, y, -10), Vector3(-10, y, 30)]
		for v in 3:
			for c in 3:
				t.encode_float(o + 0x10 * v + 4 * c, tri[v][c])
		t.encode_u32(o + 0xc, int(polys[i][1]) << 3 | (int(polys[i][2]) if polys[i].size() > 2 else 0))
		t.encode_u16(o + 0x2e, int(polys[i][3]) if polys[i].size() > 3 else StagePush.BREAK_NONE)
		t.encode_float(o + 0x34, 1.0)
		t.encode_float(o + 0x3c, -y)
	return t


## Stage 14 (a4 0250, needs res://assets/stage_0250.glb): the game starts the attract bout's fighters on the ring's floor (PCSX2
## capture of the roots +0x4420 from the bout's first frame, 3 decimals, 2026-11-21: P1 (-1.339, 0.004, -0.236), P2 (1.339,
## 0.004, 0.236)), under a polygon 14 m up.
const START_0250_Y := 0.004
const CAPTURE_ROUNDING := 0.0005

func _start_floor_0250() -> void:
	const PATH := "res://assets/stage_0250.glb"
	if not ResourceLoader.exists(PATH):
		print("stage 0250 start floor check skipped (run make import)")
		return
	var st := (load(PATH) as PackedScene).instantiate()
	var sr: Node = st if st.name == "stage" else st.find_child("stage", true, false)
	var extras: Dictionary = sr.get_meta("extras", {}) if sr else {}
	var floors := FightStart.table_floors(Marshalls.base64_to_raw(str(extras.get("sc3_collision_table", ""))))
	st.free()
	var p := FightStart.place(FightStart.start_row(14), true, Vector2.ZERO, -1, -1, true)
	for i in 2:
		var y := FightStart.start_floor(floors, p[i].pos)
		check(absf(y - START_0250_Y) <= CAPTURE_ROUNDING, "stage 0250 side %d starts on the floor like the game (y %.4f at %s, the game %.3f)" % [
				i, y, p[i].pos, START_0250_Y])


## place(-1), the placement of a stage without a record (the console-only arenas 40, 41, 48 .. 51): the usual row, HALF either side of
## the origin along x with P1 on the left facing P2; a later round lines up through the clamped midpoint like any other row.
func _default_start() -> void:
	var p := FightStart.place(-1)
	check(near(p[0].pos, Vector3(-FightStart.HALF, 0, 0)) and near(p[1].pos, Vector3(FightStart.HALF, 0, 0)), "default round 1 positions %s" % [p])
	check(is_equal_approx(fposmod(p[0].facing, 1.0), 0.25) and is_equal_approx(fposmod(p[1].facing, 1.0), 0.75), "default facings")
	check(FightStart.place(-1)[0].pos == FightStart.place(3)[0].pos and FightStart.place(-1)[1].facing == FightStart.place(3)[1].facing, "the default is the usual row (stage 3)")
	check(FightStart.place(999)[0].pos == p[0].pos, "a row outside the table is the default too")
	p = FightStart.place(-1, false, Vector2(0.5, 0))
	check(near(p[0].pos, Vector3(0.1, 0, -1.7), 1e-4) and near(p[1].pos, Vector3(0.1, 0, 1.7), 1e-4), "default later round %s" % [p])


## Round starts of a wind_capture.py JSON: the last frame of battle phase 1 (the "ROUND n" announcer; the bout placement
## FUN_001b1128 runs when it begins, the fighters stand still until the fight).  The attract bout (game mode 9) runs with DAT_00419d1c = 2 (FUN_001b16c0 from
## FUN_0019f0a0), the special half distance.
const PHASE_ROUND := 1
const MODE_ATTRACT := 9


func _capture_tests(path: String) -> void:
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var frames: Array = cap["frames"]
	var found := 0
	var was := -1
	var first := -1                                              # the current phase 1's first frame
	for n in frames.size():
		var b: Dictionary = frames[n]["blocks"]
		if not b.has("root0") or not b.has("phase"):
			check(false, "capture without root positions or phase (old wind_capture.py)")
			return
		var phase := Marshalls.base64_to_raw(b["phase"]).decode_u32(0)
		if phase == PHASE_ROUND and was != PHASE_ROUND:
			first = n
		was = phase
		if phase != PHASE_ROUND or n != first + PLACE_FRAMES - 1:
			continue
		var stage := Marshalls.base64_to_raw(b["stage"]).decode_u32(0)
		var rnd := Marshalls.base64_to_raw(b["round"]).decode_u32(0)
		var mode := Marshalls.base64_to_raw(b["mode"]).decode_s16(0)
		var p := FightStart.place(FightStart.start_row(stage), rnd <= 1, Vector2.ZERO, -1, -1, mode == MODE_ATTRACT)
		for i in 2:
			var off := INF
			var facing := 0.0
			for k in PLACE_FRAMES:
				var fb: Dictionary = frames[first + k]["blocks"]
				var r := Marshalls.base64_to_raw(fb["root%d" % i])
				var d := Vector3(r.decode_float(0), 0, r.decode_float(8)).distance_to(p[i].pos)      # y = the floor
				if d < off:
					off = d
					facing = Marshalls.base64_to_raw(fb["facing%d" % i]).decode_float(0)
			print("counter %d mode %d stage %d round %d side %d: %.6f m off %s, facing %.4f, port's %.4f" % [frames[first]["counter"],
				mode, stage, rnd, i, off, p[i].pos, facing, p[i].facing])
			if rnd <= 1:        # later rounds depend on the previous midpoint
				check(off < POS_TOL, "counter %d side %d position" % [frames[first]["counter"], i])
				check(absf(wrapf(facing - p[i].facing, -0.5, 0.5)) < FACING_TOL, "counter %d side %d facing" % [frames[first]["counter"], i])
		found += 1 if rnd <= 1 else 0
	check(found > 0, "the capture holds a round-1 start")
