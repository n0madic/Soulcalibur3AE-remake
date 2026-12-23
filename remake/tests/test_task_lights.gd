extends SceneTree
## Tests of the lights that belong to tasks of a bout's scene: the two of the lighted clip player (engine/clip_lights.gd, stage
## a4/0236) and Abyss's five dark ones on his opponent (engine/abyss_lights.gd), docs/formats/root-a4.md 4.1 "The lights of tasks".
## With SC3_TASK_LIGHTS_CAPTURE=<absolute paths of work/captures/light_abyss0236.json and light_abyss0040.json, comma-separated>
## (`tools/light_capture.py capture --fighters 0x26,0x1 --force 13 --tasks 0x4b21f0,0x4b2250,0x4b2220,0x4b2280`) every task's
## update is stepped once from the game's frame k with the inputs of frame k + 1 (the player's element, the view, the channel
## points, Abyss's slot 3 and distance, the random draws the phases' steps imply) and its light object compared with the game's
## frame k + 1, and the objects the port makes with the captured ones.  What the evaluation makes of them:
## test_stage_lights.gd with SC3_LIGHT_CAPTURE on the same files.
##
##   godot --headless --path remake --script res://tests/test_task_lights.gd

const SL := preload("res://tests/test_stage_lights.gd")
const TOL := 1e-4
const V_ABYSS := "4b21f0"                   # the tasks' A10 vtables (light_capture.py --tasks)
const V_LAMP := "4b2250"
const V_COPY := "4b2220"
const V_PLAYER := "4b2280"
const LAMP_AT := 0x90                       # the light object in each task
const COPY_AT := 0x70
const SHADE_AT := 0x80
## What the tasks' inits write and their updates leave alone: bytes, then words.
const MADE_BYTES := [0x0d, 0x34, 0x35, 0x36, 0x37]
const MADE_WORDS := [0x38, 0x3c, 0x48, 0x4c, 0x50, 0x58, 0x5c]
const STAGE := "res://assets/stage_0236.glb"
## The kinds on the channels 0 .. 2 of 0236 once its load showed the stage [C capture load_tasks0236.json, tools/test_intro_capture.py].
const SHOWN_KINDS := [[5, 4, 8, 2, 2, 2, 1], [5, 5, 4, 8, 2, 7, 7, 7, 2, 6, 6, 1], [5, 5, 4, 8, 2, 7, 7, 7, 2, 6, 6, 1]]

var failures := 0


## The game's random draws, handed out in the order the port asks for them, whichever generator it asks.
class Draws extends GameRng:
	var queue: Array = []

	func next() -> float:
		return queue.pop_front() if not queue.is_empty() else 0.5

	func libc_float() -> float:
		return next()

	func mt_float() -> float:
		return next()

	func pm_float() -> float:
		return next()

	func tt_float() -> float:
		return next()

	func taus_float() -> float:
		return next()


func _init() -> void:
	_abyss_unit()
	_abyss_darkens()
	_clip_unit()
	_stage_file()
	for path in OS.get_environment("SC3_TASK_LIGHTS_CAPTURE").split(",", false):
		_capture(path)
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


## A light table of an ambient (value 0.5) and a view light on the background's channel and on the fighters'.
static func _table() -> PackedByteArray:
	var t := PackedByteArray()
	t.resize(0x50 + 4 * 0xb0)
	t[0] = 4
	t[1] = 2
	for i in 4:
		var o := 0x50 + 0xb0 * i
		t.encode_u32(o + 0x20, 0x80000001 if i < 2 else 0x80000006)
		t[o + 0x24] = 5 if i % 2 == 0 else 9
		t.encode_float(o + 0x18, 0.5)
		t.encode_float(o + 0x1c, 1.0)
		t.encode_float(o + 0x84, 1.0)
		t.encode_float(o + 0x88, 1.0)
	return t


static func _value(s: AbyssLights.Shade) -> float:
	return StageLights.gf(s.obj, 0xa8)


