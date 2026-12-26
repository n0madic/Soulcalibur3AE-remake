extends SceneTree
## The hit effects' own objects vs the game (docs/formats/motion-commands.md 5 "Hit effects"): with
## SC3_EFFECT_CAPTURE=<absolute path of a tools/sprite_capture.py json> every pair of captured frames that holds the same
## effect task (address and serial +0x34) loads the port's state from the first frame's task bytes, steps it as many updates
## as the task's own clock moved and compares it with the second frame:
## * the effect lights (FUN_00204c48, EffectLights._update): the light object's intensity, shadow weight, colour (kind 5's hue,
##   drawn from taus88, apart: no script or code of the arcade makes one), position (a follow light's is the 1010 point of the same
##   frame, read with the lights), enable bit and the
##   task's level / frames left / flicker count; a task gone in the second frame ends in the port or was killed between the
##   reads (the commands are not captured: counted apart);
## * the light dimming (FUN_00204568, EffectLights.dim_step) on frames one counter apart outside the hold, and in every frame
##   the channel factors FUN_0020fff8 wrote (channel 0 = the least ready entry, the fighters' = its quarter-turn sine);
## * the shock wave's pieces (FUN_002ae2c8, EffectObjects.piece_step): frames left, translation, radius and the ten vertices'
##   positions and alphas;
## * the spark mesh's pieces (FUN_002a5f50, EffectObjects.spark_step): frames left, position, velocity and turn; a bounce's factor is
##   r x 0.875 + 0.25 of a libc `rand` float (a whole number of 1 / 32768), and with SC3_EFFECT_STAGE=<the glb of the stage under
##   the bounces, stage_0400.glb for effect_mesh1.json> it stands on that stage's floor.
##
##   SC3_EFFECT_CAPTURE=/abs/path/effect_attract3.json,/abs/path/effect_mesh1.json godot --headless --path remake --script res://tests/test_effect_capture.gd

const SERIAL := 0x34
const UPDATE := 0x14
const LIGHT_UPDATE := 0x204c48         # FUN_00204c48 (B03): its vtable is the tasks' shared base, so the update tells a light
const TASK_DATA := 0x50                  # a function task's data; a 1010 point's place in it
const POINT := 0x50
const TASK_FREE := 0x7fffffff            # the serial of a task given back
const DEAD := 0x25                       # the task ended in its last update; the pool takes it back in the next pass
const MESSAGE := 0x28
const LEFT := 0x2c
const DATA_PTR := 0x5c
# the effect light task (FUN_00204860): the light object at +0x50 (StageLights.LIGHT_SIZE bytes), then the task's fields
const OBJECT := 0x50
const L_KIND := 0x140
const L_LIFE := 0x144
const L_ONE := 0x14c
const L_LEVEL := 0x154
const L_RATE := 0x158
const L_LEFT := 0x15c
const L_TOTAL := 0x160
const L_FOLLOW := 0x164
const L_SAT := 0x174
const L_VAL := 0x178
const L_OWNER := 0x180
const L_COUNT := 0x18c
# a shock wave piece (SHEfSWSO)
const W_MATRIX := 0x80
const W_COLOUR := 0xc0
const W_RADIUS := 0xd8
const W_GROWTH := 0xdc
const W_SPEED := 0xe0
const W_THICK := 0xe4
const W_TOTAL := 0xe8
const VERT := 0x40                       # a vertex: st, position, colour, -
const V_POS := 0x10
const V_COLOUR := 0x20
# a spark mesh piece (SHEfSMMe) and its sprite record
const S_VEL := 0xc0
const S_SIZE := 0xe0
const S_RATE := 0xe4
const S_TURN := 0x3c
const DIM_ENTRY := 0x2c
const MAX_STEPS := 4                     # updates looked for between two reads
const EPS := 1e-6
const POS_EPS := 2e-5

var failures := 0
var counts := {}
var floors: StagePush = null              # SC3_EFFECT_STAGE's


