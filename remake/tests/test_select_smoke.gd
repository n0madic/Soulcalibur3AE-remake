extends SceneTree
## Tests of remake/engine/select_smoke.gd (SelectSmoke: the character select's smoke, docs/04 2.2.2 "The smoke").
##
##   godot --headless --path remake --script res://tests/test_select_smoke.gd
##
## The strings (the letter's scale, the bone fold, the tables' fallbacks), the grid of FUN_00266a38, the list's one emitter a
## frame with the three extras after it, the handover of a reload (the old emitters fade by index and die two reloads after
## their start), the box (trail k, the free path), the particles (even x, the spread, the edge fade, the pull toward the centre,
## the drift once the fighter is in, the draw cap of 2500), the effect pool (the request's reserve, the pool-out flag and its
## handover, the 51st refusal, the blocks back on release), resource 0x4a's rebuilt slots and Setsuka's copy, and the draw's
## ordering table (the bucket of FUN_0010d868, far first, the last entered first in a bucket, the blends interleaved).  These run
## on synthetic tables (the game's strings are its executable's).  With SC3_B03_IMAGE the loaded tables (make import) against
## the image; with
## SC3_SMOKE_CAPTURE (tools/smoke_capture.py json, e.g. smoke_select5.json) every reload's records and every emitter's init
## (box, offset, centre, point, bone, its layers' counts and particle sizes) against the game.

const IMAGE_BASE := 0x100000
const BODY_TABLE := 0x42d358
const WEAPON_TABLE := 0x42d858
const WEAPON_ROWS := 0x42ddf8
const ROW_WORDS := 8
const ROW_END := 0xff
const LAYER_SIZES := 0x4d2730
const SCREEN_BONES := 0x4d27b8
const UV_TABLE := 0x4d3390
const REL_TOL := 2e-6
# the capture's task words (tools/smoke_capture.py)
const T_INDEX := 0x20
const P_STATE := 0x50
const P_SIDE := 0x58
const P_ID := 0x5a
const P_VARIANT := 0x5c
const P_STEP := 0x84
const P_BODY_N := 0x98
const P_WEAPON_N := 0x9c
const E_DETACHED := 0x54
const E_PREVIEW := 0x64
const E_BONE := 0x68
const E_CENTRE := 0x6c
const E_POINT := 0x80
const E_OFFSET := 0x90
const E_BOX := 0xa0
const L_COUNT := 0x58
const L_EMITTER := 0xc4
const L_SIZE := 0xc8
const L_KIND := 0xe0
const RECORDS_SIDE := 0x400
const RECORD_SIZE := 0x20

var failures := 0


func _initialize() -> void:
	SelectSmoke.set_tables(_tables())
	_strings()
	_grid()
	_list()
	_handover()
	_box()
	_particles()
	_pool()
	_rebuild()
	_order()
	_fill()
	_no_tables()
	SelectSmoke.load_tables()
	_image()
	_capture()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


static func near(a: float, b: float, tol := REL_TOL) -> bool:
	return absf(a - b) <= tol * maxf(1.0, absf(b))


static func _string(letter: String, recs: Array) -> PackedByteArray:
	var s := PackedByteArray([letter.unicode_at(0), 0, 0, recs.size()])
	for r in recs:
		for v in r:
			s.append(int(v) & 0xff)
	return s


## Tables of the game's shape with one string per slot: 'A' (scale 1) and four records on bone 6 whose first two size bytes
## name the slot.
static func _tables() -> Dictionary:
	var strings := []
	var slots := func(n: int) -> Array:
		var out := []
		for _i in n:
			var k := strings.size()
			var rec := [20 + k % 100, 20 + k / 100, 20, 0, 0, 0, 0, 6]
			out.append(k)
			strings.append(_string("A", [rec, rec, rec, rec]).hex_encode())
		return out
	var body: Array = slots.call(SelectSmoke.BODY_IDS * SelectSmoke.BODY_VARIANTS)
	var weapon: Array = slots.call(SelectSmoke.WEAPON_IDS * SelectSmoke.WEAPONS)
	return {strings = strings, body = body, weapon = weapon, rows = {"77": slots.call(SelectSmoke.ROW_WEAPONS)}}


## Without the tables (no make import): no records, no error.
func _no_tables() -> void:
	SelectSmoke.set_tables({})
	check(SelectSmoke.records(1, 0, 0).is_empty() and SelectSmoke.body_string(3, 0).is_empty()
			and SelectSmoke.weapon_string(0x4d, 0).is_empty(), "no tables: no strings, no records")


