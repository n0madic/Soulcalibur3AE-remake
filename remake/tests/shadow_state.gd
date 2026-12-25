class_name ShadowState
extends RefCounted
## A save state's shadow volumes for the tests (tools/state_capture.py extract's `shadow` block, B03; docs/05 3 "Shadows"): the
## port's build of both sides (ShadowVolumes) with ChkLand's floors (task +0x50, side +0x28) and directions (DAT_0042e0c0) of
## the state, each Sdw instance (task + 0x50) paired with the port's volume of the same side, slot, mesh, sign and weapon flag,
## the light channels' view term and the camera depth.  test_shadow_volumes.gd checks the pairs, render_state.gd draws them.

const ARRAYS := [0x54d0, 0x94d0, 0xd4d0]  # tools/state_capture.py ARRAYS: the ring steps up by 0x4000 and wraps
const VIEW_TERM := StageLights.DOM + 0x1c  # + 0x20 ch: FUN_001f9eb0's view term of the light channel (side + 1)

var data: Dictionary
var sv := ShadowVolumes.new()
var pairs := []                           # [{g: the instance (inst), o: ShadowVolumes.Sdw}]
var unmatched := []                       # instances without a volume of the port's build
var ev: PackedByteArray
var depth: Vector4                        # the camera depth of `step_to` (`depth_at`)
var tasks := {}                           # task address -> its pair


## The state's volumes (null without a shadow block).
static func of(state: Dictionary) -> ShadowState:
	if not state.has("shadow"):
		return null
	var st := ShadowState.new()
	st.data = state
	var sh: Dictionary = state.shadow
	for side in 2:
		var f: Dictionary = state.fighters[side]
		st.sv.build(side, int(f.id), int(f.res), int(f.k))
	for c in sh.chk:
		var b := Marshalls.base64_to_raw(c.bytes)
		var fl := PackedFloat32Array()
		for j in ShadowVolumes.FLOORS:
			fl.append(b.decode_float(0x50 + 4 * j))
		st.sv.floors[b.decode_s32(0x28)] = fl
	var dirs := Marshalls.base64_to_raw(sh.dirs)
	for side in 2:
		st.sv.dirs[side] = Vector4(dirs.decode_float(16 * side), dirs.decode_float(16 * side + 4), dirs.decode_float(16 * side + 8),
				dirs.decode_float(16 * side + 12))
	st.ev = Marshalls.base64_to_raw(state.eval)
	st.depth = st.depth_at(0)
	var used := [{}, {}]
	for it in sh.sdw:
		var g := inst(Marshalls.base64_to_raw(it.inst))
		var o := _match(st.sv.objs[g.side], g, used[g.side])
		if o == null:
			st.unmatched.append(g)
			continue
		used[g.side][o] = true
		st.pairs.append({g = g, o = o})
		st.tasks[int(it.task)] = st.pairs[-1]
	return st


## The port's volume of the one pair `p`'s goes with (its task's +0xd8), null without.
func owner_of(p: Dictionary) -> ShadowVolumes.Sdw:
	return tasks[p.g.owner].o if tasks.has(p.g.owner) else null


static func v3(b: PackedByteArray, o: int) -> Vector3:
	return Vector3(b.decode_float(o), b.decode_float(o + 4), b.decode_float(o + 8))


static func mat(b: PackedByteArray, o: int) -> Transform3D:
	return Transform3D(Basis(v3(b, o), v3(b, o + 16), v3(b, o + 32)), v3(b, o + 48))