func _initialize() -> void:
	var paths := OS.get_environment("SC3_EFFECT_CAPTURE")
	if paths == "":
		print("SKIP: SC3_EFFECT_CAPTURE not set")
		quit(0)
		return
	var stage := OS.get_environment("SC3_EFFECT_STAGE")
	if stage != "":
		floors = FightStart.table_floors(Marshalls.base64_to_raw(_stage_table(stage)))
	for path in paths.split(","):
		if not FileAccess.file_exists(path):
			printerr("FAIL: no capture at %s" % path)
			quit(1)
			return
		_run(path)
	var keys := counts.keys()
	keys.sort()
	for k in keys:
		print("  %s: %d" % [k, counts[k]])
	check(int(counts.get("light follow: the point a step older", 0)) * 4 <= int(counts.get("light follow ok", 0)),
			"light follows: most on the point read with them")
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


## extras.sc3_collision_table of a stage glb ("" none).
static func _stage_table(path: String) -> String:
	var b := FileAccess.get_file_as_bytes(path)
	var j: Dictionary = JSON.parse_string(b.slice(20, 20 + b.decode_u32(12)).get_string_from_utf8())
	for n: Dictionary in j.nodes:
		if (n.get("extras", {}) as Dictionary).has("sc3_collision_table"):
			return n.extras.sc3_collision_table
	return ""


func _run(path: String) -> void:
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var frames: Array = cap["frames"]
	var fx: Array = []                    # per frame: {key: [kind, bytes, data]}
	for fr in frames:
		var by := {}
		for e in fr.get("effects", []):
			var b := Marshalls.base64_to_raw(e["bytes"])
			if str(e["kind"]) == "light" and b.decode_u32(UPDATE) != LIGHT_UPDATE:
				continue                  # captures before 2026-11-26 kept every task of the shared vtable as a light
			# [kind, task, data, the reads: 0 one state (the task read again after its data, equal), 1 torn, -1 unknown
			# (captures before 2026-11-26 read the data in a later batch than the task: up to one update apart)]
			var reads := -1 if not e.has("torn") else (1 if e["torn"] else 0)
			by["%x:%d" % [int(e["addr"]), b.decode_u32(SERIAL)]] = [str(e["kind"]), b, Marshalls.base64_to_raw(e["data"]), reads]
		fx.append(by)
	for i in frames.size():
		_factors(frames[i])
	for i in frames.size() - 1:
		_dims(frames[i], frames[i + 1])
		for key in fx[i]:
			var a: Array = fx[i][key]
			var b: Array = fx[i + 1].get(key, [])
			match a[0]:
				"light":
					_light(a[1], b[1] if b else PackedByteArray(), frames[i], frames[i + 1], _replaced(a[1], fx[i + 1]))
				"wave_up", "wave_down":
					if b:
						_piece(a, b, _most(frames[i], frames[i + 1]))
				"mesh_piece":
					if b:
						_spark(a, b, _most(frames[i], frames[i + 1]))


func check(ok: bool, what: String) -> void:
	_count(what.get_slice(":", 0) + (" ok" if ok else " off"))
	if not ok:
		failures += 1
		if failures <= int(OS.get_environment("SC3_EFFECT_VERBOSE") if OS.get_environment("SC3_EFFECT_VERBOSE") != "" else "40"):
			printerr("FAIL: %s" % what)


## The updates looked for between two reads: a window shot between them lets the game run on.
static func _most(a: Dictionary, b: Dictionary) -> int:
	return maxi(MAX_STEPS, int(b["counter"]) - int(a["counter"]) + 2)


func _count(k: String) -> void:
	counts[k] = counts.get(k, 0) + 1


static func f32(x: float) -> float:
	return StageAnim.f32(x)