func _strings() -> void:
	var r := SelectSmoke.decode(_string("C", [[10, 20, 30, -3, 5, -6, 7, 12], [0, 0, 0, 0, 0, 0, 0, 0x50],
			[0, 0, 0, 0, 0, 0, 0, -0x45]]))
	check(r.size() == 3, "three records")
	var want := [0.15, 0.3, 0.45, -3.0]
	for i in 4:
		check(near(r[0].size[i], want[i]), "size %d %f" % [i, r[0].size[i]])
	check(r[0].offset.is_equal_approx(Vector3(0.075, -0.09, 0.105)), "offset %s" % r[0].offset)
	check(r[0].bone == 12 and r[1].bone == 0x110 and r[2].bone == -0x105, "bones %d %d %d" % [r[0].bone, r[1].bone, r[2].bone])
	check([12, 0x110, -0x105, 0x100].map(SelectSmoke.emitter_bone) == [12, 0x10, 5, 0], "emitter bones")
	check(SelectSmoke.body_string(3, 9) == SelectSmoke.body_string(3, 1), "variant 9 folds to 1")
	check(SelectSmoke.body_string(3, 5) == SelectSmoke.body_string(3, 0), "variant above 3 -> 0")
	# FUN_001fc1a8's ids from 0x50 (no roster fighter): variant 0 of id 10 for a female record, of id 0 for the others; the
	# records are the test's own (the game's are its executable's): 0x58 female, every other id without one
	var records := PackedByteArray()
	records.resize(FighterInfo.SIZE * FighterInfo.IDS)
	records[FighterInfo.SIZE * 0x58 + FighterInfo.FEMALE] = 1
	var female := func() -> bool:
		return SelectSmoke.body_string(0x58, 3) == SelectSmoke.body_string(SelectSmoke.FEMALE_BODY, 0) \
				and SelectSmoke.body_string(0x58, 3) != SelectSmoke.body_string(0, 3)
	var real := FighterInfo.swap(records)
	check(female.call(), "a female id from 0x50: id 10's variant 0")
	check(SelectSmoke.body_string(0x60, 2) == SelectSmoke.body_string(0, 0) and SelectSmoke.body_string(0x200, 1) == SelectSmoke.body_string(0, 0),
			"another id from 0x50: id 0's variant 0")
	FighterInfo.swap(real)
	if FighterInfo.available():
		check(female.call(), "0x58 is female in make import's records too")
	else:
		print("skip: no %s (make import): the female id on the game's records" % FighterInfo.DATA)
	check(SelectSmoke.weapon_string(3, 9) == SelectSmoke.weapon_string(3, 0), "weapon above 8 -> 0")
	check(SelectSmoke.weapon_string(0x2a, 1) == SelectSmoke.weapon_string(0, 0), "ids 0x28 .. 0x2f -> id 0 weapon 0")
	check(SelectSmoke.weapon_string(0x4d, 5) != SelectSmoke.weapon_string(0x4d, 0), "row 0x4d's weapon 5")
	check(SelectSmoke.weapon_string(0x4d, 7) == SelectSmoke.weapon_string(0x4d, 0), "a row's weapon above 6 -> 0")
	var olcadan := SelectSmoke.records(SelectSmoke.NO_WEAPON_ID, 0, 0)
	check(olcadan.size() == SelectSmoke.decode(SelectSmoke.body_string(SelectSmoke.NO_WEAPON_ID, 0)).size(),
			"Olcadan has no weapon list")
	var mitsu := SelectSmoke.records(1, 0, 0)
	check(mitsu.size() == SelectSmoke.decode(SelectSmoke.body_string(1, 0)).size()
			+ SelectSmoke.decode(SelectSmoke.weapon_string(1, 0)).size(), "body then weapon")


func _grid() -> void:
	var g := SelectSmoke.grid(Vector4(0.21, 0.1, 0.1, 0.0), 3)
	check(g[0] == 6 and g[1] == 7, "grid 0.21 x 0.1 on bone 3: %d / %d" % [g[0], g[1]])
	var want := [0.105 * 1.9, 0.105 * 0.95, 0.105 * 2.1]
	for k in 3:
		check(near(g[2][k], want[k], 1e-6), "kind %d size %f" % [k, g[2][k]])
	check(g[3] == 0 and g[4] == 0, "x longest: mode 0, not grown")
	g = SelectSmoke.grid(Vector4(3.0, 0.1, 0.1, 0.0), 2)
	check(g[0] == 26 and g[1] == 26 and g[3] > 0, "a long box grows its cell: %d, %d steps" % [g[0], g[3]])
	want = [0.118125 * 2.0, 0.118125 * 1.5, 0.118125 * 2.125]
	for k in 3:
		check(near(g[2][k], want[k], 1e-6), "grown kind %d size %f" % [k, g[2][k]])
	check(SelectSmoke.grid(Vector4(0.01, 0.1, 0.1, 0.0), 2)[0] == 4, "at least 4 particles")
	check(SelectSmoke.grid(Vector4(0.01, 0.3, 0.1, 0.0), 2)[4] == 1, "y longest: mode 1")
	check(SelectSmoke.grid(Vector4(0.01, 0.1, 0.3, 0.0), 2)[4] == 2, "z longest: mode 2")
	var sm := SelectSmoke.new()
	var e := sm.emitter(0, 279, Vector4(0.4, 0.8, 1.6, 3.0), Vector3(0.01, 0.02, 0.03), 1)
	check(e.box.is_equal_approx(Vector4(0.25, 0.5, 1.0, 3.0)), "box x 0.625, w kept %s" % e.box)
	check(e.bone == 23, "bone 279 -> 23")
	check(near(e.centre, 0.1) and near(e.point.x, 0.11) and e.point.y == e.offset.y, "centre 0.4 box x along x")
	check(e.layers.size() == 3 and e.layers.map(func(y): return y.kind) == [2, 0, 1], "layers SmokeD, SmokeL, SmokeS")
	var grown := sm.emitter(0, 2, Vector4(4.8, 0.16, 0.16, 0.0), Vector3.ZERO, 1)
	check((grown.colours[0] as Color).a > (SelectSmoke.COLOURS[0] as Color).a, "a grown cell raises SmokeL's alpha")
	check(sm.emitter(0, -5, Vector4(0.1, 0.1, 0.1, 0.0), Vector3.ZERO, 1).layers.size() == 2, "a negative bone: no SmokeS")


