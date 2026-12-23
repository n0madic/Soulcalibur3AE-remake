extends SceneTree
## Tests of Inferno's flames (engine/inferno_flames.gd, docs/formats/stage-geometry.md 3.1 type 18) and of the four lights they throw
## (engine/inferno_lights.gd, docs/formats/root-a4.md 4.1 "The lights of tasks").
## With SC3_FLAME_CAPTURE=<absolute path of work/captures/flame_attract1.json> (tools/flame_capture.py: Inferno in an attract bout) every
## flame, its glow, every particle of the pool and every light is stepped once from the game's frame k with the matrices and the
## hits of frame k + 1 and the random draws that frame shows, and compared with the game's frame k + 1; so are the first frames he
## is drawn and what the constructors and inits make.
##
##   godot --headless --path remake --script res://tests/test_inferno_flames.gd

const TOL := 2e-4
const FIGHTER := "res://assets/fighter_0104.glb"
const STAGE := "res://assets/stage_0040.glb"
const LIGHT_AT := 0x90
const SPRITE_AT := 0x70
const SPRITE := 0x50
const MADE_BYTES := [0x0d, 0x34, 0x35, 0x36, 0x37, 0x49]
const MADE_WORDS := [0x38, 0x3c, 0x44, 0x48, 0x4c, 0x50, 0x58, 0x5c]

var failures := 0


## The game's random draws, handed out in the order the port asks for them, whichever generator it asks.
class Draws extends GameRng:
	var queue: Array = []

	func next() -> float:
		return queue.pop_front() if not queue.is_empty() else 0.5

	func rand() -> int:
		return int(next())

	func libc_float() -> float:
		return next()

	func tt_float() -> float:
		return next()

	func taus_float() -> float:
		return next()

	func mrg_float() -> float:
		return next()

	func pm_float() -> float:
		return next()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_flames_unit()
	_pool_unit()
	_hit_unit()
	_lights_unit()
	_asset()
	await _viewer()
	var path := OS.get_environment("SC3_FLAME_CAPTURE")
	if path != "":
		_capture(path)
	BoutHarness.dispose_all()
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


static func _bones(slot: int) -> Vector3:
	return Vector3(slot, 1.0, -slot)


static func _level(_x: float, _z: float) -> float:
	return 0.0


func _flames_unit() -> void:
	var fl := InfernoFlames.new(GameRng.seeded(7))
	check(fl.flames.size() == 23 and fl.sparks.is_empty(), "23 flames, the pool not filled yet")
	check(fl.flames.all(func(f: InfernoFlames.Flame) -> bool: return f.half >= 0.25 and f.half <= 0.35), "the flames' sizes")
	var was := fl.flames[0].phase[0]
	fl.step(_bones, 0, _level, 0, false)
	check(not fl.shown and fl.flames[0].phase[0] == was and fl.flames[0].base == Vector3.ZERO, "he is not drawn: the flames stand still")
	check(fl.sparks.size() == 184 and fl.sparks.all(func(p: InfernoFlames.Spark) -> bool: return p.at.is_equal_approx(p.speed) and not p.shown),
			"the pool is filled and steps once at the load")
	fl.step(_bones, 0, _level, 1, false)
	check(fl.sparks.all(func(p: InfernoFlames.Spark) -> bool: return p.at.is_equal_approx(p.speed)), "then it stands still too")
	fl.step(_bones, 0, _level, 0)
	check(fl.shown and fl.sparks[0].at.is_equal_approx(fl.sparks[0].speed * 2.0), "it goes on once he is drawn")
	check(fl.flames[0].base.is_equal_approx(_bones(2) + Vector3(0, fl.flames[0].half * 0.5, 0)), "the head's flame sits on its bone")
	var arm := fl.flames[1]
	check(arm.base.is_equal_approx((_bones(3) + Vector3(0, arm.half * 0.5, 0)) * InfernoFlames.FOLLOW), "another comes from the origin, 0.3 of the way a frame")
	for i in 60:
		fl.step(_bones, 0, _level, i + 1)
	for f in fl.flames:
		var on := _bones(f.slot)
		if f.slot == 0x17:
			on = _bones(15).lerp(_bones(16), 0.5)
		elif f.slot == 0x18:
			on = _bones(19).lerp(_bones(20), 0.5)
		check(f.base.distance_to(on + Vector3(0, f.half * 0.5, 0)) < 1e-3, "flame %d is at its bone" % f.slot)
		check(f.at.distance_to(f.base) <= 0.1 * sqrt(3.0) + 1e-5 and f.at.y >= f.base.y, "flame %d sways 0.1 about it, not below" % f.slot)
		check(f.glow_at == Vector3(f.at.x, 0.0, f.at.z), "its glow lies under it")
		check(absf(f.glow_size - 3.0 * 0.84975 * 0.33 / (f.at.y * 0.5 + 0.5)) < 1e-5, "the glow's size")
	fl.step(func(_s: int) -> Vector3: return Vector3(0, -2, 0), 0, _level, 61)
	check(fl.flames[0].glow_at.y == -10.0, "the glow of a flame under the floor 10 m below it")