## FUN_0020fff8's factors as read in one frame: channel 0 = the least of the dimming entries (both fighters ready in a bout),
## the fighters' channels its quarter-turn sine.
func _factors(fr: Dictionary) -> void:
	var d := Marshalls.base64_to_raw(fr["dims"])
	var f: Array = fr["factors"]
	var v := minf(1.0, minf(d.decode_float(8), d.decode_float(DIM_ENTRY + 8)))
	if not fr["clean"]:
		return
	check(f32(v) == f32(f[0]), "factors: channel 0 %f, the entries' least %f (frame %d)" % [f[0], v, fr["counter"]])
	check(absf(StageLights.sin_t(float(f[0]) * 0.25) - float(f[1])) <= EPS and f[1] == f[2],
			"factors: the fighters' channels %f / %f, sin(%f / 4) (frame %d)" % [f[1], f[2], f[0], fr["counter"]])


## FUN_00204568 on both entries between two clean frames, neither held: one update a counter step (a shot between two reads
## lets several run).  A command between the reads (1007 / 1008 / 1009 / 1019 write the levels, times and state; the reads are
## not in step with the frame's order of script and effect root) shows as a changed parameter or a state leaving rest: apart.
func _dims(a: Dictionary, b: Dictionary) -> void:
	var gap := int(b["counter"]) - int(a["counter"])
	if not (a["clean"] and b["clean"]) or gap < 1 or _held(a) or _held(b):
		return
	var da := Marshalls.base64_to_raw(a["dims"])
	var db := Marshalls.base64_to_raw(b["dims"])
	for s in 2:
		var e := _dim_of(da, s * DIM_ENTRY)
		var want := _dim_of(db, s * DIM_ENTRY)
		if e == want:
			_count("dims: still")
			continue
		var params := e[EffectLights.D_NEXT] == want[EffectLights.D_NEXT]
		for k in [EffectLights.D_HIGH, EffectLights.D_LOW, EffectLights.D_DOWN, EffectLights.D_HOLD, EffectLights.D_BACK]:
			params = params and e[k] == want[k]
		if not params or (int(e[EffectLights.D_STATE]) == EffectLights.REST and int(want[EffectLights.D_STATE]) != EffectLights.REST):
			_count("dims: a command between the reads")
			continue
		# the frame's step S, and the 1008 a script holding it sends every frame R (the step re-aimed at the high level), in
		# either order: the reads are not in step with the frame's order of scripts and effect root
		var found := _dim_ops(e, want, mini(2 * (gap + 1), 6))
		if found == "":
			EffectLights.dim_step(e)
		elif found.contains("R"):
			_count("dims: steps and restores (%s)" % found)
			continue
		var same := found != ""
		check(same, "dims: side %d frame %d -> %d: %s, the game %s" % [s, a["counter"], b["counter"], e, want])


## The shortest sequence of S (EffectLights.dim_step) and R (EffectLights.restore on the entry's own time and level) of at most
## `most` operations that turns `e` into `want` bit for bit, "" when none does.
static func _dim_ops(e: PackedFloat32Array, want: PackedFloat32Array, most: int) -> String:
	var level: Array = [["", e]]
	for depth in most:
		var next: Array = []
		for item: Array in level:
			for op in ["S", "R"]:
				var d: PackedFloat32Array = (item[1] as PackedFloat32Array).duplicate()
				if op == "S":
					EffectLights.dim_step(d)
				else:
					EffectLights.restore(d, want[EffectLights.D_BACK], want[EffectLights.D_HIGH])
				var seq: String = item[0] + op
				if _dim_equal(d, want):
					return seq
				next.append([seq, d])
		level = next
	return ""