static func _preview(reloads := 1, state := SelectPreview.State.LOAD, smoke := 1.0) -> SelectPreview:
	var p := SelectPreview.new(0)
	p.reloads = reloads
	p.state = state
	p.smoke = smoke
	return p


static func _bones() -> Array:
	var out := []
	for i in SelectSmoke.SLOTS:
		out.append(Transform3D(Basis.IDENTITY, Vector3(0.0, 1.0 + 0.01 * i, 1.0)))
	return out


func _inputs(p: SelectPreview, id := 1) -> Array:
	return [{preview = p, id = id, variant = 0, weapon = 0, bones = _bones()},
			{preview = _preview(0), id = -1}]


func _list() -> void:
	var sm := SelectSmoke.new(7)
	var p := _preview()
	sm.step(_inputs(p))
	var sd: SelectSmoke.SideList = sm.sides[0]
	var n := sd.records.size()
	check(n > 0 and sd.created == 0 and sd.emitters.is_empty(), "frame 1 expands the lists (%d records)" % n)
	var made := 0
	for r in sd.records:
		made += 1 if int(r.bone) > 0 else 0
	for i in n:
		sm.step(_inputs(p))
	check(sd.emitters.size() == made and sd.step == 2, "one record a frame: %d emitters" % sd.emitters.size())
	for i in 3:
		sm.step(_inputs(p))
	check(sd.created == SelectSmoke.DONE and sd.step == -1, "the list is out")
	var last := sd.emitters.slice(sd.emitters.size() - 3)
	check(last.map(func(e): return e.bone) == [6, 10, 5], "the extras on the bones 6, 10, 5")
	check(last.map(func(e): return e.index) == [n, n + 1, n + 2], "the extras' indices follow the list")
	var e: SelectSmoke.Emitter = sd.emitters[0]
	# n + 4 steps so far; the first expands the lists, so emitter 0 has stepped n + 3 times (below 1 on the synthetic list)
	check(n + 3 < 12 and near(e.fade, (n + 3) * SelectSmoke.FADE_IN, 1e-5), "the fade rises 1/12 a frame: %f after %d" % [e.fade, n + 3])
	check(sm.drawn > 0, "the smoke draws (%d)" % sm.drawn)
	check(not sm.gathered(0, p.reloads), "not gathered while the emitters fade in")
	for i in 12:
		sm.step(_inputs(p))
	check(sm.gathered(0, p.reloads) and not sm.gathered(0, p.reloads + 1), "gathered at full strength, for this reload")
	# without the fighter's bones (its rig is not in yet) the list goes on, the fade waits
	var sm2 := SelectSmoke.new(7)
	var bare := _inputs(p)
	bare[0].bones = []
	for i in n + 20:
		sm2.step(bare)
	var sd2: SelectSmoke.SideList = sm2.sides[0]
	check(sd2.step == -1 and sd2.emitters.size() == made + 3 and sm2.drawn == 0
			and sd2.emitters.all(func(q): return q.fade == 0.0 and not q.matrix), "no bones: the list is out, nothing fades in or draws")
	# FUN_002677e8 from the code 0xf0 on (the RANDOM cell): no list
	var sm3 := SelectSmoke.new(7)
	for i in 3:
		sm3.step(_inputs(p, Roster.GRID_RANDOM))
	var sd3: SelectSmoke.SideList = sm3.sides[0]
	check(sd3.created == SelectSmoke.DONE and sd3.step == -1 and sd3.emitters.is_empty(), "the RANDOM cell's list is empty")


func _handover() -> void:
	var sm := SelectSmoke.new(3)
	var p := _preview()
	for i in 40:
		sm.step(_inputs(p))
	var sd: SelectSmoke.SideList = sm.sides[0]
	var old := sd.emitters.duplicate()
	p.reloads = 2
	sm.step(_inputs(p))                        # the new list's case 0: created 0
	check(old.all(func(e): return e.detached), "a reload detaches the old emitters")
	check(old[0].dying and not old[old.size() - 1].dying, "only index 0 fades while the new list created none")
	for i in 60:
		sm.step(_inputs(p))
	check(old.all(func(e): return e.dying), "the new list's end fades them all")
	check(sd.emitters.all(func(e): return not e in old), "faded out")
	var sm2 := SelectSmoke.new(3)
	var p2 := _preview()
	for i in 40:
		sm2.step(_inputs(p2))
	var keep := (sm2.sides[0] as SelectSmoke.SideList).emitters.duplicate()
	p2.reloads = 3                             # two reloads at once: dead
	sm2.step(_inputs(p2))
	check((sm2.sides[0] as SelectSmoke.SideList).emitters.all(func(e): return not e in keep), "two reloads on: dead")
	for i in 40:
		sm2.step(_inputs(p2))
	check(not (sm2.sides[0] as SelectSmoke.SideList).emitters.is_empty(), "the new list's emitters")
	p2.smoke_gone = true
	sm2.step(_inputs(p2))
	check((sm2.sides[0] as SelectSmoke.SideList).emitters.is_empty(), "FUN_00129118 kills the emitters")