## An Sdw instance (task + 0x50; `gs` its +0x2c: 1 drawn by FUN_001fabc0, -1 dropped).
static func inst(b: PackedByteArray) -> Dictionary:
	return {sign = -1 if b[0] == 0x42 else 1, shown = b[0x1d] != 0, drawn = b[0x1e] != 0, size = v3(b, 0x30),
			offset = v3(b, 0x40), s = b.decode_float(0x60), slot = b[0x64] + ShadowVolumes.SLOT_BASE, limb = b[0x66] != 0,
			side = b[0x67], weapon = b[0x68] & 0x10 != 0, kind = b[0x69], flipped = b[0x6a] != 0, ref_b = b[0x6b],
			ref_c = b[0x6c], ref_d = b[0x6d], far = b[0x6f] != 0, f70 = b.decode_float(0x70), f74 = b.decode_float(0x74),
			f78 = b.decode_float(0x78), reach = b.decode_float(0x7c), fade = b.decode_float(0x90), row0 = v3(b, 0xa0),
			matrix = mat(b, 0xf0), gs = b.decode_float(0x2c), owner = b.decode_u32(0x88)}


static func _match(objs: Array, g: Dictionary, used: Dictionary) -> ShadowVolumes.Sdw:
	var best: ShadowVolumes.Sdw = null
	var best_d := INF
	for o: ShadowVolumes.Sdw in objs:
		if not used.has(o) and o.slot == g.slot and o.kind == g.kind and o.sign == g.sign and o.weapon == g.weapon:
			var d := (o.size - (g.size as Vector3)).length() + (o.offset - (g.offset as Vector3)).length()
			if d < best_d:
				best_d = d
				best = o
	return best


## The camera depth of the frame `age` frames before the newest: the newest frame's volumes were built on its own camera, the
## effects' one of the extract (`fx_camera`: every drawn volume of the 42 states of 2026-12-22 equals), the picture's frame's on
## the picture's.  Regression: the newest frame's stood on the picture's camera, up to 1.1 m off where the camera cuts them.
func depth_at(age: int) -> Vector4:
	var cam: Dictionary = data.get("fx_camera", data) if age == 0 else data
	return depth_of(Marshalls.base64_to_raw(cam.view), Marshalls.base64_to_raw(cam.proj))


## The depth column (column 3 of view x projection, row vectors) of a camera buffer's view / projection.
static func depth_of(view: PackedByteArray, proj: PackedByteArray) -> Vector4:
	var c := Vector4.ZERO
	for i in 4:
		var s := 0.0
		for k in 4:
			s += view.decode_float(16 * i + 4 * k) * proj.decode_float(16 * k + 12)
		c[i] = s
	return c


## Side `side`'s matrix array `age` frames before its current one (+0xb94), empty without it.
func array(side: int, age: int) -> PackedByteArray:
	var f: Dictionary = data.fighters[side]
	var a: int = ARRAYS[posmod(ARRAYS.find(int(f.cur)) - age, ARRAYS.size())]
	for i in (f.arrays as Array).size():
		if int(f.arrays[i]) == a:
			return Marshalls.base64_to_raw(f.matrices[i])
	return PackedByteArray()


## Slot `i` of side `side`'s array of `age` (slot k at 0x40 k).
func slots(side: int, age: int) -> Callable:
	var arr := array(side, age)
	return func(i: int) -> Transform3D: return mat(arr, 0x40 * i)


func view_term(side: int) -> float:
	return ev.decode_float(VIEW_TERM + 0x20 * (side + 1))


## Whether the game drew the model the instance `g` goes with: the task's word and the fighter's (+0x2334 the body, +0x2338 the
## weapon: a command may hide a fighter for a while, c_dome_0), where the extract holds them.
func body_shown(g: Dictionary) -> bool:
	var words: Array = data.fighters[g.side].get("shown", []) if data.has("fighters") else []
	return g.shown and (words.is_empty() or int(words[1 if g.weapon else 0]) != 0)


## The pair's volume with the eased values (start, long axis, fade) and the saved instance's flip.
func restore(p: Dictionary, s: float, row0: Vector3, fade: float) -> void:
	var o: ShadowVolumes.Sdw = p.o
	o.s = s
	o.row0 = row0
	o.flipped = p.g.flipped
	o.fade = fade
	if o.owner and tasks.has(p.g.owner):             # as the saved frame left the one it goes with [L: for the frames before too]
		o.owner.drawn = tasks[p.g.owner].g.drawn
		o.owner.dropped = float(tasks[p.g.owner].g.gs) < 0.0