## The pool takes every flame's particle every third frame and never runs out.
func _pool_unit() -> void:
	var fl := InfernoFlames.new(GameRng.seeded(3))
	for i in range(0, 90):
		fl.step(_bones, 0, _level, i)
		var on := fl.sparks.filter(func(p: InfernoFlames.Spark) -> bool: return p.shown).size()
		if i == 20:
			check(on == 0, "the pool starts spent for 8 beats")
		elif i >= 60:
			check(on == 23 * (7 if i % 3 == 2 or i % 3 == 1 else 7), "%d particles on frame %d" % [on, i])
	var ages := {}
	for p in fl.sparks:
		if p.shown:
			ages[snappedf(p.alpha, 1e-4)] = true
			check(p.half > 0.0 and p.half <= 1.133 * 0.15 + 1e-6 and p.alpha > 0.0, "a particle's size and alpha fall together")
	check(ages.size() == 7, "seven ages of particles (%d)" % ages.size())


func _hit_unit() -> void:
	var fl := InfernoFlames.new(GameRng.seeded(5))
	for i in 10:
		fl.step(_bones, 0, _level, i)
	var f := fl.flames[1]
	check(f.sway == InfernoFlames.CALM, "calm without hits")
	fl.step(_bones, 1, _level, 10)
	var push := f.push
	check(push >= 0.03 - 0.0025 - 1e-6 and push <= 0.05 and f.sway > 0.12, "a hit pushes the flames (%f, %f)" % [push, f.sway])
	fl.step(_bones, 1, _level, 11)
	check(absf(f.push - (push - 0.0025)) < 1e-6, "the push falls while the hits stay")
	for i in 40:
		fl.step(_bones, 2 + i, _level, 12 + i)
	check(f.sway == InfernoFlames.SWAY_MAX, "0.8 at most (%f)" % f.sway)
	var steps := 0
	while f.sway > InfernoFlames.CALM and steps < 200:
		fl.step(_bones, 0, _level, 60 + steps)
		steps += 1
	check(steps >= 30 and steps <= 52, "calm again after the wait and 30 frames (%d)" % steps)


func _lights_unit() -> void:
	var sl := StageLights.new()
	sl.rng = GameRng.seeded(9)
	var at := Transform3D(Basis(Vector3.UP, PI / 2), Vector3(5, 1, 5))
	var il := InfernoLights.new(func(_slot: int) -> Transform3D: return at)
	sl.tasks.append(il)
	il.step(sl)
	check(sl.chans[1].size() == 4 and sl.chans[2].size() == 4, "four lights on both fighters' channels")
	for i in 4:
		var l: PackedByteArray = il.shades[i].obj
		var p := StageLights.gv(l, 0x90)
		check((Vector3(p.x, p.y, p.z) - at * (InfernoLights.ROWS[i][0] as Vector3)).length() <= 0.1 * sqrt(2.0) + 1e-5, "light %d sways about its point" % i)
		check(l.decode_s32(0x58) == i and StageLights.gf(l, 0x4c) == 3.0 and l[0xd] == 0, "light %d: its diffuse group, range 3, not dark" % i)
		var hsv := StageLights.gv(l, 0xa0)
		check(absf(hsv.x - float(InfernoLights.ROWS[i][2])) <= 0.0501 and hsv.z == 3.0, "light %d's colour" % i)
	il.end(sl)
	check(sl.chans[1].is_empty() and sl.chans[2].is_empty() and sl.tasks.is_empty(), "gone with the model")