func _box() -> void:
	var k := 0.0
	var ks := []
	for f in range(1, 8):
		k = SelectSmoke.trail_k(f, k)
		ks.append(k)
	check(ks[2] == 0.0 and near(ks[3], 0.00125) and near(ks[6], 0.005), "trail k %s" % [ks])
	check(SelectSmoke.trail_k(100, 0.0625) == 0.0625, "k stops at 1/16")
	var m := Transform3D(Basis.IDENTITY, Vector3(1, 2, 3))
	check(SelectSmoke.through(m, Vector3(0.1, 0, 0)).is_equal_approx(Vector3(1.1, 2, 3)), "the point through the rows")
	check(SelectSmoke.toward(Vector3.ZERO, Vector3(1, 0, 0), 0.25).is_equal_approx(Vector3(0.25, 0, 0)), "new + t (old - new)")
	var s := SelectSmoke.scale_rows(m, Vector4(2, 3, 4, 9))
	check(s.basis.x == Vector3(2, 0, 0) and s.basis.z == Vector3(0, 0, 4) and s.origin == m.origin, "rows x box")
	var b := SelectSmoke.rows_toward(m, Transform3D(Basis(Vector3.UP, PI / 2), Vector3.ZERO), 0.5)
	check(absf(b.basis.x.length() - 1.0) < 1e-5 and absf(b.basis.x.dot(b.basis.y)) < 1e-5, "the blend keeps the rows orthonormal")
	check(b.origin.is_equal_approx(Vector3(0.5, 1, 1.5)), "row 3 interpolated")
	# the free path: 0.96 back toward the old position while the bone's z rises
	var sm := SelectSmoke.new()
	var p := _preview(1, SelectPreview.State.FADE)
	p.settled = true
	var sd: SelectSmoke.SideList = sm.sides[0]
	sd.bones = _bones()
	sd.id = 1
	var e := sm.emitter(0, 2, Vector4(0.2, 0.2, 0.2, 0), Vector3.ZERO, 1)
	e.started = true
	e.scaled = Transform3D(Basis.IDENTITY, Vector3(0, 1.02, 0.5))
	sm.emitter_step(e, sd, p)
	var at := Vector3(e.point.x, 1.02, 1.0)
	check(e.scaled.origin.is_equal_approx(at + 0.96 * (Vector3(0, 1.02, 0.5) - at)), "the free path's rise %s" % e.scaled.origin)
	p.settled = false
	var frozen := e.scaled
	sm.emitter_step(e, sd, p)
	check(e.scaled == frozen, "+0x52 clear: the box stays")
	# the off-screen bones hide the emitter on the free path
	p.settled = true
	sd.mask = SelectSmoke.ALL_ON ^ (1 << 13)
	var e13 := sm.emitter(0, 13, Vector4(0.2, 0.2, 0.2, 0), Vector3.ZERO, 1)
	sm.emitter_step(e13, sd, p)
	check(e13.hidden, "bone 13 off screen: hidden")