## The saved instance's eased values: those its last step ended with.
static func saved(p: Dictionary) -> Dictionary:
	return {s = p.g.s, row0 = p.g.row0, fade = p.g.fade}


## The step of pair `p` on the arrays `slot` that ends with the eased values `post` ({s, row0, fade}): a first pass on them
## gives the frame's own targets (the fade's step, the start averaged only when below the eased one), the next ones run on the
## values that ease to `post` (the axis on its own pass after the start: its ends lift to the floor from the start).
## -> {drawn, matrix, s_above (the frame's start above post's), pre (the values the step started from: the frame before's
## post)}.  The long axis a flip reset keeps post's as its pre [L].  A post start of -INF: the frame's own target.
func step_to(p: Dictionary, slot: Callable, post: Dictionary) -> Dictionary:
	var g: Dictionary = p.g
	var o: ShadowVolumes.Sdw = p.o
	var e_view := view_term(g.side)
	var fade: float = post.fade
	var on := body_shown(g)
	# `f` handed over: a lambda keeps the value a local had when it was made.  Regression: the fade before the step never reached
	# it, and a far volume two frames old started 0.076 m off (c_star_1)
	var run := func(s: float, row0: Vector3, f: float) -> void:
		restore(p, s, row0, f)
		sv.volume(o, slot, e_view, depth, on)
	run.call(post.s, post.row0, fade)
	if o.fade != post.fade:                          # stepped this frame: halved (a far volume, light on the view side) or
		fade = post.fade * 2.0 if e_view > 0.0 else post.fade * 2.0 - 1.0   # half the way to 1
		run.call(post.s, post.row0, fade)
	var s1 := o.s
	var s_in: float = post.s
	var s_pre := -INF                                # a start that rose to its target leaves the one before unknown (at most
	if s1 < post.s:                                  # it): the frame before takes its own target [L]; averaged: 2 s1 - s
		s_in = post.s * 2.0 - (s1 * 2.0 - post.s)
		s_pre = s_in
	run.call(s_in, post.row0, fade)
	var r_in: Vector3 = post.row0
	if o.flipped == g.flipped:
		var d0: Vector3 = (o.row0 - (post.row0 as Vector3) * (1.0 - ShadowVolumes.ROW0_EASE)) / ShadowVolumes.ROW0_EASE
		r_in = ((post.row0 as Vector3) - d0 * ShadowVolumes.ROW0_EASE) / (1.0 - ShadowVolumes.ROW0_EASE)
	run.call(s_in, r_in, fade)
	return {drawn = o.drawn, matrix = o.matrix, s_above = s1 > post.s + 1e-6 * maxf(1.0, absf(post.s)),
			pre = {s = s_pre, row0 = r_in, fade = fade}}


## Every pair's volume on the arrays of `age` as that frame drew it, the drawn ones [{matrix, kind, sign}]: the saved eased
## values end the newest frame's step (age 0), whose start values end the frame before's (age 1), and so on (`step_to`); the
## floors and directions stay the state's [L].
func volumes(age: int) -> Array:
	var out := []
	for p in pairs:
		var post := saved(p)
		var r := {}
		for k in age + 1:
			depth = depth_at(k)
			r = step_to(p, slots(p.g.side, k), post)
			post = r.pre
		if r.drawn:
			out.append({matrix = r.matrix, kind = p.o.kind, sign = p.o.sign})
	return out


## The pass's colour of the state's channels 1 / 2 (+0x1510 + 0x10 ch) and copy mode (DAT_0042b243 & 3).
func colour() -> Vector4:
	var c := func(ch: int) -> Vector4: return StageLights.gv(ev, StageLights.SHADOW_COL + 0x10 * ch)
	return ShadowVolumes.colour(c.call(1), c.call(2), int(data.shadow.flags) & 3)