func _abyss_unit() -> void:
	var sl := StageLights.new()
	sl.load_table(_table())
	var state := {at = Vector3(1, 2, 3), d = 0.5}
	var a := AbyssLights.new(0, func() -> Vector3: return state.at, func() -> float: return state.d)
	sl.tasks.append(a)
	var before: int = sl.chans[2].size()
	a.step(sl)
	check(a.shades.size() == 5 and sl.chans[2].size() == before + 5, "five lights on the opponent's channel (%d)" % [sl.chans[2].size() - before])
	check(sl.chans[1].size() == before and not a.shades.any(func(s: AbyssLights.Shade) -> bool: return s.obj[0xd] != 1), "none on his own, all dark")
	check(a.shades.slice(0, 4).all(func(s: AbyssLights.Shade) -> bool:
			return StageLights.gv(s.obj, 0x90) == Vector4(1, 2, 3, 1) and s.obj.decode_s32(0x58) == a.shades.find(s)), "a point a group at his slot 3")
	var dim: AbyssLights.Shade = a.shades[4]
	for row in [[0.5, 0.5], [1.0, 0.5], [2.0, 0.25], [2.5, 0.125], [2.999, 0.00025], [3.0, 0.0], [9.0, 0.0]]:
		state.d = row[0]
		a.step(sl)
		check(absf(_value(dim) - float(row[1])) < 1e-6, "the ambient at %.3f m: %f, want %f" % [row[0], _value(dim), row[1]])
	var low := 9.0
	var high := -9.0
	for i in 400:
		a.step(sl)
		low = minf(low, StageLights.gf(dim.obj, 0x44))
		high = maxf(high, StageLights.gf(dim.obj, 0x44))
	check(low >= 0.5 and low < 0.51 and high <= 1.0 and high > 0.99, "the level breathes between 0.5 and 1 (%f .. %f)" % [low, high])
	sl.load_table(_table())                                   # a table's reset unlinks them, their next update links them again
	check(sl.chans[2].size() == before, "the reset took them off")
	a.step(sl)
	check(sl.chans[2].size() == before + 5, "on the channel again after the new table")
	a.end(sl)
	check(sl.chans[2].size() == before and sl.tasks.is_empty(), "gone with the model")
	var b := AbyssLights.new(1, func() -> Vector3: return Vector3.ZERO, func() -> float: return 9.0)
	b.step(sl)
	check(sl.chans[1].size() == before + 5 and sl.chans[2].size() == before, "P2's lights are on P1's channel")


## The evaluation: Abyss close by takes light from his opponent's ambient, not from his own.
func _abyss_darkens() -> void:
	var amb := func(near: bool, ch: int) -> float:
		var sl := StageLights.new()
		sl.load_table(_table())
		if near:
			sl.tasks.append(AbyssLights.new(0, func() -> Vector3: return Vector3.ZERO, func() -> float: return 1.0))
		for i in 3:
			sl.add_point(ch, Vector3(0, 1, 1))
			sl.step()
		return (sl.block(ch).ambient as Color).r
	check(amb.call(true, 2) < amb.call(false, 2) - 0.1, "the opponent's ambient falls (%f of %f)" % [amb.call(true, 2), amb.call(false, 2)])
	check(is_equal_approx(amb.call(true, 1), amb.call(false, 1)), "his own stays (%f of %f)" % [amb.call(true, 1), amb.call(false, 1)])


static func _stage(at: Vector3) -> StageAnim:
	var anim := StageAnim.new({})
	anim.players = [{"array": 0, "lighted": true}]
	anim.arrays[0] = 0
	anim.mem[ClipLights.MATRIX * ClipLights.ELEMENT] = Transform3D(Basis.IDENTITY, at)
	return anim