## Channel 0's factor each of a light's `n` updates between two reads took: a frame updates the lights, then steps the dimming
## (FUN_0020fff8, a draw callback), so update j takes the entries as they stand n - j steps and one more before frame b's.  The
## tasks are read before the entries: a read between the two halves of a frame shows the entries a step short of the light.
## [] when the entries moved further than MAX_STEPS operations tell (a read lost for many frames).
static func _factors_between(a: Dictionary, b: Dictionary, n: int) -> Array:
	var out: Array = []
	out.resize(n)
	out.fill(float(a["factors"][0]))
	var da := Marshalls.base64_to_raw(a["dims"])
	var db := Marshalls.base64_to_raw(b["dims"])
	var es: Array = []
	var wants: Array = []
	var ops: Array = []
	for s in 2:
		es.append(_dim_of(da, s * DIM_ENTRY))
		wants.append(_dim_of(db, s * DIM_ENTRY))
		ops.append("" if _dim_equal(es[s], wants[s]) else _dim_ops(es[s], wants[s], MAX_STEPS))
	for s in 2:
		if ops[s] == "" and not _dim_equal(es[s], wants[s]):
			return []
	if ops[0] == "" and ops[1] == "":
		return out
	for j in n:
		var v := 1.0
		for s in 2:
			var e: PackedFloat32Array = es[s].duplicate()
			var left: int = ops[s].count("S") - n + j
			for op: String in ops[s]:
				if op == "R":
					EffectLights.restore(e, wants[s][EffectLights.D_BACK], wants[s][EffectLights.D_HIGH])
				elif left > 0:
					EffectLights.dim_step(e)
					left -= 1
			v = minf(v, e[EffectLights.D_VALUE])
		out[j] = v
	return out


static func _dim_equal(e: PackedFloat32Array, want: PackedFloat32Array) -> bool:
	var same := int(e[0]) == int(want[0]) and int(e[1]) == int(want[1])
	for k in range(2, 10):
		same = same and f32(e[k]) == f32(want[k])
	return same


func _held(fr: Dictionary) -> bool:
	var h: Array = fr["hold"]
	return int(h[0]) != 0 or int(h[1]) != 0 or int(h[2]) != 0


static func _dim_of(b: PackedByteArray, o: int) -> PackedFloat32Array:
	var d := PackedFloat32Array()
	d.resize(11)
	d[0] = b.decode_s32(o)
	d[1] = b.decode_s32(o + 4)
	for k in range(2, 11):
		d[k] = b.decode_float(o + 4 * k)
	return d


## Whether a later one-a-side light of the same fighter is among a frame's effects `by`: FUN_00204700 fades the old one as it makes it.
static func _replaced(ta: PackedByteArray, by: Dictionary) -> bool:
	if ta.decode_s32(L_ONE) == 0 or ta.decode_u32(L_OWNER) == 0:
		return false
	for key in by:
		var t: PackedByteArray = by[key][1]
		if by[key][0] == "light" and t.decode_s32(L_ONE) != 0 and t.decode_u32(L_OWNER) == ta.decode_u32(L_OWNER) \
				and t.decode_u32(SERIAL) > ta.decode_u32(SERIAL) and t.decode_u32(SERIAL) < TASK_FREE:
			return true
	return false