func _particles() -> void:
	var sm := SelectSmoke.new(11)
	var e := sm.emitter(0, 2, Vector4(0.8, 0.16, 0.8, 0), Vector3.ZERO, 1)
	e.scaled = SelectSmoke.scale_rows(Transform3D(Basis.IDENTITY, Vector3(0, 1, 0)), e.box)
	var y: SelectSmoke.Layer = e.layers[1]          # SmokeL
	sm.layer_init(y, e)
	var xs := []
	for i in y.count:
		xs.append(y.local[i].x)
		check(absf(y.local[i].y) <= y.spread + 1e-6 and absf(y.local[i].z) <= 1.0 + 1e-6, "mode 2: y within the spread")
		check(y.frame[i] >= 0.0 and y.frame[i] < 64.0 and y.step[i] >= 0.375 and y.step[i] <= 0.5, "frame and step")
	xs.sort()
	check(xs[0] >= -1.0 and xs[xs.size() - 1] < 1.0 and xs[xs.size() - 1] - xs[0] > 1.5, "x spread over -1 .. 1")
	check(near(SelectSmoke.edge_alpha(0.95, 0.8), 0.4, 1e-5) and SelectSmoke.edge_alpha(0.5, 0.8) == 0.8, "the edge fade")
	check(SelectSmoke.min_alpha(100, 10) == SelectSmoke.MIN_ALPHA, "the minimum alpha")
	check(near(SelectSmoke.min_alpha(1600, 10), 0.1 + 0.0078125, 1e-4), "past 1500 the minimum rises")
	var p := _preview(1, SelectPreview.State.STAND)
	e.f = 0.5
	sm.drawn = 0
	sm.layer_step(y, e, p)
	var pull := sqrt(0.5)
	check(y.offset[0].is_equal_approx((e.scaled.origin - y.pos[0]) * pull), "pulled toward the centre by sqrt(1 - f)")
	check(near(y.alpha[0], minf(1.0, SelectSmoke.edge_alpha(y.local[0].x, y.a[0]) * 0.5), 1e-5), "alpha A x f")
	check(sm.drawn == y.count, "every particle counted (%d of %d)" % [sm.drawn, y.count])
	e.f = 1.0
	sm.layer_step(y, e, p)
	check(y.offset[0] == Vector3.ZERO, "at full strength no pull")
	p.state = SelectPreview.State.FLARE
	p.settled = true
	var before := y.offset[0]
	sm.layer_step(y, e, p)
	check(absf((y.offset[0] - before).length() - SelectSmoke.DRIFT) < 1e-5, "the drift once the fighter is in")
	e.f = 2.0                                  # the flare: alpha 1 but at the edges
	sm.drawn = SelectSmoke.DRAW_MAX - 9         # the minimum alpha 0.9998 there
	sm.layer_step(y, e, p)
	check(sm.drawn == SelectSmoke.DRAW_MAX, "drawn up to 2501 (%d)" % sm.drawn)
	sm.layer_step(y, e, p)
	check(sm.drawn == SelectSmoke.DRAW_MAX, "nothing drawn from 2501")
	sm.drawn = SelectSmoke.DRAW_MAX - 2
	sm.layer_step(y, e, p)
	check(sm.drawn == SelectSmoke.DRAW_MAX - 2, "past 2498 the minimum alpha passes 1")


# ------------------------------------------------------------------------------------------------------------- real data

static func _u32(b: PackedByteArray, o: int) -> int:
	return b.decode_u32(o)


static func _image_string(img: PackedByteArray, p: int) -> PackedByteArray:
	var o := p - IMAGE_BASE
	return img.slice(o, o + 4 + 8 * img[o + 3])


static func _lettered(img: PackedByteArray, p: int) -> bool:
	var c := img[p - IMAGE_BASE]
	return c >= 0x41 and c <= 0x5a


## Regression: the first draw with particles resized a copy of the layer kind's buffer (a packed array is a value), so the
## buffer stayed empty and the fill wrote out of bounds (SCRIPT ERROR in every select once a preview's smoke started).
func _fill() -> void:
	var sm := SelectSmoke.new()
	var parent := Node3D.new()
	sm.bind(parent, null)
	var y := SelectSmoke.Layer.new()
	var n := 300
	y.kind = 2
	y.count = n
	y.scale = 1.0
	y.pos.resize(n)
	y.offset.resize(n)
	y.alpha.resize(n)
	y.half.resize(n)
	y.turn.resize(n)
	y.frame.resize(n)
	y.flips.resize(n)
	var entries := []
	var order := PackedInt32Array()
	for i in n:
		y.pos[i] = Vector3(i, 0, 0)
		y.half[i] = 0.5
		entries.append([y, i])
		order.append(i)
	sm._fill(entries, order)
	var mm: MultiMesh = sm.mesh.multimesh
	check(mm.visible_instance_count == n and mm.instance_count >= n and sm._buf.size() == mm.instance_count * SelectSmoke.FLOATS,
			"the fill grows the stored buffer (%d instances)" % mm.instance_count)
	check(is_equal_approx(sm._buf[299 * SelectSmoke.FLOATS + 3], 299.0), "and writes the last particle")
	check(int(sm._buf[SelectSmoke.FLOATS - 1]) / SelectSmoke.BLEND_CODE == 2, "the code carries the blend")
	var mat: ShaderMaterial = sm.mesh.material_override
	check(mat.get_shader_parameter("z_scale") == Vector3(SelectSmoke.FACTOR[0], SelectSmoke.FACTOR[1], SelectSmoke.FACTOR[2]) and
			mat.shader.code.contains("gs_scaled_w(-c.z, z_scale[blend])"), "its Z takes each blend's scale (render_fx_layers.gd draws it)")
	parent.free()