func _clip_unit() -> void:
	var sl := StageLights.new()
	sl.load_table(_table())
	var anim := _stage(Vector3(4, 5, 6))
	ClipLights.attach(anim, sl)
	check(sl.tasks.size() == 1, "one task for the lighted player")
	if sl.tasks.size() != 1:
		return
	var cl: ClipLights = sl.tasks[0]
	var before := [sl.chans[0].size(), sl.chans[1].size(), sl.chans[2].size()]
	var sizes := func() -> Array: return [sl.chans[0].size() - before[0], sl.chans[1].size() - before[1], sl.chans[2].size() - before[2]]
	cl.step(sl)
	check(cl.lamps.is_empty(), "nothing before the stage's tasks are made")
	anim.stepped = true
	anim.hidden = true
	cl.step(sl)
	check(cl.lamps.size() == 2 and sizes.call() == [0, 0, 0], "made with the stage's tasks, off the lists while the stage is hidden (%s)" % [sizes.call()])
	anim.hidden = false
	sl.view = PackedFloat32Array([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1])
	var hu: ClipLights.Lamp = cl.lamps[1]
	StageLights.sv(hu.obj, 0xb0, Vector4(0, 0, -1, 1))
	sl.add_point(1, Vector3(4, 5, 6))
	sl.add_point(2, Vector3(4, 5, -18))
	cl.step(sl)
	check(sizes.call() == [1, 2, 2], "bgLight on the stage's channel, huLight and a dark copy on each fighter's (%s)" % [sizes.call()])
	check(hu.lean == -1.0 and absf(StageLights.gf(hu.copies[0].obj, 0xa8) - 0.5) < 1e-6 and absf(StageLights.gf(hu.copies[1].obj, 0xa8)) < 1e-6,
			"the ambient taken away within 15 m, kept past 20 m (%s)" % [hu.copies.map(func(c: StageLights.Copy) -> float: return StageLights.gf(c.obj, 0xa8))])
	var p := StageLights.gv(hu.obj, 0x90)
	check((Vector3(p.x, p.y, p.z) - Vector3(4, 5, 6)).length() < 0.15 * 0.5 and p != Vector4(4, 5, 6, 0), "it sways about element 9 (%s)" % p)
	StageLights.sv(hu.obj, 0xb0, Vector4(0, 0, 1, 1))
	cl.step(sl)
	check(hu.copies.all(func(c: StageLights.Copy) -> bool: return StageLights.gf(c.obj, 0xa8) == 0.0), "no dark copy while the light shines along the view")
	sl.load_table(_table())
	var old := hu.copies.duplicate()
	cl.step(sl)
	check(sizes.call() == [1, 2, 2] and hu.copies.size() == 2 and hu.copies[0] != old[0], "a new table: linked again, new copies of its ambient (%s)" % [sizes.call()])


## The converted stage: its one lighted player (regression: an export without the mark leaves the stage without its lights).
func _stage_file() -> void:
	if not ResourceLoader.exists(STAGE):
		print("stage check skipped (no stage_0236.glb: make import)")
		return
	var node := (load(STAGE) as PackedScene).instantiate()
	var ex: Dictionary = node.get_node("stage").get_meta("extras", {})
	var anim := StageAnim.new(ex.get("sc3_stage_anim", {}))
	node.free()
	var sl := StageLights.new()
	ClipLights.attach(anim, sl)
	check(sl.tasks.size() == 1, "0236 has one lighted player (%d)" % sl.tasks.size())
	if sl.tasks.size() == 1:
		sl.load_table(Marshalls.base64_to_raw(ex.sc3_lights.table))
		anim.step(1.0 / 60.0, Transform3D.IDENTITY)
		sl.step()
		var kinds := range(3).map(func(ch: int) -> Array:
			return sl.chans[ch].map(func(n: Dictionary) -> int: return StageLights.kind_of(sl.lights[n.light])))
		check(kinds == SHOWN_KINDS, "the lists in the game's order (%s)" % [kinds])
		var p := (sl.tasks[0] as ClipLights).place()
		check(p.length() > 1.0 and p.length() < 60.0, "its element 9 lies in the stage (%s)" % p)


# ------------------------------------------------------------------------------------------------ against the game
static func _b(s: String) -> PackedByteArray:
	return Marshalls.base64_to_raw(s)


static func _wrap(x: float) -> float:
	return x - floorf(x)


## A captured task's light object off every channel.
static func _light(task: PackedByteArray, at: int) -> PackedByteArray:
	var l := task.slice(at, at + StageLights.LIGHT_SIZE)
	l.encode_u16(0x8, 0)
	return l


## The channel point of the frame's evaluation: the mean of the fighter's draws, zero when none was drawn (the shadow task's
## alone is in the sums), null when the sums were read after their reset.
static func _point(f: Dictionary, ch: int) -> Variant:
	var w := StageLights.gv(_b(f.eval), StageLights.POINTS + 0x10 * ch).w
	if w == 1.0:
		return Vector3.ZERO
	var p := SL._own_point(f, ch)
	return Vector3(p.x, p.y, p.z) if p.w > 0.0 else null