## One effect light from frame a's task bytes, stepped until its clock matches frame b's (or it ends); `replaced`: the frame b read may
## lie between its fade (EffectLights.fade) and its last update.
func _light(ta: PackedByteArray, tb: PackedByteArray, fa: Dictionary, fb: Dictionary, replaced: bool) -> void:
	if ta.decode_s32(MESSAGE) == 1:
		return
	if replaced and not tb.is_empty() and tb.decode_float(L_RATE) == 0.0 and (ta.decode_float(L_RATE) != 0.0 or ta.decode_s32(L_LIFE) >= 0):
		for k in _most(fa, fb) + 1:
			var r := _light_run(ta, k, fa, fb)
			var t: EffectLights.Light = r[0]
			if t.ended:
				break
			EffectLights.fade(t)
			if f32(t.level) == tb.decode_float(L_LEVEL) and t.life == tb.decode_s32(L_LIFE) and t.rate == 0.0 \
					and (r[1] as PackedByteArray).decode_float(0x44) == tb.decode_float(OBJECT + 0x44):
				_count("light faded by the fighter's next one ok")
				return
	if ta[DEAD] != 0:
		return
	var n := 0
	var port: Array = []
	var most := _most(fa, fb)
	var gone := tb.is_empty() or tb[DEAD] != 0
	for k in range(1, most + 1):
		var r := _light_run(ta, k, fa, fb)
		var t: EffectLights.Light = r[0]
		if gone:
			if t.ended:
				n = k
				port = r
				break
			continue
		if t.ended:
			break
		var clock := f32(t.level) == tb.decode_float(L_LEVEL) if t.life < 0 else f32(t.left) == tb.decode_float(L_LEFT)
		if clock:
			n = k
			port = r
			break
	var kind := ta.decode_s32(L_KIND)
	var at := "light %x kind %d life %d frame %d" % [ta.decode_u32(SERIAL), kind, ta.decode_s32(L_LIFE), fa["counter"]]
	if gone:
		if n == 0:                              # a kill (1019, FUN_00210280 at a move's change) or the message word
			_count("light: killed between the reads")
			if OS.get_environment("SC3_EFFECT_VERBOSE") != "":
				print("  killed: %s left %f level %f" % [at, ta.decode_float(L_LEFT), ta.decode_float(L_LEVEL)])
		else:
			_count("light end ok")
		return
	if ta.slice(L_LEVEL, L_TOTAL) == tb.slice(L_LEVEL, L_TOTAL) and ta.decode_s32(L_COUNT) == tb.decode_s32(L_COUNT):
		_count("light: no update between the reads")
		return
	check(n > 0, "light clock: %s level %f -> %f left %f -> %f" % [at, ta.decode_float(L_LEVEL), tb.decode_float(L_LEVEL),
			ta.decode_float(L_LEFT), tb.decode_float(L_LEFT)])
	if n == 0:
		return
	_count("light: %d update(s)" % n)
	var steps := _factors_between(fa, fb, n)
	if steps.is_empty():                        # the last update's factor counts: frame a's, or the one it has come to by frame b
		_count("light: the factor's way between the reads unknown")
		if (port[1] as PackedByteArray).decode_float(0x3c) != tb.decode_float(OBJECT + 0x3c):
			steps.resize(n)
			steps.fill(float(fb["factors"][0]))
			port = _light_run(ta, n, fa, fb, steps)
	elif steps.any(func(v: float) -> bool: return v != float(fa["factors"][0])):
		_count("light: the factor moved between its updates")
		port = _light_run(ta, n, fa, fb, steps)
	var t: EffectLights.Light = port[0]
	var l: PackedByteArray = port[1]
	check(t.count == tb.decode_s32(L_COUNT), "light count: %s %d, the game %d" % [at, t.count, tb.decode_s32(L_COUNT)])
	check(l.decode_float(0x44) == tb.decode_float(OBJECT + 0x44), "light intensity: %s %f, the game %f"
			% [at, l.decode_float(0x44), tb.decode_float(OBJECT + 0x44)])
	check(l.decode_float(0x3c) == tb.decode_float(OBJECT + 0x3c), "light weight: %s %f, the game %f (channel 0 %f / %f)"
			% [at, l.decode_float(0x3c), tb.decode_float(OBJECT + 0x3c), fa["factors"][0], fb["factors"][0]])
	for c in ([1, 2] if kind == EffectLights.KIND_AMBIENT else [0, 1, 2]):
		check(l.decode_float(0xa0 + 4 * c) == tb.decode_float(OBJECT + 0xa0 + 4 * c), "light colour: %s channel %d %f, the game %f"
				% [at, c, l.decode_float(0xa0 + 4 * c), tb.decode_float(OBJECT + 0xa0 + 4 * c)])
	if ta.decode_u32(L_FOLLOW) != 0:
		if tb.decode_u32(L_FOLLOW) != 0:
			var here := tb.slice(OBJECT + 0x90, OBJECT + 0x9c)
			var point := str(fb.get("point", "")).hex_decode() if tb.decode_u32(L_FOLLOW) == int(fb["follow"]) else PackedByteArray()
			if point.size() == 12:
				check(here == point, "light follow: %s at the frame's 1010 point" % at)
			elif here == _point_of(fb, tb.decode_u32(L_FOLLOW)):
				_count("light follow ok")
			else:                               # the pool, and the point in it, read before the frame's step, the light after
				_count("light follow: the point a step older")
	else:
		check(l.slice(0x90, 0xa0) == tb.slice(OBJECT + 0x90, OBJECT + 0xa0), "light position: %s" % at)
	check((l[0xe] & EffectLights.ENABLE) == (tb[OBJECT + 0xe] & EffectLights.ENABLE), "light enable: %s %d, the game %d (drawn %s)"
			% [at, l[0xe] & EffectLights.ENABLE, tb[OBJECT + 0xe] & EffectLights.ENABLE, fb["drawn"]])