## The effect pool (FUN_00266028 / FUN_0020b140 / FUN_00265ff8) and the pool-out flag of the P1 preview task.
func _pool() -> void:
	var sm := SelectSmoke.new(5)
	var y := SelectSmoke.Layer.new()
	y.count = 50                               # 5600 bytes: 2 whole blocks in the check, 3 taken
	sm.pool_free = SelectSmoke.POOL_RESERVE + 2
	check(sm.take(y) and y.blocks == 3 and sm.pool_free == SelectSmoke.POOL_RESERVE - 1 and not sm.pool_out,
			"free - 5600 / 2 KB = 41: taken, 3 blocks")
	var z := SelectSmoke.Layer.new()
	z.count = 50
	check(not sm.take(z) and z.blocks == 0 and sm.pool_out and sm.pool_out_next and z.tries == 1 and not z.dead,
			"below the reserve: refused, both flags set")
	for i in SelectSmoke.POOL_TRIES - 1:
		sm.take(z)
	check(z.tries == SelectSmoke.POOL_TRIES and z.dead, "the 51st refusal ends the layer")
	var e := SelectSmoke.Emitter.new()
	e.layers = [y, z]
	sm.release(e)
	check(sm.pool_free == SelectSmoke.POOL_RESERVE + 2 and y.blocks == 0, "the release gives the blocks back")
	# the flags: +0xa0 lasts the frame of the refusal and the next
	var p := _preview()
	var sm2 := SelectSmoke.new(5)
	sm2.pool_out_next = true
	sm2.step(_inputs(p))
	check(sm2.pool_out and not sm2.pool_out_next, "the next frame: +0xa0 = +0xa4, +0xa4 = 0")
	sm2.step(_inputs(p))
	check(not sm2.pool_out, "then clear")
	# the accounting of a whole list, and the release of FUN_00129118
	var sm3 := SelectSmoke.new(5)
	for i in 40:
		sm3.step(_inputs(p))
	var sd: SelectSmoke.SideList = sm3.sides[0]
	var used := 0
	for em in sd.emitters:
		for l in (em as SelectSmoke.Emitter).layers:
			used += (l as SelectSmoke.Layer).blocks
			check((l as SelectSmoke.Layer).ready == ((l as SelectSmoke.Layer).blocks > 0), "a made layer holds blocks")
	check(used > 0 and sm3.pool_free + used == SelectSmoke.POOL_BLOCKS, "the list's blocks: %d" % used)
	p.smoke_gone = true
	sm3.step(_inputs(p))
	check(sm3.pool_free == SelectSmoke.POOL_BLOCKS, "FUN_00129118's end gives every block back")
	# regression (the handover ignored the pool): out of memory, a detached emitter fades at once whatever its index
	var sm4 := SelectSmoke.new(5)
	var p4 := _preview()
	for i in 40:
		sm4.step(_inputs(p4))
	var old := (sm4.sides[0] as SelectSmoke.SideList).emitters.duplicate()
	var sm5 := SelectSmoke.new(5)              # the same without the pool out
	var p5 := _preview()
	for i in 40:
		sm5.step(_inputs(p5))
	var old5 := (sm5.sides[0] as SelectSmoke.SideList).emitters.duplicate()
	sm4.pool_free = 0                          # the new list's layers are refused
	p4.reloads = 2
	p5.reloads = 2
	for i in 3:                                # case 0, the first new emitter (its layers refused), the next frame's +0xa0
		sm4.step(_inputs(p4))
		sm5.step(_inputs(p5))
	check(sm4.pool_out and old.all(func(em): return em.dying), "the pool out: all the old emitters fade at once")
	check(not old5[old5.size() - 1].dying, "with memory the last old emitter waits for its index")


## FUN_00266fd0's slots from 24: resource id 0x4a rebuilds them from slot 23, Setsuka copies slot 24 to slot 26.
func _rebuild() -> void:
	var sm := SelectSmoke.new()
	var sd: SelectSmoke.SideList = sm.sides[0]
	var bones := []
	for i in SelectSmoke.SLOTS:
		bones.append(Transform3D(Basis(Vector3.RIGHT, 0.1 * i), Vector3(0.1 * i, 1.0, 0.0)))
	sd.bones = bones.duplicate()
	sd.resource = SelectSmoke.REBUILT_ID
	sm.rebuild(sd, 23)
	check(sd.bones[23] == bones[23], "slot 23 stays")
	var b23: Transform3D = bones[23]
	for b in [24, 25, 26, 27]:
		sm.rebuild(sd, b)
		var want := b23 * Transform3D(Basis(Vector3.UP, SelectSmoke.REBUILT_TURNS[b & 3] * TAU), Vector3.ZERO)
		check((sd.bones[b] as Transform3D).is_equal_approx(want), "0x4a slot %d = R_y(%f) x slot 23" % [b, SelectSmoke.REBUILT_TURNS[b & 3]])
	check((sd.bones[24] as Transform3D).is_equal_approx(b23), "bone & 3 = 0: slot 23 itself")
	sd.bones = bones.duplicate()
	sd.resource = SelectSmoke.SETSUKA
	sm.rebuild(sd, 24)
	check(sd.bones[24] == bones[24], "Setsuka's bone 24 stays")
	sm.rebuild(sd, 26)
	check(sd.bones[26] == bones[24], "Setsuka's bone 26 takes slot 24")
	sd.bones = bones.duplicate()
	sd.resource = 1
	sm.rebuild(sd, 26)
	check(sd.bones[26] == bones[26], "another fighter's slots stay")