## His model alone carries the flames' textures.
func _asset() -> void:
	if not ResourceLoader.exists(FIGHTER):
		return
	var root: Node = (load(FIGHTER) as PackedScene).instantiate()
	var ex: Dictionary = root.get_meta("extras", {})
	if ex.is_empty():
		for c in root.find_children("*", "", true, false):
			if c.has_meta("extras") and (c.get_meta("extras") as Dictionary).has("sc3_light"):
				ex = c.get_meta("extras")
	var fl := InfernoFlames.of_extras(ex, GameRng.seeded(0))
	check(fl != null and fl.sheets.size() == 2, "fighter_0104.glb holds the flames' two textures (make assets, make import)")
	if fl:
		check(fl.sheets[0].get_size() == Vector2(256, 256) and fl.sheets[1].get_size() == Vector2(32, 32), "their sizes")
	check(InfernoFlames.of_extras({}, GameRng.seeded(0)) == null, "none for another fighter")
	root.free()


## The viewer's bout: Inferno's side alone has the flames and the lights, both go with his files.
func _viewer() -> void:
	const OTHER := "res://assets/fighter_0008.glb"
	const OTHER_MOTIONS := "res://assets/motions_0608.glb"
	var motions := ViewerArgs.cli_motions(FIGHTER, "")
	for f: String in [STAGE, FIGHTER, motions, OTHER, OTHER_MOTIONS]:
		if not ResourceLoader.exists(f):
			print("viewer check skipped (no %s: run make import)" % f)
			return
	BoutViewer.next_bout = BoutSetup.files(STAGE, FIGHTER, motions, "", OTHER, OTHER_MOTIONS)
	var w: BoutViewer = load("res://viewer/viewer.gd").new()
	root.add_child(w)
	w.set_process(false)
	await process_frame                                     # its _ready
	for i in 40:
		w._vm_tick()
		w._light_ticks(1)
	var fl: InfernoFlames = w.side_flames[0]
	check(fl != null and w.side_flames[1] == null, "his side's flames, none of Mitsurugi's")
	check(w.side_lights[0] is InfernoLights and w.side_lights[1] == null and (w.side_lights[0] as InfernoLights).shades.size() == 4, "his four lights")
	if fl:
		var r := w.rigs[0]
		check(fl.shown and fl.flames[0].base.distance_to(r.slot_world(2).origin + Vector3(0, fl.flames[0].half * 0.5, 0)) < 1e-4, "a flame on his bone")
		check(fl.drawer.items.size() > 23 * 2 and fl.sparks.any(func(p: InfernoFlames.Spark) -> bool: return p.shown), "drawn with glows and particles")
		w._side_files(w.rigs[1])
		check(w.side_flames[0] == fl, "the other side's files leave them")
		var nodes := fl.drawer._nodes.duplicate()
		r.extras = {}
		w._side_files(r)
		check(w.side_flames[0] == null and not nodes.is_empty() and nodes.all(func(n: Node) -> bool: return n.is_queued_for_deletion()),
				"another fighter's files put them out")
	check(await BoutHarness.drain_sounds(self, w), "the sounds let go")
	w.queue_free()
	await process_frame
	BoutViewer.next_bout = null


# ------------------------------------------------------------------------------------------------------------- the capture
static func _b(s: String) -> PackedByteArray:
	return Marshalls.base64_to_raw(s)


static func _v(b: PackedByteArray, o: int) -> Vector3:
	return Vector3(b.decode_float(o), b.decode_float(o + 4), b.decode_float(o + 8))


## The matrix `slot` of frame `f` (its array `index`): engine rows as a Transform3D.
static func _matrix(b: PackedByteArray, slot: int) -> Transform3D:
	var o := 0x40 * slot
	return Transform3D(Basis(_v(b, o), _v(b, o + 0x10), _v(b, o + 0x20)), _v(b, o + 0x30))