func _capture(path: String) -> void:
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var by := {V_ABYSS: [], V_LAMP: [], V_COPY: [], V_PLAYER: []}
	for t in cap.tasks:
		if by.has(cap.tasks[t]):
			by[cap.tasks[t]].append(t)
	var n := {shade = 0, lamp = 0, copy = 0, draws = 0, far = 0, off = 0}
	var bad := {}
	var frames: Array = cap.frames
	for k in frames.size() - 1:
		var a: Dictionary = frames[k]
		var b: Dictionary = frames[k + 1]
		if not a.clean or not b.clean or int(b.counter) != int(a.counter) + 1:
			continue
		if not by[V_ABYSS].is_empty():
			_abyss_step(by[V_ABYSS], a, b, n, bad)
		if not by[V_LAMP].is_empty():
			_clip_step(by, a, b, n, bad)
	print("%s: %d steps of Abyss's lights, %d of the player's, %d of the dark copies (%d fading with the distance, %d off), %d draws; differences %s"
			% [path.get_file(), n.shade, n.lamp, n.copy, n.far, n.off, n.draws, bad])
	check(n.shade + n.lamp > 0, "the capture has steps of the tasks")
	check(bad.is_empty(), "the tasks' lights match the game (%s)" % [bad])


## The draw in 0 .. 1 that took the phase `from` to `to` at `rate`.
func _draw(from: float, to: float, rate: float, n: Dictionary, bad: Dictionary) -> float:
	var r := _wrap(to - from) / rate
	n.draws += 1
	if r > 1.0 + TOL:
		bad["a draw past 1"] = maxf(bad.get("a draw past 1", 0.0), r)
	return r


func _same(got: PackedByteArray, want: PackedByteArray, fields: Array, what: String, bad: Dictionary) -> void:
	for o in fields:
		var d := absf(StageLights.gf(got, o) - StageLights.gf(want, o))
		if d > TOL:
			var key := "%s +%x" % [what, o]
			bad[key] = maxf(bad.get(key, 0.0), d)


func _made(got: PackedByteArray, want: PackedByteArray, what: String, bad: Dictionary) -> void:
	for o in MADE_BYTES:
		if got[o] != want[o]:
			bad["%s made +%x" % [what, o]] = [got[o], want[o]]
	for o in MADE_WORDS:
		if got.decode_u32(o) != want.decode_u32(o):
			bad["%s made +%x" % [what, o]] = [got.decode_u32(o), want.decode_u32(o)]


func _abyss_step(tasks: Array, a: Dictionary, b: Dictionary, n: Dictionary, bad: Dictionary) -> void:
	var side := _b(b.tasks[tasks[0]]).decode_s32(0x60)
	var s: Dictionary = b.body[side]
	var r: Array = s.rows[int(s.index)]
	var sl := StageLights.new()
	var draws := Draws.new()
	sl.rng = draws
	var al := AbyssLights.new(side, func() -> Vector3: return Vector3(r[0], r[1], r[2]), func() -> float: return float(b.distance[side]))
	al.step(sl)                                                 # the port's own objects
	var made := {}
	for i in al.shades.size():
		made[i] = al.shades[i].obj.duplicate()
	var order := []
	for t in tasks:
		var ta := _b(a.tasks[t])
		var i := ta.decode_s32(0x58)
		var sh: AbyssLights.Shade = al.shades[i]
		sl.drop(sh)
		sh.obj = _light(ta, SHADE_AT)
		sh.phase[0] = ta.decode_float(0x2c)
		order.append([i, _b(b.tasks[t])])
	order.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
	for e in order:
		draws.queue.append(_draw(al.shades[e[0]].phase[0], (e[1] as PackedByteArray).decode_float(0x2c), AbyssLights.BREATH_RATE, n, bad))
	al.step(sl)
	for e in order:
		var want := (e[1] as PackedByteArray).slice(SHADE_AT, SHADE_AT + StageLights.LIGHT_SIZE)
		n.shade += 1
		_same(al.shades[e[0]].obj, want, [0x44, 0x90, 0x94, 0x98, 0x9c, 0xa0, 0xa4, 0xa8, 0xac], "Abyss's light %d" % int(e[0]), bad)
		_made(made[e[0]], want, "Abyss's light %d" % int(e[0]), bad)
		if (e[1] as PackedByteArray).decode_u32(0x5c) != al.shades[e[0]].mask:
			bad["Abyss's channel"] = (e[1] as PackedByteArray).decode_u32(0x5c)