## The draw's ordering table (FUN_00110d30 / FUN_0010d868).
func _order() -> void:
	check(SelectSmoke.ot_bucket(1.25, 2.8) == 437, "w 2.8 SmokeL: bucket %d" % SelectSmoke.ot_bucket(1.25, 2.8))
	check(SelectSmoke.ot_bucket(1.25, 0.08) == -1 and SelectSmoke.ot_bucket(1.25, 0.09) == -1, "w 0.08 / key above 12.5: not drawn")
	check(SelectSmoke.ot_bucket(1.25, 0.1) == 8168, "key 12.5: the last bucket")
	var at := [SelectSmoke.ot_bucket(SelectSmoke.FACTOR[0], 2.8), SelectSmoke.ot_bucket(SelectSmoke.FACTOR[1], 2.8),
			SelectSmoke.ot_bucket(SelectSmoke.FACTOR[2], 2.8)]
	# regression: the blends drew SmokeL, SmokeS, SmokeD at equal depth; the factors put SmokeD first, SmokeL last
	check(at[2] < at[1] and at[1] < at[0], "equal depth: SmokeD, SmokeS, SmokeL (%s)" % [at])
	check(SelectSmoke.ot_order(PackedInt32Array([5, 3, 5, -1, 3])) == PackedInt32Array([4, 1, 2, 0]),
			"by bucket, the last entered first: %s" % SelectSmoke.ot_order(PackedInt32Array([5, 3, 5, -1, 3])))
	# the draw: a far SmokeL and SmokeD, a near SmokeS, entered S, L, D
	var sm := SelectSmoke.new()
	var parent := Node3D.new()
	root.add_child(parent)
	sm.bind(parent, null)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 0, 3)            # looking down -z
	parent.add_child(cam)
	var e := SelectSmoke.Emitter.new()
	e.matrix = true
	for kz in [[0, -5.0], [1, -2.0], [2, -5.0]]:
		var y := SelectSmoke.Layer.new()
		y.kind = kz[0]
		y.count = 1
		y.ready = true
		y.scale = 1.0
		y.pos = PackedVector3Array([Vector3(0, 0, kz[1])])
		y.offset = PackedVector3Array([Vector3.ZERO])
		y.alpha = PackedFloat32Array([0.5])
		y.half = PackedFloat32Array([0.1])
		y.turn = PackedFloat32Array([0.0])
		y.frame = PackedFloat32Array([0.0])
		y.flips = PackedInt32Array([0])
		y.visible = PackedByteArray([1])
		e.layers.append(y)
	(sm.sides[0] as SelectSmoke.SideList).emitters = [e]
	sm.draw(cam)
	var kinds := []
	for j in sm.mesh.multimesh.visible_instance_count:
		kinds.append(int(sm._buf[j * SelectSmoke.FLOATS + 19]) / SelectSmoke.BLEND_CODE)
	check(kinds == [2, 0, 1], "far SmokeD, far SmokeL, near SmokeS: %s" % [kinds])
	parent.free()


func _image() -> void:
	var path := OS.get_environment("SC3_B03_IMAGE")
	if path == "":
		print("skip: SC3_B03_IMAGE not set (the tables against the image)")
		return
	var img := FileAccess.get_file_as_bytes(path)
	check(img.size() > 0, "read %s" % path)
	check(not SelectSmoke.body_string(0, 0).is_empty(), "the tables of %s (make import)" % SelectSmoke.DATA)
	if img.is_empty():
		return
	var first := _image_string(img, _u32(img, BODY_TABLE - IMAGE_BASE))
	for fid in SelectSmoke.BODY_IDS:
		for v in SelectSmoke.BODY_VARIANTS:
			var p := _u32(img, BODY_TABLE - IMAGE_BASE + 4 * (fid * 4 + v))
			var want := _image_string(img, p) if _lettered(img, p) else first
			check(SelectSmoke.body_string(fid, v) == want, "body string %d / %d" % [fid, v])
	first = _image_string(img, _u32(img, WEAPON_TABLE - IMAGE_BASE))
	for fid in SelectSmoke.WEAPON_IDS:
		for w in SelectSmoke.WEAPONS:
			var p := _u32(img, WEAPON_TABLE - IMAGE_BASE + 4 * (fid * 9 + w))
			var want := _image_string(img, p) if _lettered(img, p) else first
			check(SelectSmoke.weapon_string(fid, w) == want, "weapon string %d / %d" % [fid, w])
	var row := WEAPON_ROWS - IMAGE_BASE
	var rows := 0
	while _u32(img, row) < ROW_END:
		var fid := _u32(img, row)
		for w in SelectSmoke.ROW_WEAPONS:
			var p := _u32(img, row + 4 * (w + 1))
			var want := _image_string(img, p) if _lettered(img, p) else first
			check(SelectSmoke.weapon_string(fid, w) == want, "row 0x%x weapon %d" % [fid, w])
		rows += 1
		row += 4 * ROW_WORDS
	check(rows == SelectSmoke._rows.size(), "%d rows" % rows)
	for i in 8:
		check(img.decode_float(LAYER_SIZES - IMAGE_BASE + 4 * i) == float(SelectSmoke.LAYER_SIZES[i]), "layer size %d" % i)
	for i in SelectSmoke.SCREEN_BONES.size():
		check(img[SCREEN_BONES - IMAGE_BASE + i] == SelectSmoke.SCREEN_BONES[i], "screen bone %d" % i)
	var uv := UV_TABLE - IMAGE_BASE + 0x40 * 9                # entry 9: column 1, row 1 of the 8 x 8 sheet
	check(img.decode_float(uv) == 0.125 and img.decode_float(uv + 4) == 0.125, "the UV entry = the frame's cell")