func _capture(path: String) -> void:
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var by := {flame = [], glow = [], pool = [], light = [], root = []}
	for t in cap.tasks:
		by[cap.tasks[t]].append(t)
	var n := {frames = 0, flame = 0, hit = 0, calm = 0, glow = 0, spark = 0, light = 0, cell = 0}
	var bad := {}
	var frames: Array = cap.frames
	_loaded(by, frames[0])
	for k in range(1, frames.size()):
		var a: Dictionary = frames[k - 1]
		var b: Dictionary = frames[k]
		var steps := roundi((_b(b.tasks[by.flame[0]]).decode_float(0x114) - _b(a.tasks[by.flame[0]]).decode_float(0x114)) / InfernoFlames.RATES.y)
		if steps == 1:
			n.frames += 1
			_flame_step(by, a, b, n, bad)
		_light_step(by.light, a, b, n, bad)
	print("%s: %s" % [path.get_file(), n])
	check(bad.is_empty(), "the capture: %s" % bad)
	check(n.flame > 1000 and n.spark > 1000 and n.light > 100 and n.hit > 0, "the capture shows them all")


## The load's first tick, before he is drawn: the pool ran its init and one update, the flames neither.
func _loaded(by: Dictionary, a: Dictionary) -> void:
	var flame := _b(a.tasks[by.flame[0]])
	check(int(a.drawn) == 0 and _v(flame, 0x100) == Vector3.ZERO, "the capture starts at the load")
	var sprites := _b(a.sprites)
	var speeds := _b(a.speeds)
	var off := 0
	for i in InfernoFlames.PARTICLES:
		var v := _v(speeds, 16 * i)
		off += int(_v(sprites, SPRITE * i).distance_to(v) > 1e-7 or sprites[SPRITE * i + 0x4c] != 0 or absf(v.x) > 0.005 or absf(v.z) > 0.005
				or v.y < 0.0 or v.y > 0.01 or absf(sprites.decode_float(SPRITE * i + 0x2c) - (InfernoFlames.SPARK_COLOUR.a - InfernoFlames.SPARK_FADE)) > 1e-6)
	check(off == 0, "the pool is one step on from its init (%d off)" % off)


func _off(key: String, d: float, bad: Dictionary, k: int) -> void:
	if d > TOL:
		var old: Array = bad.get(key, [0.0, 0, k])
		bad[key] = [maxf(old[0], d), old[1] + 1, old[2]]


## The tick's frame counter modulo 3: the read after it may see the next VSync's already.  The flames' cells move on when the counter + 1 is
## a multiple of 3, the particles' lives fall when it is one itself.
func _beat(by: Dictionary, a: Dictionary, b: Dictionary, bad: Dictionary) -> int:
	var cells: int = by.flame.filter(func(t: String) -> bool:
			return _b(a.tasks[t]).decode_u16(SPRITE_AT + 0x48) != _b(b.tasks[t]).decode_u16(SPRITE_AT + 0x48)).size()
	var v_a := _b(a.speeds)
	var v_b := _b(b.speeds)
	var lives := 0
	for i in InfernoFlames.PARTICLES:
		lives += int(v_a.decode_float(16 * i + 12) != v_b.decode_float(16 * i + 12))
	var beat := 2 if cells > 0 else 0 if lives > 0 else 1
	if cells not in [0, InfernoFlames.FLAMES] or cells > 0 and lives > 0 or (int(b.vsync) - beat) % 3 == 2:
		bad["the beat"] = [cells, lives, int(b.vsync)]
	return beat