## The 1010 point whose data is at `at` in a frame's tasks, as read with the pool.
static func _point_of(fr: Dictionary, at: int) -> PackedByteArray:
	for t: Dictionary in fr["tasks"]:
		if int(t.addr) + TASK_DATA == at:
			return Marshalls.base64_to_raw(t.bytes).slice(TASK_DATA + POINT, TASK_DATA + POINT + 12)
	return PackedByteArray()


## [the port's Light, its light object] after `steps` updates from the task bytes `ta`; the updates read channel 0's
## factor of `factors` (one each; none: frame a's), the brightness of frame a and the owner's draw byte of frame b.
func _light_run(ta: PackedByteArray, steps: int, fa: Dictionary, fb: Dictionary, factors: Array = []) -> Array:
	var sl := StageLights.new()
	sl.reset()
	StageLights.sf(sl.ev, 0x8c, float(fa["factors"][0]))
	var el := EffectLights.new(sl, null)
	el.brightness = float(fa["brightness"])
	var owner := ta.decode_u32(L_OWNER)
	var drawn: Array = fb["drawn"]
	el.shown = func(f: int) -> bool:
		var s := 0 if f == MotionVM.P1 else 1
		return int(drawn[s]) != 0
	var l := ta.slice(OBJECT, OBJECT + StageLights.LIGHT_SIZE)
	sl.lights.append(l)
	var t := EffectLights.Light.new()
	t.li = sl.lights.size() - 1
	t.gen = sl.generation               # linked to the list as EffectLights.add links it (reset() counted one generation)
	t.obj = l
	t.kind = ta.decode_s32(L_KIND)
	t.life = ta.decode_s32(L_LIFE)
	t.level = ta.decode_float(L_LEVEL)
	t.rate = ta.decode_float(L_RATE)
	t.left = ta.decode_float(L_LEFT)
	t.total = ta.decode_float(L_TOTAL)
	t.sat = ta.decode_float(L_SAT)
	t.val = ta.decode_float(L_VAL)
	t.count = ta.decode_s32(L_COUNT)
	t.owner = owner
	t.one = false                       # the slot table is not captured: _end does not touch it
	el.tasks.append(t)
	for k in steps:
		if t.ended:
			break
		if factors:
			StageLights.sf(sl.ev, 0x8c, float(factors[k]))
		el._update(t, EffectLights.TICK)
	return [t, sl.lights[t.li]]