func _capture() -> void:
	var path := OS.get_environment("SC3_SMOKE_CAPTURE")
	if path == "":
		print("skip: SC3_SMOKE_CAPTURE not set (records and emitter inits against the game)")
		return
	var cap: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(cap is Dictionary, "parse %s" % path)
	if not cap is Dictionary:
		return
	var seen := {}
	var keys := {}
	var emitters := 0
	var bad_records := 0
	var bad := 0
	for fr in cap.frames:
		var previews := {}
		var tasks := {}
		var layers_of := {}
		for t in fr.tasks:
			if not t.clean:
				continue
			var b := Marshalls.base64_to_raw(t.bytes)
			tasks[int(t.addr)] = [t.kind, b]
			if t.kind == "preview":
				previews[int(t.addr)] = b
			elif t.kind == "layer":
				var a := _u32(b, L_EMITTER)
				if not layers_of.has(a):
					layers_of[a] = []
				layers_of[a].append(b)
		var recs := Marshalls.base64_to_raw(fr.records)
		for pb in previews.values():
			var n := mini(pb.decode_s32(P_BODY_N) + pb.decode_s32(P_WEAPON_N), RECORDS_SIDE / RECORD_SIZE)
			var side: int = pb[P_SIDE] & 1
			var key := [side, pb.decode_u16(P_ID), pb.decode_s16(P_VARIANT), int(fr.weapons[side])]
			if n <= 0 or pb.decode_s32(P_STEP) == 0 or keys.has(key) or key[1] >= SelectSmoke.BODY_IDS:
				continue
			keys[key] = true
			var want := SelectSmoke.records(key[1], key[2], key[3])
			var ok := want.size() == n
			for i in mini(n, want.size()):
				var o: int = side * RECORDS_SIDE + i * RECORD_SIZE
				var r: Dictionary = want[i]
				var vals := [r.size.x, r.size.y, r.size.z, r.size.w, r.offset.x, r.offset.y, r.offset.z, float(r.bone)]
				for j in 8:
					ok = ok and near(recs.decode_float(o + 4 * j), vals[j])
			if not ok:
				bad_records += 1
				print("  records of side %d id 0x%x variant %d weapon %d differ" % key)
		for a in tasks:
			var kind: String = tasks[a][0]
			var b: PackedByteArray = tasks[a][1]
			var pa := _u32(b, E_PREVIEW) if kind == "emitter" else 0
			if kind != "emitter" or not previews.has(pa) or _u32(b, E_DETACHED) != 0 or layers_of.get(a, []).size() != 3:
				continue
			var pb: PackedByteArray = previews[pa]
			var idx := b.decode_s16(T_INDEX)
			var ident := [a, idx, pb.decode_u32(0x80)]
			if pb.decode_s32(P_STEP) != -1 or seen.has(ident) or pb.decode_u16(P_ID) >= SelectSmoke.BODY_IDS:
				continue
			seen[ident] = true
			var side: int = pb[P_SIDE] & 1
			var src := SelectSmoke.records(pb.decode_u16(P_ID), pb.decode_s16(P_VARIANT), int(fr.weapons[side]))
			var e: SelectSmoke.Emitter
			var sm := SelectSmoke.new()
			if idx < src.size():
				e = sm.emitter(idx, src[idx].bone, src[idx].size, src[idx].offset, 0)
			elif idx - src.size() < SelectSmoke.EXTRAS.size():
				var x: Array = SelectSmoke.EXTRAS[idx - src.size()]
				e = sm.emitter(idx, x[0], x[1], x[2], 0)
			else:
				continue
			emitters += 1
			var why := []
			for j in 4:
				if not near(b.decode_float(E_BOX + 4 * j), e.box[j]):
					why.append("box %d %f != %f" % [j, b.decode_float(E_BOX + 4 * j), e.box[j]])
			for j in 3:
				if not near(b.decode_float(E_OFFSET + 4 * j), e.offset[j]) or not near(b.decode_float(E_POINT + 4 * j), e.point[j]):
					why.append("offset / point %d" % j)
			if not near(b.decode_float(E_CENTRE), e.centre):
				why.append("centre")
			if _u32(b, E_BONE) != e.bone:
				why.append("bone %d != %d" % [_u32(b, E_BONE), e.bone])
			for lb in layers_of[a]:
				var k := _u32(lb, L_KIND)
				var ys := e.layers.filter(func(y): return y.kind == k)
				if ys.size() != 1:
					why.append("layer kind %d" % k)
					continue
				var y: SelectSmoke.Layer = ys[0]
				if lb.decode_u16(L_COUNT) != y.count or not near(lb.decode_float(L_SIZE), y.size):
					why.append("layer %d count %d / %d size %f / %f" % [k, lb.decode_u16(L_COUNT), y.count, lb.decode_float(L_SIZE),
							y.size])
			if not why.is_empty():
				bad += 1
				if bad <= 10:
					print("  emitter %x index %d: %s" % [a, idx, "; ".join(why)])
	print("capture: %d record sets (%d differ), %d emitter inits (%d differ)" % [keys.size(), bad_records, emitters, bad])
	check(keys.size() > 0 and emitters > 0, "the capture holds the select's smoke")
	check(bad_records == 0 and bad == 0, "records and emitter inits match the game")