func _flame_step(by: Dictionary, a: Dictionary, b: Dictionary, n: Dictionary, bad: Dictionary) -> void:
	var draws := Draws.new()
	var fl := InfernoFlames.new(draws)
	var now := _b(b.arrays[int(b.index)])
	var frame := _beat(by, a, b, bad)
	var was := {}
	var on := {}
	for t in by.flame:
		var ta := _b(a.tasks[t])
		was[ta.decode_s8(0xd0)] = ta
		on[ta.decode_s8(0xd0)] = _b(b.tasks[t])
	var sp_a := _b(a.sprites)
	var sp_b := _b(b.sprites)
	var v_a := _b(a.speeds)
	var v_b := _b(b.speeds)
	for i in InfernoFlames.PARTICLES:
		var p := InfernoFlames.Spark.new()
		p.at = _v(sp_a, SPRITE * i)
		p.alpha = sp_a.decode_float(SPRITE * i + 0x2c)
		p.half = sp_a.decode_float(SPRITE * i + 0x30)
		p.cell = sp_a.decode_u16(SPRITE * i + 0x48)
		p.shown = sp_a[SPRITE * i + 0x4c] != 0
		p.mirror = sp_a[SPRITE * i + 0x4d] != 0
		p.speed = _v(v_a, 16 * i)
		p.life = v_a.decode_float(16 * i + 12)
		fl.sparks.append(p)
	var fed: Array = range(InfernoFlames.PARTICLES).filter(func(i: int) -> bool: return fl.sparks[i].life <= 0.0)
	for f in fl.flames:
		var ta: PackedByteArray = was[f.slot]
		var tb: PackedByteArray = on[f.slot]
		for i in 3:
			f.phase[i] = ta.decode_float(0x110 + 4 * i)
		f.sway = ta.decode_float(0x11c)
		f.hits = ta.decode_s32(0x120)
		f.push = ta.decode_float(0x124)
		f.level = ta.decode_float(0x128)
		f.clock = ta.decode_float(0x2c)
		f.span = ta.decode_float(0x12c)
		f.wait = ta.decode_float(0x130)
		f.base = _v(ta, 0x100)
		f.half = ta.decode_float(SPRITE_AT + 0x30)
		f.cell = ta.decode_u16(SPRITE_AT + 0x48)
		f.mirror = ta[SPRITE_AT + 0x4d] != 0
		check(f.half >= 0.25 + (0.05 if f.slot in InfernoFlames.LARGE else 0.0) - 1e-6 and f.half < 0.35, "flame %d's size %f" % [f.slot, f.half])
		if int(b.hits) > 0 and int(b.hits) != f.hits:
			n.hit += 1
			draws.queue.append_array([(tb.decode_float(0x124) + 0.0025 - 0.03) / 0.02, tb.decode_float(0x130) / 20.0])
			for r: float in draws.queue.slice(-2):
				if r < -1e-4 or r > 1.0001:
					bad["a hit's draw"] = r
		elif f.sway > InfernoFlames.CALM:
			n.calm += 1
		if frame % 3 == 0:
			if not fed.is_empty():
				draws.queue.append(float((sp_b.decode_u16(SPRITE * int(fed.pop_front()) + 0x48) - 1) >> 3) / 8.0 + 0.01)
		if (frame + 1) % 3 == 0 and (f.cell + 1) & 7 == 0:
			n.cell += 1
			draws.queue.append_array([float(tb.decode_u16(SPRITE_AT + 0x48) >> 3), float(tb[SPRITE_AT + 0x4d])])
	fl.step(func(slot: int) -> Vector3: return _matrix(now, slot).origin, int(b.hits), func(_x: float, _z: float) -> float:
			return 0.0, frame, int(b.drawn) != 0)
	if not draws.queue.is_empty():
		bad["draws left"] = [draws.queue.size(), n.frames]
	for f in fl.flames:
		var tb: PackedByteArray = on[f.slot]
		n.flame += 1
		var what := "flame %d " % f.slot
		_off(what + "base", f.base.distance_to(_v(tb, 0x100)), bad, n.frames)
		_off(what + "place", f.at.distance_to(_v(tb, SPRITE_AT)), bad, n.frames)
		for w in [["sway", f.sway, 0x11c], ["push", f.push, 0x124], ["level", f.level, 0x128], ["clock", f.clock, 0x2c], ["wait", f.wait, 0x130],
				["phase", f.phase[0], 0x110], ["phase z", f.phase[2], 0x118]]:
			_off(what + w[0], absf(w[1] - tb.decode_float(w[2])), bad, n.frames)
		_off(what + "cell", absf(f.cell - tb.decode_u16(SPRITE_AT + 0x48)), bad, n.frames)
		_off(what + "mirror", absf(int(f.mirror) - tb[SPRITE_AT + 0x4d]), bad, n.frames)
		for c in 4:
			_off(what + "colour", absf(InfernoFlames.FLAME_COLOUR[c] - tb.decode_float(SPRITE_AT + 0x20 + 4 * c)), bad, n.frames)
	for t in by.glow:
		var tb := _b(b.tasks[t])
		var under: Array = fl.flames.filter(func(f: InfernoFlames.Flame) -> bool:
				return absf(f.at.x - tb.decode_float(0xb0)) < 1e-5 and absf(f.at.z - tb.decode_float(0xb8)) < 1e-5)
		if under.is_empty():
			_off("a glow's place", 1.0, bad, n.frames)
			continue
		var f: InfernoFlames.Flame = under[0]
		n.glow += 1
		fl._glow(f, tb.decode_float(0xb4) + (InfernoFlames.GLOW_UNDER if tb.decode_float(0xb4) < -5.0 else 0.0))
		_off("a glow's height", absf(f.glow_at.y - tb.decode_float(0xb4)), bad, n.frames)
		_off("a glow's size", absf(f.glow_size - tb.decode_float(0x80)), bad, n.frames)
		for c in 4:
			_off("a glow's colour", absf(InfernoFlames.GLOW_COLOUR[c] - tb.decode_float(0xd0 + 4 * c)), bad, n.frames)
	for i in fl.sparks.size():
		var p := fl.sparks[i]
		_off("a particle's life", absf(p.life - v_b.decode_float(16 * i + 12)), bad, n.frames)
		_off("a particle shown", absf(int(p.shown) - sp_b[SPRITE * i + 0x4c]), bad, n.frames)
		if v_b.decode_float(16 * i + 12) <= 0.0 and v_a.decode_float(16 * i + 12) <= 0.0:
			continue
		n.spark += 1
		_off("a particle's place", p.at.distance_to(_v(sp_b, SPRITE * i)), bad, n.frames)
		_off("a particle's alpha", absf(p.alpha - sp_b.decode_float(SPRITE * i + 0x2c)), bad, n.frames)
		_off("a particle's size", absf(p.half - sp_b.decode_float(SPRITE * i + 0x30)), bad, n.frames)
		_off("a particle's cell", absf(p.cell - sp_b.decode_u16(SPRITE * i + 0x48)), bad, n.frames)
		_off("a particle's mirror", absf(int(p.mirror) - sp_b[SPRITE * i + 0x4d]), bad, n.frames)
		for c in 3:
			_off("a particle's colour", absf(InfernoFlames.SPARK_COLOUR[c] - sp_b.decode_float(SPRITE * i + 0x20 + 4 * c)), bad, n.frames)