func _clip_step(by: Dictionary, a: Dictionary, b: Dictionary, n: Dictionary, bad: Dictionary) -> void:
	var sl := StageLights.new()
	var draws := Draws.new()
	sl.rng = draws
	sl.view = _b(b.view).to_float32_array()
	var pb := _b(b.tasks[by[V_PLAYER][0]])
	var anim := _stage(Vector3(pb.decode_float(0x80), pb.decode_float(0x84), pb.decode_float(0x88)))
	anim.stepped = true
	var cl := ClipLights.new(anim, anim.players[0])
	var pts := [null, _point(b, 1), _point(b, 2)]
	for ch in [1, 2]:
		if pts[ch] != null and pts[ch] != Vector3.ZERO:
			sl.add_point(ch, pts[ch])
	for i in 2:
		cl.lamps.append(cl._lamp(ClipLights.LAMPS[i], draws))
	var wants := []
	for i in 2:
		var lamp := cl.lamps[i]
		var made := lamp.obj
		for t in by[V_LAMP]:
			var ta := _b(a.tasks[t])
			if (ta.decode_u32(0x70) == 1) != lamp.humans:
				continue
			var tb := _b(b.tasks[t])
			var want := tb.slice(LAMP_AT, LAMP_AT + StageLights.LIGHT_SIZE)
			if ta.decode_u32(0x54) != lamp.mask or absf(ta.decode_float(0x58) - lamp.intensity) > 1e-8 \
					or not StageLights.gv(ta, 0x80).is_equal_approx(lamp.rest):
				bad["lamp %d's constants" % i] = [ta.decode_u32(0x54), ta.decode_float(0x58), StageLights.gv(ta, 0x80)]
			lamp.obj = _light(ta, LAMP_AT)
			for w in [[0x5c, ClipLights.SWAY_RATE], [0x60, ClipLights.FLICKER_RATE], [0x64, ClipLights.CIRCLE_RATE]]:
				lamp.phase[(int(w[0]) - 0x5c) / 4] = ta.decode_float(w[0])
				draws.queue.append(_draw(ta.decode_float(w[0]), tb.decode_float(w[0]), w[1], n, bad))
			sl.hold(lamp)
			made[0x36] = lamp.obj[0x36]                       # FUN_00144c98 writes it at the link
			_made(made, want, "lamp %d" % i, bad)
			wants.append([lamp, tb, want])
	var hu := cl.lamps[1]
	var copies := []
	for t in by[V_COPY]:
		var ta := _b(a.tasks[t])
		var tb := _b(b.tasks[t])
		var cp := StageLights.Copy.new()
		cp.obj = _light(ta, COPY_AT)
		cp.mask = ta.decode_u32(0x54)
		cp.value = ta.decode_float(0x68)
		hu.copies.append(cp)
		copies.append([cp, tb])
	cl.step(sl)
	for w in wants:
		n.lamp += 1
		_same(w[0].obj, w[2], [0x90, 0x94, 0x98, 0x9c, 0xa0, 0xa4, 0xa8, 0xac], "lamp %d" % cl.lamps.find(w[0]), bad)
		var lean: float = (w[1] as PackedByteArray).decode_float(0x78)
		if absf(w[0].lean - lean) > TOL:
			bad["lean"] = maxf(bad.get("lean", 0.0), absf(w[0].lean - lean))
	for c in copies:
		var ch := 1 if c[0].mask == ClipLights.COPY_MASKS[0] else 2
		if pts[ch] == null and hu.lean < 0.0:                    # its distance is not in the capture
			continue
		n.copy += 1
		var want := (c[1] as PackedByteArray).slice(COPY_AT, COPY_AT + StageLights.LIGHT_SIZE)
		n.off += int(want.decode_float(0xa8) == 0.0)
		n.far += int(hu.lean < 0.0 and (c[1] as PackedByteArray).decode_float(0x5c) > ClipLights.NEAR)
		_same(c[0].obj, want, [0xa0, 0xa4, 0xa8, 0xac], "copy", bad)
		_made(StageLights.dark_ambient(StageLights.gv(want, 0xa0)), want, "copy", bad)