## One shock wave piece stepped from frame a's task until its frames left match frame b's.
func _piece(a: Array, b: Array, most: int) -> void:
	var ta: PackedByteArray = a[1]
	var tb: PackedByteArray = b[1]
	if ta.decode_float(LEFT) == tb.decode_float(LEFT):
		_count("wave: no update between the reads")
		return
	var p := EffectObjects.Piece.new()
	p.down = a[0] == "wave_down"
	p.xf = _matrix(ta, W_MATRIX)
	p.colour = Color(ta.decode_float(W_COLOUR), ta.decode_float(W_COLOUR + 4), ta.decode_float(W_COLOUR + 8),
			ta.decode_float(W_COLOUR + 12))
	p.radius = ta.decode_float(W_RADIUS)
	p.growth = ta.decode_float(W_GROWTH)
	p.speed = ta.decode_float(W_SPEED)
	p.thick = ta.decode_float(W_THICK)
	p.total = ta.decode_float(W_TOTAL)
	EffectObjects.piece_init(p)
	p.left = ta.decode_float(LEFT)
	var n := 0
	for k in range(1, most + 1):
		EffectObjects.piece_step(p)
		p.radius = f32(p.radius)
		if f32(p.left) == tb.decode_float(LEFT):
			n = k
			break
	var at := "wave piece %x frame left %f" % [ta.decode_u32(SERIAL), ta.decode_float(LEFT)]
	check(n > 0, "wave clock: %s -> %f" % [at, tb.decode_float(LEFT)])
	if n == 0:
		return
	check(f32(p.radius) == tb.decode_float(W_RADIUS), "wave radius: %s %f, the game %f" % [at, p.radius, tb.decode_float(W_RADIUS)])
	var want := _matrix(tb, W_MATRIX)
	check(p.xf.origin.distance_to(want.origin) <= POS_EPS, "wave translation: %s %s, the game %s" % [at, p.xf.origin, want.origin])
	var verts: PackedByteArray = b[2]
	if verts.size() < EffectObjects.FAN * VERT or int(b[3]) != 0:
		_count("wave: vertices not read with the task")
		return
	if tb.decode_float(LEFT) <= 0.0 or tb.decode_u32(DATA_PTR) != ta.decode_u32(DATA_PTR):
		_count("wave: ending (its vertices handed back)")   # the last frame: +0x5c points elsewhere, the port's alpha is 0
		return
	var worst := 0.0
	var alpha_off := 0
	for i in EffectObjects.FAN:
		var o := i * VERT
		var v := Vector3(verts.decode_float(o + V_POS), verts.decode_float(o + V_POS + 4), verts.decode_float(o + V_POS + 8))
		worst = maxf(worst, v.distance_to(p.pos[i]))
		if absf(verts.decode_float(o + V_COLOUR + 12) - p.alpha[i]) > EPS:
			alpha_off += 1
	check(worst <= POS_EPS, "wave vertices: %s worst %f" % [at, worst])
	check(alpha_off == 0, "wave alphas: %s %d off" % [at, alpha_off])


static func _matrix(b: PackedByteArray, o: int) -> Transform3D:
	var m: Array = []
	for k in 16:
		m.append(b.decode_float(o + 4 * k))
	return StageAnim.engine_matrix(m)