func _light_step(tasks: Array, a: Dictionary, b: Dictionary, n: Dictionary, bad: Dictionary) -> void:
	var now := _b(b.arrays[int(b.index)])
	var sl := StageLights.new()
	var draws := Draws.new()
	sl.rng = draws
	var il := InfernoLights.new(func(slot: int) -> Transform3D: return _matrix(now, slot))
	il.step(sl)                                                  # the port's own objects
	var made := il.shades.map(func(s: InfernoLights.Fire) -> PackedByteArray: return s.obj.duplicate())
	var wants := {}
	for t in tasks:
		var ta := _b(a.tasks[t])
		var i := ta.decode_u16(0x5c)
		var s: InfernoLights.Fire = il.shades[i]
		for k in 4:
			s.phase[k] = ta.decode_float(0x60 + 4 * k)
		wants[i] = _b(b.tasks[t])
	for i in 4:
		for k in 4:
			var from: float = il.shades[i].phase[k]
			var r := fposmod((wants[i] as PackedByteArray).decode_float(0x60 + 4 * k) - from, 1.0) / float(InfernoLights.RATES[k])
			if r > 1.001:                                        # not one step on
				return
			draws.queue.append(r)
	if draws.queue.all(func(r: float) -> bool: return r == 0.0):
		return
	il.step(sl)
	for i in 4:
		n.light += 1
		var s: InfernoLights.Fire = il.shades[i]
		var tb: PackedByteArray = wants[i]
		var want := tb.slice(LIGHT_AT, LIGHT_AT + StageLights.LIGHT_SIZE)
		for o in [0x90, 0x94, 0x98, 0x9c, 0xa0, 0xa4, 0xa8, 0xac]:
			_off("light %d +%x" % [i, o], absf(StageLights.gf(s.obj, o) - StageLights.gf(want, o)), bad, n.light)
		if tb.decode_u32(0x58) != s.mask:
			bad["the lights' channels"] = tb.decode_u32(0x58)
		for o in MADE_BYTES:
			if made[i][o] != want[o]:
				bad["light %d made +%x" % [i, o]] = [made[i][o], want[o]]
		for o in MADE_WORDS:
			if made[i].decode_u32(o) != want.decode_u32(o):
				bad["light %d made +%x" % [i, o]] = [made[i].decode_u32(o), want.decode_u32(o)]