## One spark mesh piece stepped from frame a's task and sprite record until its frames left match frame b's.
func _spark(a: Array, b: Array, most: int) -> void:
	var ta: PackedByteArray = a[1]
	var tb: PackedByteArray = b[1]
	var ra: PackedByteArray = a[2]
	var rb: PackedByteArray = b[2]
	if ra.size() < 0x40 or rb.size() < 0x40:
		return
	if ta.decode_float(LEFT) == tb.decode_float(LEFT):
		_count("spark: no update between the reads")
		return
	var s := EffectObjects.Spark.new()
	s.pos = Vector3(ra.decode_float(0), ra.decode_float(4), ra.decode_float(8))
	s.vel = Vector3(ta.decode_float(S_VEL), ta.decode_float(S_VEL + 4), ta.decode_float(S_VEL + 8))
	s.size = ta.decode_float(S_SIZE)
	s.rate = ta.decode_float(S_RATE)
	s.turn = ra.decode_float(S_TURN)
	s.left = ta.decode_float(LEFT)
	var eo := EffectObjects.new()
	var no_floor := func(_x: float, _z: float) -> Vector2:
		return Vector2(-INF, 0.0)
	var n := 0
	for k in range(1, most + 1):
		eo.spark_step(s, no_floor)
		s.vel = Vector3(f32(s.vel.x), f32(s.vel.y), f32(s.vel.z))
		s.pos = Vector3(f32(s.pos.x), f32(s.pos.y), f32(s.pos.z))
		s.turn = f32(s.turn)
		if f32(s.left) == tb.decode_float(LEFT):
			n = k
			break
	var at := "spark %x left %f" % [ta.decode_u32(SERIAL), ta.decode_float(LEFT)]
	check(n > 0, "spark clock: %s -> %f" % [at, tb.decode_float(LEFT)])
	if n == 0:
		return
	var vel := Vector3(tb.decode_float(S_VEL), tb.decode_float(S_VEL + 4), tb.decode_float(S_VEL + 8))
	if absf(vel.y - s.vel.y) > EPS and vel.y > 0.0:
		var fell := f32(ta.decode_float(S_VEL + 4) - EffectObjects.MESH_GRAVITY)
		if n == 1 and int(a[3]) == 0 and int(b[3]) == 0:
			var r := (-vel.y / fell - 0.25) / 0.875 * 32768.0
			check(r > -0.1 and r < 32767.1 and absf(r - roundf(r)) < 0.05, "spark bounce factor: %s libc float x 32768 = %f" % [at, r])
			if floors:
				var h := floors.ground_at(rb.decode_float(0), rb.decode_float(8)).x
				check(absf(rb.decode_float(4) - s.size - h) <= POS_EPS, "spark bounce floor: %s %f, the stage's %f" % [at, rb.decode_float(4) - s.size, h])
		else:
			_count("spark: a bounce among several updates")
		check(is_equal_approx(tb.decode_float(S_RATE), f32(s.rate * EffectObjects.MESH_DAMP)),
				"spark bounce rate: %s %f, the game %f" % [at, s.rate * EffectObjects.MESH_DAMP, tb.decode_float(S_RATE)])
		return
	check(s.vel.distance_to(vel) <= EPS, "spark velocity: %s %s, the game %s" % [at, s.vel, vel])
	if int(a[3]) == 1 or int(b[3]) == 1:
		_count("spark: record not read with the task")
		return
	# the record (position, turn) from frame a's, stepped n updates on the task's velocity and rate; a capture without the
	# second task read may have read either record up to one update after its task (sa, sb)
	var pos := Vector3(rb.decode_float(0), rb.decode_float(4), rb.decode_float(8))
	var offs := [[0, 0]] if int(a[3]) == 0 and int(b[3]) == 0 else [[0, 0], [1, 0], [0, 1], [1, 1]]
	var hit: Array = []
	var best: EffectObjects.Spark = null
	for o: Array in offs:
		var q := EffectObjects.Spark.new()
		q.pos = Vector3(ra.decode_float(0), ra.decode_float(4), ra.decode_float(8))
		q.vel = Vector3(ta.decode_float(S_VEL), ta.decode_float(S_VEL + 4), ta.decode_float(S_VEL + 8))
		q.rate = ta.decode_float(S_RATE)
		q.turn = ra.decode_float(S_TURN)
		q.left = INF
		for k in int(o[0]):                    # the record already holds these updates: the velocity catches up
			q.vel.y = f32(q.vel.y - EffectObjects.MESH_GRAVITY)
		for k in n + int(o[1]) - int(o[0]):
			eo.spark_step(q, no_floor)
			q.vel = Vector3(f32(q.vel.x), f32(q.vel.y), f32(q.vel.z))
			q.pos = Vector3(f32(q.pos.x), f32(q.pos.y), f32(q.pos.z))
			q.turn = f32(q.turn)
		if best == null:
			best = q
		if q.pos.distance_to(pos) <= POS_EPS and absf(q.turn - rb.decode_float(S_TURN)) <= EPS:
			hit = o
			best = q
			break
	if hit and hit != [0, 0]:
		_count("spark: record read %d / %d update(s) after its task" % hit)
	check(best.pos.distance_to(pos) <= POS_EPS, "spark position: %s %s, the game %s" % [at, best.pos, pos])
	check(absf(best.turn - rb.decode_float(S_TURN)) <= EPS, "spark turn: %s %f, the game %f" % [at, best.turn, rb.decode_float(S_TURN)])
