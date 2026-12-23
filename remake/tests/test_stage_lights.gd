extends SceneTree
## Tests of remake/engine/stage_lights.gd (the engine's light list and FUN_00145378, docs/formats/root-a4.md 4.1): the colour
## helpers, and with SC3_LIGHT_CAPTURE=<tools/light_capture.py json> one-step checks against the game: the light update of
## frame k must give the light objects of frame k + 1 (the specular lights excepted: the evaluation of the fighters' channels
## writes them), and the evaluation from the state of frame k with the inputs of frame k + 1 the blocks of frame k + 1.  PINE
## reads while the game runs, so frames read across a tick or an evaluation are skipped (`clean`, and the diffuse w words the
## evaluator clears on its way out).  Channels 0 and 2 must match: channel 2's point is the mean +0x700 keeps (the last channel
## evaluated); channel 1's is checked on the frames read before sc3_frame's reset (its sums +0x610 with the count 2: the body's
## slot 1 and the weapon's slot 0x17), elsewhere its point is approximated and its worst difference only reported.  The counts of
## the checked steps with an effect light (and the strong hit's) are printed.  SC3_LIGHT_VERBOSE lists the differences.
##
##   godot --headless --path remake --script res://tests/test_stage_lights.gd

const TOL := 2e-3
## The words FUN_0022bbc0 writes that the frames do not rewrite.
const LOADER_FIELDS := [0x08, 0x0c, 0x34, 0x38, 0x3c, 0x44, 0x48, 0x4c, 0x50, 0x54, 0x58, 0x5c, 0x60, 0x64, 0x68, 0x6c, 0x74, 0x80, 0x90,
		0x94, 0x98, 0x9c, 0xa0, 0xa4, 0xa8, 0xac]
const METEOR_TOL := 1e-3                 # the game's sin / exp / ln are polynomial approximations (FUN_001009b8, FUN_00100d88)
const TWO_RUNS_SHARE := 0.25                              # _capture: of the block's own change over two evaluations of one step
const LISTS_TORN_SHARE := 0.01                            # _lgt_capture: frames whose channel list was read while relinked
const INT_FIELDS := [0x08, 0x0c, 0x34, 0x48, 0x58]       # flag / byte words: compared exactly
const SPEC_FIELDS := [0x60, 0x64, 0x68, 0x6c, 0x90, 0x94, 0x98, 0x9c]   # FUN_00145378 rewrites them on the A-SPEC lights
## The view pair's kind-10 partner takes the pool's next object without FUN_00142248's clear: of LOADER_FIELDS FUN_00142d78 writes
## +0x50 / +0x54 / +0x58 on it (and +0x48's bits 8 / 9), the links +0x08; +0x0c is 0 on every capture.  The rest is what the
## object held before [C code, B03 0x142e00 / 0x142d78; C capture light_attract7.json: 0 at +0x38 / +0x3c, 0x400 at +0x48].
## The port's partner keeps FUN_00142248's defaults there: the channel blocks of light_attract7 / 8 and light_scene0428 come out
## the same with either (kind 10 has no branch in the evaluation's candidates; +0x38's maximum takes the view light's 1.0).
const PARTNER_FIELDS := [0x08, 0x0c, 0x50, 0x54, 0x58]
## The view pair's level factor +0x44: each frame's update writes it from the view (FUN_00144228's last FUN_00102eb0).
const VIEW_LEVEL := 0x44
const FIGHTER_TOL := 0.2                # channel 1: the channel point is approximated [L], differences above this are listed

var failures := 0


func _init() -> void:
	_helpers()
	var path := OS.get_environment("SC3_LIGHT_CAPTURE")
	if path != "":
		_capture(path)
		_fader_swing(path)
		var stage := OS.get_environment("SC3_LIGHT_STAGE")
		if stage != "":
			_loader(path, stage)
	var lp := OS.get_environment("SC3_LGT_CAPTURE")
	if lp != "":
		_lgt_capture(lp)
	var mp := OS.get_environment("SC3_METEOR_CAPTURE")
	if mp != "":
		_meteor_capture(mp)
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _helpers() -> void:
	var c := StageLights.hsv2rgb(Vector4(3.5, 0.2, 0.85, 1.0))
	check(c.is_equal_approx(Vector4(0.68, 0.765, 0.85, 1.0)), "hsv -> rgb (%s)" % c)
	var h := StageLights.rgb2hsv(Vector4(0.68, 0.765, 0.85, 1.0))
	check(absf(h.x - 3.5) < 1e-4 and absf(h.y - 0.2) < 1e-4 and absf(h.z - 0.85) < 1e-4, "rgb -> hsv (%s)" % h)
	check(absf(StageLights.hsv_luma(Vector4(3.5, 0.2, 0.85, 1.0)) - 0.779) < 1e-3, "FUN_0011b7f8 level")
	check(StageLights.hsv2rgb_clamped(Vector4(1.0, 0.15, 1.1, 1.0)).x == 1.0, "the clamped variant caps at 1")
	var sl := StageLights.new()
	var d := sl.dir_of(0.25, 0.0)
	check(d.is_equal_approx(Vector4(0, 1, 0, 1)), "elevation 1/4 turn points up")
	sl.scene_rot = _roty(0.05)
	var r := sl.dir_of(0.0, 0.0)
	check(absf(r.x - cos(0.05 * TAU)) < 1e-6 and absf(r.z + sin(0.05 * TAU)) < 1e-6, "the scene rotation turns the directions")
	# regression: the viewer fed M where the light code reads context +0x414 (FUN_00162cc8 stores M^-1 there, M at +0x418)
	var rock := Transform3D(Basis(Vector3.RIGHT, 0.03 * TAU), Vector3(0, 0.2, 0))
	var sc := StageLights.new()
	sc.set_scene(rock, rock.affine_inverse())
	var dv := sc.dir_of(0.0, 0.25)                          # (0, 0, 1) before the scene's turn
	var want_d := rock.affine_inverse().basis * Vector3(0, 0, 1)
	check(Vector3(dv.x, dv.y, dv.z).is_equal_approx(want_d), "the directions turn by M^-1 (%s / %s)" % [dv, want_d])
	var pv := StageLights.point(sc.scene_inv, Vector4(1, 0, 2, 1))
	check(Vector3(pv.x, pv.y, pv.z).is_equal_approx(rock * Vector3(1, 0, 2)), "the bit-10 spots take their point through M")
	# sc3_frame after the draws: marks, levels, points and the view-correction marks start over
	var f := StageLights.new()
	f.add_point(2, Vector3(1, 2, 3))
	f.mark_view(2)
	check(f.ev.decode_u32(0x154) == 4 and f.ev.decode_u32(0x1890) & 4 != 0, "a drawn fighter marks its channel")
	StageLights.sf(f.ev, StageLights.LEVELS + 8, 1.7)
	f.step()
	check(f.ev.decode_u32(0x154) == 0 and f.ev.decode_u32(0x1890) == 0x80000000, "the marks are cleared after the frame")
	check(StageLights.gf(f.ev, StageLights.LEVELS + 8) == 1.0, "the levels restart at 1")
	check(StageLights.gv(f.ev, StageLights.POINTS + 0x20) == Vector4.ZERO, "the channel points restart")
	# a loaded light only requests itself (+0xe bit 1); the update enables it (bit 0), or no channel would see it
	var t := PackedByteArray()                              # an AMBIENT and a directional light for the fighters
	t.resize(0x50 + 2 * 0xb0)
	t[0] = 2
	t[1] = 2
	for i in 2:
		var o := 0x50 + 0xb0 * i
		t.encode_u32(o + 0x20, 0x80000006)
		t[o + 0x24] = 5 if i == 0 else 2
		t.encode_float(o + 0x18, 0.3 if i == 0 else 1.0)    # value; w 1 as in every table
		t.encode_float(o + 0x1c, 1.0)
		t.encode_float(o + 0x84, 1.0)                       # the weights +0x38 / +0x3c (0 = skipped)
		t.encode_float(o + 0x88, 1.0)
	var e := StageLights.new()
	e.load_table(t)
	check(not StageLights.enabled(e.lights[1]), "a loaded light waits for the update")
	e.update_lights()
	check(StageLights.enabled(e.lights[1]), "the update enables a loaded light")
	e.add_point(1, Vector3(0, 1, 0))
	e.step()
	check(e.block(1).cols[1] != Color(0, 0, 0), "a loaded directional light reaches the fighter's block")
	_meteo_unit()
	_view_pair_unit()
	_fader_unit()
	_fader_amplitude()
	# the first evaluation already sees the levels at 1 (sc3_frame resets them after every frame), not the zeroed evaluator
	var amb := Color(e.block(1).ambient)
	e.add_point(1, Vector3(0, 1, 0))
	e.step()
	check(absf(amb.r - Color(e.block(1).ambient).r) < 0.05, "the first ambient is the settled one (%s / %s)" % [amb, e.block(1).ambient])


static func _roty(t: float) -> PackedFloat32Array:
	var c := cos(t * TAU)
	var s := sin(t * TAU)
	return PackedFloat32Array([c, 0, -s, 0, 0, 1, 0, 0, s, 0, c, 0, 0, 0, 0, 1])


static func _b(s: String) -> PackedByteArray:
	return Marshalls.base64_to_raw(s)


func _capture(path: String) -> void:
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var frames: Array = cap.frames
	if frames.is_empty() or not (frames[0] as Dictionary).has("clean"):
		print("capture: no read guards (an older tools/light_capture.py format), skipped")
		return
	var addrs: Array = frames[0].lights.keys()
	var index := {}
	for i in addrs.size():
		index[addrs[i].hex_to_int()] = i
	var verbose := OS.get_environment("SC3_LIGHT_VERBOSE") != ""
	var light_bad := 0
	var block_bad := 0
	var no_scene := 0                                       # steps on an instance-motion stage read without its matrices
	var worst := 0.0
	var tested := 0
	var torn := 0
	var fx_steps := 0                                       # checked channel-2 steps with an effect light (a point light) listed
	var strong_steps := 0                                   # ... with the strong hit's (HitSparks.LIGHT_STRONG's hue)
	var ch1_steps := 0                                      # steps whose channel-1 point was read (+0x610, two draws)
	var strong1_steps := 0
	var ch1_bad := 0
	for k in frames.size() - 1:
		var a: Dictionary = frames[k]
		var b: Dictionary = frames[k + 1]
		if int(b.counter) != int(a.counter) + 1:
			continue
		var runs := _b(b.eval).decode_s32(StageLights.STAMPS + 4) - _b(a.eval).decode_s32(StageLights.STAMPS + 4)
		if runs < 1 or runs > 2:                            # the evaluation ran once per frame drawn, not per game tick
			continue
		if not a.clean or not b.clean or _torn(a) or _torn(b) or (k + 2 < frames.size() and _cam_ahead(a, b, frames[k + 2])):
			torn += 1                                       # PINE read the frame while the game wrote it
			continue
		if _gone_after(a, b) or _table_switch(a, b):        # an effect light left the lists after frame b's evaluation; a
			torn += 1                                       # new stage's lights
			continue
		if _half_evaluated(a, b) or (k > 0 and _half_evaluated(frames[k - 1], a)) or _ramp_off(a, b) \
				or (k > 0 and _ramp_off(frames[k - 1], a)):
			torn += 1                                       # a block read while its channel was being evaluated
			continue
		# the directions turn by the instance motion's M^-1 (ctx+0x414); captures older than `scene` know it only on slot 2
		# (a slow yaw, the evaluator's +0x5f4)
		if not b.has("scene") and _b(b.ctx).decode_u32(0x414) != 0 and int(cap.get("stage", -1)) != 2:
			no_scene += 1
			continue
		tested += 1
		var evald := []                                     # the channels frame b evaluated (a channel not drawn keeps its block)
		for ch in 3:
			evald.append(_b(b.eval).decode_s32(StageLights.STAMPS + 4 * ch) != _b(a.eval).decode_s32(StageLights.STAMPS + 4 * ch))
		var own2 := runs == 1 and _point_is_ch2(b)          # two runs: the first one's channel point is not in the capture
		var own1 := runs == 1 and _own_point(b, 1).w > 0.0
		ch1_steps += int(own1)
		if own1:
			var fx1 := _effect_hues(b, "1")
			strong1_steps += int(fx1.any(func(h: float) -> bool: return absf(h - HitSparks.LIGHT_STRONG.x) < 1e-6))
		if own2:
			var fx := _effect_hues(b, "2")
			fx_steps += int(not fx.is_empty())
			strong_steps += int(fx.any(func(h: float) -> bool: return absf(h - HitSparks.LIGHT_STRONG.x) < 1e-6))
		var sl := _rig(a, b, addrs, index)
		for r in runs:
			for ch in StageLights.CHANNELS:                 # sc3_frame leaves the levels at 1 before every update (frame b
				StageLights.sf(sl.ev, StageLights.LEVELS + 4 * ch, 1.0)   # read before its reset holds the view light's add)
			sl.update_lights()
			for i in addrs.size():                          # flickering lights: their random state is not captured
				if _b(a.lights[addrs[i]]).decode_u32(0x18) != 0:
					sl.lights[i] = _b(b.lights[addrs[i]])
			for e in sl.get_meta("late_faders", []):
				sl.lights[e[0]] = (e[1] as PackedByteArray).duplicate()
			for e in sl.get_meta("effect_lights", []):      # effect lights: their task writes them
				sl.lights[e[0]] = (e[1] as PackedByteArray).duplicate()
			for ch in 3:
				if evald[ch] and not (sl.chans[ch] as Array).is_empty():
					sl.evaluate(ch)
			sl.frame += 1
		var evb := _b(b.eval)
		var listed := {}                                    # effect lights die: their memory is reused once off the lists
		for ch in b.lists:
			for it in b.lists[ch]:
				listed[int(it.light)] = true
		var b_bytes := {}                                   # frame b's light objects by address, those of its lists too
		for ch in b.lists:
			for it in b.lists[ch]:
				b_bytes[int(it.light)] = it.light_bytes
		var late: Dictionary = sl.get_meta("late", {})
		var faders := {}
		for e in sl.get_meta("late_faders", []):
			faders[e[0]] = true
		var check_ids: Array = range(addrs.size())
		for li in late:
			if not faders.has(li):
				check_ids.append(li)
		var effects := {}                                   # their tasks' lights, not the update's
		for e in sl.get_meta("effect_lights", []):
			effects[e[0]] = true
		for i in check_ids:
			var ad: int = addrs[i].hex_to_int() if i < addrs.size() else int(late[i])
			if StageLights.kind_of(sl.lights[i]) == 1 or not listed.has(ad) or effects.has(i):
				continue
			var want := _b(b.lights[addrs[i]]) if i < addrs.size() else _b(b_bytes[ad])
			for o in [0xb0, 0xe0]:
				var dv := StageLights.gv(sl.lights[i], o) - StageLights.gv(want, o)
				if dv.length() > TOL:
					light_bad += 1
					if verbose:
						print("frame %d light %x +%x: %s vs %s" % [k, ad, o, StageLights.gv(sl.lights[i], o), StageLights.gv(want, o)])
		if verbose and k % 20 == 10:
			for ch in [1]:
				for it in b.lists[str(ch)]:
					var gb := _b(b.nodes["%x" % int(it.node)]) if (b.nodes as Dictionary).has("%x" % int(it.node)) else _b(it.node_bytes)
					for n in sl.chans[ch]:
						if int(n.light) == int(index.get(int(it.light), -2)):
							print("node frame %d ch %d L%x k%d: w8 %.4f/%.4f wc %.4f/%.4f w10 %.4f/%.4f col %s/%s f2 %d/%d" % [k, ch,
									int(it.light), StageLights.kind_of(sl.lights[n.light]), n.w8, gb.decode_float(8), n.wc,
									gb.decode_float(0xc), n.w10, gb.decode_float(0x10), n.col, StageLights.gv(gb, 0x20), n.flag2,
									gb.decode_s16(2)])
		for ch in 3:
			for o in range(0, StageLights.BLOCK_SIZE, 16):
				var at := StageLights.BLOCK + StageLights.BLOCK_SIZE * ch + o
				var dv := StageLights.gv(sl.ev, at) - StageLights.gv(evb, at)
				if not evald[ch] or (ch == 2 and not own2):
					continue
				if ch == 1 and own1:
					if dv.length() > TOL:
						ch1_bad += 1
						if verbose:
							print("frame %d ch 1 +%x: %s vs %s" % [k, o, StageLights.gv(sl.ev, at), StageLights.gv(evb, at)])
					continue
				if ch == 1:
					if verbose and dv.length() > FIGHTER_TOL:
						print("fighter frame %d ch %d +%x: %s vs %s" % [k, ch, o, StageLights.gv(sl.ev, at), StageLights.gv(evb, at)])
					worst = maxf(worst, dv.length())
				elif runs == 2 and dv.length() <= TWO_RUNS_SHARE * (StageLights.gv(evb, at) - StageLights.gv(_b(a.eval), at)).length():
					continue                                # the view light of the first run is not in the capture, frame b's stood in
				elif dv.length() > TOL:
					block_bad += 1
					if verbose:
						print("frame %d ch %d +%x: %s vs %s" % [k, ch, o, StageLights.gv(sl.ev, at), StageLights.gv(evb, at)])
	print("capture: %d steps (%d torn reads skipped), %d light mismatches, %d channel 0 / 2 block mismatches, channel 1 worst %.4f"
			% [tested, torn, light_bad, block_bad, worst])
	if no_scene:
		print("capture: %d steps on a stage with an instance motion read without its matrices (`scene`), not checked" % no_scene)
	print("capture: %d checked channel-2 steps with an effect light, %d with the strong hit's" % [fx_steps, strong_steps])
	print("capture: %d channel-1 steps with its own point (%d with the strong hit's light), %d block mismatches"
			% [ch1_steps, strong1_steps, ch1_bad])
	check(tested > 0, "the capture has consecutive frames")
	check(light_bad == 0, "light update matches the game (%d)" % light_bad)
	check(block_bad == 0, "channel 0 / 2 evaluation matches the game (%d)" % block_bad)
	check(ch1_bad == 0, "channel 1 evaluation matches the game where its point was read (%d)" % ch1_bad)


## The hues (+0xa0) of the point lights (kind 8: the effect lights) on channel `ch`'s list of frame `f`.
static func _effect_hues(f: Dictionary, ch: String) -> Array:
	var out := []
	for it in f.lists.get(ch, []):
		var lb := _b(it.light_bytes) if it.light_bytes else PackedByteArray()
		if lb.size() >= 0xa4 and StageLights.kind_of(lb) == EffectLights.LIGHT_POINT:
			out.append(lb.decode_float(0xa0))
	return out


## The loader's lights come from a pool of 31 objects (FUN_0022b690: A10 0x44a4d0 .. 0x44c1e0); effect lights live elsewhere.
static func _in_pool(cap: Dictionary, addr: int) -> bool:
	var base := _pool_base(cap)
	return addr >= base and addr < base + 31 * StageLights.LIGHT_SIZE


## The light pool's first object (FUN_0022b690 [B03 0x22b1a8]: 31 objects of 0xf0 bytes, handed out from this one up).
static func _pool_base(cap: Dictionary) -> int:
	return 0x44a4d0 + (-0x600 if cap.build == "B03" else 0)


## LgtLight against the game (SC3_LGT_CAPTURE=<tools/light_capture.py --force 35 json>, a4/0592): from the task and the
## background's group-1 light of frame k and what LgtCtrl wrote in frame k + 1, one lgt_step must give frame k + 1's level,
## flag, count and that light's colour and angles, and the fighters' view light on channel 1 exactly while the task flashes.
func _lgt_capture(path: String) -> void:
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var frames: Array = cap.frames
	var bad := 0
	var steps := 0
	var flashes := 0
	var lists_torn := 0
	var view_light := PackedByteArray()
	var partner := PackedByteArray()
	for f in frames:                                        # the view light and its kind-10 partner as a flash lists them
		for it in f.lists["1"]:
			var lb := _b(it.light_bytes)
			if lb.size() < StageLights.LIGHT_SIZE:
				continue
			if lb[0x35] == 9 and view_light.is_empty():
				view_light = lb
			elif lb[0x35] == 10 and partner.is_empty():
				partner = lb
	for k in frames.size() - 1:
		var a: Dictionary = frames[k]
		var b: Dictionary = frames[k + 1]
		if int(b.counter) != int(a.counter) + 1 or not a.has("lgt") or not (a.lights as Dictionary).has("44a560"):
			continue
		# the tasks step once per frame drawn (the evaluator's stamp), and a list read while the game relinks it repeats lights
		if _b(b.eval).decode_s32(StageLights.STAMPS + 4) - _b(a.eval).decode_s32(StageLights.STAMPS + 4) != 1 \
				or _relinked(a) or _relinked(b):
			continue
		var ta := _b(a.lgt)
		var tb := _b(b.lgt)
		var sl := StageLights.new()
		var la := StageLights.new_light()                   # A: only its kind matters once held
		la[0x35] = 2
		sl.lights = [la, _b(a.lights["44a560"]), view_light.duplicate(), partner.duplicate()]
		sl.lights[2].encode_u32(0x70, 4)
		sl.lights[3].encode_u32(0x70, 3)
		for i in 2:                                         # 9 / 10 on channel 1 as frame k had them
			sl.lights[2 + i].encode_u16(0x8, 0)
		if _lists_kind9(a):
			sl.link(2, StageLights.FIGHTER_MASK)
			sl.link(3, StageLights.FIGHTER_MASK)
		sl.lgt_create()
		sl.lgt.a = 0
		sl.lgt.b = 1
		sl.lgt.c = 2
		var saved := []
		for s0 in [0x64, 0x78, 0x8c]:
			saved.append([ta.decode_float(s0), ta.decode_float(s0 + 4), ta.decode_float(s0 + 8), ta.decode_float(s0 + 12),
					ta.decode_float(s0 + 16)])
		sl.lgt.saved = saved
		sl.lgt.flag = ta.decode_u32(0x50)
		sl.lgt.count = ta.decode_u32(0x54)
		sl.lgt.angles = Vector2(ta.decode_float(0xa0), ta.decode_float(0xa4))
		sl.lgt.half = ta.decode_float(0xa8)
		sl.lgt.level = ta.decode_float(0xac)
		if tb.decode_float(0xa8) != 0.0 or (tb.decode_u32(0x50) == 0 and ta.decode_u32(0x50) == 0 and ta.decode_float(0xa8) != 0.0):
			sl.lgt_flash(Vector2(tb.decode_float(0xa0), tb.decode_float(0xa4)), tb.decode_float(0xa8))
			flashes += 1
		sl.lgt_step(1.0 / 60.0)
		steps += 1
		var lb := _b(b.lights["44a560"])
		var got := [sl.lgt.level, float(sl.lgt.flag), float(sl.lgt.count), StageLights.gf(sl.lights[1], 0xa0),
				StageLights.gf(sl.lights[1], 0xa4), StageLights.gf(sl.lights[1], 0xa8), StageLights.gf(sl.lights[1], 0x50),
				StageLights.gf(sl.lights[1], 0x54), 1.0 if sl.linked(2, 2) else 0.0]
		var c_on := _lists_kind9(b)
		var want := [tb.decode_float(0xac), float(tb.decode_u32(0x50)), float(tb.decode_u32(0x54)), lb.decode_float(0xa0),
				lb.decode_float(0xa4), lb.decode_float(0xa8), lb.decode_float(0x50), lb.decode_float(0x54), 1.0 if c_on else 0.0]
		for i in got.size():
			if absf(float(got[i]) - float(want[i])) <= 1e-4:
				continue
			if i == got.size() - 1 and not b.clean and (_lists_kind9(a) != c_on or _lists_kind9(frames[mini(k + 2, frames.size() - 1)]) != c_on):
				lists_torn += 1                             # the channel's list read while the game relinks it, a neighbour has the port's
				break
			bad += 1
			print("lgt frame %d field %d: %s vs %s" % [k, i, got[i], want[i]])
			break
	print("lgt capture: %d steps (%d with a flash write), %d mismatches, %d lists read while the game relinks them" % [
			steps, flashes, bad, lists_torn])
	check(lists_torn <= steps * LISTS_TORN_SHARE, "the view light's list follows the flash (%d frames apart)" % lists_torn)
	check(steps > 0 and flashes > 0, "the capture has steps through a flash")
	check(bad == 0, "LgtLight matches the game (%d)" % bad)


static func _relinked(f: Dictionary) -> bool:
	for ch in f.lists:
		var seen := {}
		for it in f.lists[ch]:
			if seen.has(int(it.light)):
				return true
			seen[int(it.light)] = true
		if not (f.lists[ch] as Array).is_empty() and _b(f.lists[ch][0].light_bytes)[0x35] != 5:
			return true                                     # every channel starts with its AMBIENT
	return false


## MeteoSun on a table with an AMBIENT and a view light (kind 9) per side: dark AMBIENT copies whose value is the source's x the
## block's blend (0 while the meteor is far, the blend as it approaches), the view light blended towards the target colour.
## Regression (a4/0428, light_attract7.json): the fighters' view light (kind 9, FUN_00142f68) leans away from a light behind
## the view's back axis (0, 0, -1) (DAT_004be090), its kind-10 partner (FUN_00142eb8) mirrors the lean, both colours are
## scaled by the level factor +0x44 (FUN_00144228's last FUN_00102eb0), and the partner, linked first, is updated second.
func _view_pair_unit() -> void:
	var t := PackedByteArray()
	t.resize(0x50 + 0xb0)
	t[0] = 1
	t[1] = 2
	var o := 0x50
	t.encode_float(o, 0.05)                                 # elevation
	t.encode_float(o + 4, 0.2)                              # yaw: the light lies behind the view (+z in view space)
	for i in 4:
		t.encode_float(o + 0x10 + 4 * i, [2.0, 0.5, 1.0, 1.0][i])
	t.encode_u32(o + 0x20, StageLights.FIGHTER_MASK)
	t[o + 0x24] = 9
	t.encode_float(o + 0x60, 0.2)                           # -> +0x74, the channels' level add
	t.encode_float(o + 0x84, 1.0)
	t.encode_float(o + 0x88, 1.0)
	var sl := StageLights.new()
	sl.load_table(t)
	var k9 := -1
	var k10 := -1
	for i in sl.lights.size():
		match StageLights.kind_of(sl.lights[i]):
			9: k9 = i
			10: k10 = i
	check(k9 >= 0 and k10 >= 0, "the loader makes a view light and its partner")
	if k9 < 0 or k10 < 0:
		return
	check(sl.order.find(k9) < sl.order.find(k10), "the partner, linked first, is updated after the view light")
	check(k9 < k10, "the view light takes the pool's object before its partner (%d, %d)" % [k9, k10])   # FUN_0022b1f8 twice
	sl.update_lights()
	var d := Vector3(cos(0.2 * TAU) * cos(0.05 * TAU), 0.0, sin(0.2 * TAU) * cos(0.05 * TAU)).normalized()
	var c := -d.z                                           # the view is the identity: the back axis is world -z
	var k := c * 0.1783611
	var l9 := sl.lights[k9]
	var l10 := sl.lights[k10]
	check(absf(StageLights.gf(l9, 0x28) - (0.2 + k)) < 1e-5, "the view light leans by its dot with the back axis (%f)" % StageLights.gf(l9, 0x28))
	check(absf(StageLights.gf(l9, 0x44) - (1.0 - 0.2 * c)) < 1e-5, "its level factor rises (%f)" % StageLights.gf(l9, 0x44))
	check(absf(StageLights.gf(l10, 0x28) - (0.2 - k)) < 1e-5, "the partner leans the other way (%f)" % StageLights.gf(l10, 0x28))
	check(StageLights.gf(l10, 0x44) == StageLights.gf(l9, 0x44), "the partner takes this frame's level factor")
	var want := StageLights.hsv2rgb(Vector4(2.0, 0.5, 1.0, 1.0)) * StageLights.gf(l9, 0x44)
	check(StageLights.gv(l9, 0xe0).is_equal_approx(want) and StageLights.gv(l10, 0xe0).is_equal_approx(want),
			"both colours, w too, x the level factor (%s / %s)" % [StageLights.gv(l9, 0xe0), want])
	var lv := StageLights.gf(sl.ev, StageLights.LEVELS + 4)
	check(absf(lv - (1.0 + 0.2 * (1.0 - c) * 0.5)) < 1e-5, "the channels' level takes +0x74 x (1 - c) / 2 (%f)" % lv)


func _meteo_unit() -> void:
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
	var sl := StageLights.new()
	sl.load_table(t)
	sl.update_lights()
	var m := {points = StageFx.METEOR_POINTS, t6c = 285.0 / 360.0, t70 = 250.0 / 360.0, t74 = 215.0 / 360.0, r7c = 0.0,
			r84 = 0.0, state = 0, flash = 0.0, level = 1.0, target = 1.0, heading = 0.9, elev = 0.03}
	sl.meteo_create(m)
	sl.meteo_step(m)
	var copies: Array = sl.meteo.copies
	check(copies.size() == 2, "an AMBIENT copy per side (%d)" % copies.size())
	if copies.size() < 2:
		return
	var c: PackedByteArray = sl.lights[copies[0].li]
	check(StageLights.kind_of(c) == 5 and c[0xd] == 1 and c.decode_u16(0x4a) == 1, "the copy is a dark kind-5 light")
	check(StageLights.gf(c, 0xa8) == 0.0, "far away the copy is off")
	m.heading = 0.7                                       # between the thresholds: blend (0.7917 - 0.7) / (0.7917 - 0.5972)
	sl.meteo_step(m)
	var blend: float = sl.meteo.blocks[0][7]
	check(absf(blend - minf((285.0 / 360.0 - 0.7) / (70.0 / 360.0), 1.0)) < 1e-4, "the blend follows the heading (%f)" % blend)
	check(absf(StageLights.gf(c, 0xa8) - 0.5 * blend) < 1e-5, "the copy's value is the source's x the blend")


## The game's random draws, handed out in the order the port asks for them.
class QueuedRng extends GameRng:
	var queue: Array = []

	func tt_float() -> float:
		return queue.pop_front() if not queue.is_empty() else 0.5

	func pm_float() -> float:
		return queue.pop_front() if not queue.is_empty() else 0.5


static func _f(b: PackedByteArray, o: int) -> float:
	return b.decode_float(o)


static func _wrap(x: float) -> float:
	return x - floorf(x)


## FUN_00144228's faders (StageLights._fader_own, FUN_00144118 / FUN_001441b8): a light of the list +0x40 whose +0xc is 1 gets
## one while STG_MDL lives (`stage_model`), none outside the list or of another type; +0xc cleared or changed ends it.
## Regression: every light of the pool with +0xc = 1 got a fader at once, also outside the list and before STG_MDL (C capture,
## load_tasks0324.json: the six LigtCtrl tasks (vtable 0x4b1500) appear in the stage load's frame, after STG_MDL).
func _fader_unit() -> void:
	var t := PackedByteArray()
	t.resize(0x50 + 0xb0 * 2)
	t[0] = 2
	t[1] = 2
	for i in 2:
		var o := 0x50 + 0xb0 * i
		t.encode_u32(o + 0x20, StageLights.FIGHTER_MASK)
		t[o + 0x24] = 7                                     # spots
		t[o + 0x28] = 1                                     # LigtCtrl's type
		t.encode_float(o + 0x88, 1.0)
	var sl := StageLights.new()
	sl.stage_model = false
	sl.load_table(t)
	var spots := sl.order.filter(func(i: int) -> bool: return StageLights.kind_of(sl.lights[i]) == 7)
	check(spots.size() == 2, "two listed spots (%d)" % spots.size())
	if spots.size() != 2:
		return
	var stray := StageLights.new_light()                    # a light outside the list +0x40
	stray[0x35] = 7
	stray[0xc] = 1
	sl.lights.append(stray)
	var drawn := sl.rng.copy()
	for k in 3:
		sl.update_lights()
	check(sl.faders.is_empty() and spots.all(func(i: int) -> bool: return sl.lights[i].decode_u32(0x18) == 0)
			and sl.rng.same_state(drawn), "no fader and no draw without STG_MDL (+0x18 stays 0, asked again each update)")
	sl.stage_model = true
	sl.update_lights()
	check(sl.faders.size() == 2 and spots.all(func(i: int) -> bool: return sl.faders.has(i) and sl.lights[i].decode_u32(0x18) != 0),
			"the listed spots get their faders once STG_MDL lives (%s)" % [sl.faders.keys()])
	check(not sl.faders.has(sl.lights.size() - 1), "a light outside the list gets none")
	sl.lights[spots[0]][0xc] = 0
	sl.lights[spots[1]][0xc] = 2
	sl.update_lights()
	check(sl.faders.is_empty() and spots.all(func(i: int) -> bool: return sl.lights[i].decode_u32(0x18) == 0),
			"+0xc cleared or changed to another type ends the fader (FUN_001441b8) and makes none")
	sl.lights[spots[1]][0xc] = 1
	sl.update_lights()
	check(sl.faders.keys() == [spots[1]], "back to type 1 it gets a new one (%s)" % [sl.faders.keys()])
	sl.remove_light(spots[1], StageLights.FIGHTER_MASK)
	check(sl.faders.is_empty(), "a removed light leaves no fader on its slot (%s)" % [sl.faders.keys()])



## The faders' swing (FUN_00143760 / FUN_00143e58): the amplitude is the light's +0x80 (the table's +0x8c), which every update
## reads into the task's +0xa8.  A directional light and a spot swing their yaw +0x24 by at most +0x80 / 45 turns about their
## rest +0x50 and their value +0xd8 by 5 % of it; a torch (kind 8) moves its point +0xc0 / +0xc8 by at most 0.2 x 2 +0x80 about
## its rest.  Regression (2026-12-11): the port took the task's copy of the light's +0x4c (1.0 on a directional light, 4.5 on
## the torches), so 0270's stage light swung four times as far as the game's (its temple's lighting jumped about every second)
## and the torches flew about.
func _fader_amplitude() -> void:
	var kinds := [2, 7, 8]
	var amps := [0.24, 0.4, 0.15]
	var t := PackedByteArray()
	t.resize(0x50 + 0xb0 * kinds.size())
	t[0] = kinds.size()
	t[1] = 2
	for i in kinds.size():
		var o := 0x50 + 0xb0 * i
		t.encode_u32(o + 0x20, 0x80000001)
		t[o + 0x24] = kinds[i]
		t[o + 0x28] = 1                                     # LigtCtrl's type
		t.encode_float(o + 0x10, 0.5)                       # HSV, w 1
		t.encode_float(o + 0x14, 0.5)
		t.encode_float(o + 0x18, 0.8)
		t.encode_float(o + 0x1c, 1.0)
		t.encode_float(o + 0x30, 1.0)                       # the torch's rest point
		t.encode_float(o + 0x50, 4.5)                       # +0x4c of a spot or a torch (0116's torches: 4.5)
		t.encode_float(o + 0x84, 1.0)
		t.encode_float(o + 0x88, 1.0)
		t.encode_float(o + 0x8c, amps[i])
	var sl := StageLights.new()
	sl.rng.seed_all(0x5a3)                                 # an unseeded generator draws 0
	sl.load_table(t)
	sl.update_lights()                                      # makes the faders; they run from the next update
	var swing := {}                                         # kind -> [its largest swing, its bound, the swing's floor]
	var value := {}                                         # kind -> the largest value change / the rest value
	for k in 3000:
		sl.update_lights()
		for i in sl.order:
			var l: PackedByteArray = sl.lights[i]
			var kind := StageLights.kind_of(l)
			var a: float = amps[kinds.find(kind)]
			if kind == 8:
				var d := maxf(absf(StageLights.gf(l, 0xc0) - StageLights.gf(l, 0x90)), absf(StageLights.gf(l, 0xc8) - StageLights.gf(l, 0x98)))
				var s: Array = swing.get(kind, [0.0, 0.2 * 2.0 * a, 0.2 * a])
				s[0] = maxf(s[0], d)
				swing[kind] = s
			elif kind == 2 or kind == 7:
				var d := absf(fposmod(StageLights.gf(l, 0x24) - StageLights.gf(l, 0x50) + 0.5, 1.0) - 0.5)
				var s: Array = swing.get(kind, [0.0, a / 45.0, 0.9 * a / 45.0])
				s[0] = maxf(s[0], d)
				swing[kind] = s
				value[kind] = maxf(value.get(kind, 0.0), absf(StageLights.gf(l, 0xd8) / StageLights.gf(l, 0xa8) - 1.0))
	check(swing.size() == 3, "the three faders ran (%s)" % [swing.keys()])
	for kind in swing:
		var s: Array = swing[kind]
		check(s[0] <= s[1] * 1.0001 + 1e-6 and s[0] >= s[2], "kind %d swings by its +0x80: %.5f within %.5f .. %.5f" % [kind, s[0], s[2], s[1]])
	for kind in value:
		var a: float = amps[kinds.find(kind)]
		check(value[kind] <= 0.05 * a + 1e-5, "kind %d's value within 5 %% of +0x80 (%.4f / %.4f)" % [kind, value[kind], 0.05 * a])


## The faders against the game (SC3_LIGHT_CAPTURE): on the clean frames every fader of kinds 2 / 6 / 7 keeps within the bounds
## its amplitude A = +0x80 sets and reaches them: kinds 2 / 7 their yaw +0x24 within A / 45 turns of the rest +0x50, every kind its
## value +0xd8 within A / 20 of the rest +0xa8 and its saturation +0xd4 within 0.85 +- 0.15 A of the rest +0xa4 (kind 6: 0.9 +-
## 0.1 A); a torch (kind 8) its point +0xc0 .. +0xc8 within 0.4 A across and 0.5 A up of its rest +0x90 (the view's share d
## scales A by 1.5 + d / 2), reaching half of them (light_attract7 on 0428: yaw 0.0058 .. 0.0081 turns, the old reading's +0x4c =
## 0.6 allowed 0.0133; light_meteor0324: kinds 2 and 7; light_lightning0592 and light_attract7: kind 6; light_attract7 / 9 on
## 0358: four torches, A 0.2, up to 0.075 / 0.093 where the old +0x4c of 16 allowed 6.4 / 8); the port's flicker run from the
## light's first captured state keeps and reaches the same bounds.  A light is told by its address, task and +0x80; frames before the fader's first run
## (+0xd8 still 0) are left out.
func _fader_swing(path: String) -> void:
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var seen := {}                                          # key -> [frames, the largest swings Vector3, first light bytes]
	for f: Dictionary in cap.frames:
		if not f.get("clean", false):
			continue
		for a: String in f.lights:
			var l := _b(f.lights[a])
			var kind := StageLights.kind_of(l)
			if l[0xc] != 1 or l.decode_u32(0x18) == 0 or not [2, 6, 7, 8].has(kind) or _f(l, 0xd8) == 0.0 or _f(l, 0xa8) == 0.0:
				continue
			var key := "%s:%x:%x" % [a, l.decode_u32(0x18), l.decode_u32(StageLights.AMPLITUDE)]
			var s: Array = seen.get(key, [0, Vector3.ZERO, l])
			s[0] += 1
			s[1] = (s[1] as Vector3).max(_swing_of(l))
			seen[key] = s
	var checked := 0
	for key in seen:
		var s: Array = seen[key]
		if s[0] < 20:                                       # too few frames to reach the bounds
			continue
		checked += 1
		var l: PackedByteArray = (s[2] as PackedByteArray).duplicate()
		var bound := _swing_bound(l)
		var game: Vector3 = s[1]
		var kind := StageLights.kind_of(l)
		check(_within(game, bound, 0.5 if kind == 8 else 0.9), "the game's fader %s (kind %d) swings by +0x80: %s of %s (%d frames)"
				% [key, StageLights.kind_of(l), game, bound, s[0]])
		var sl := StageLights.new()
		sl.rng.seed_all(0x5a3)
		var fd := sl._fader_new(l)
		var port := Vector3.ZERO
		for k in 3000:
			if kind == 8:
				sl._flicker_point(l, fd)
			else:
				sl._flicker(l, fd, kind == 6)
			port = port.max(_swing_of(l))
		check(_within(port, bound, 0.5 if kind == 8 else 0.95), "the port's fader %s (kind %d) swings by +0x80: %s of %s" % [key, kind, port, bound])
	print("faders: %d lights checked against the game's swing" % checked)


## A fader's swings off its rest: the yaw (kinds 2 / 7; kind 6 puts its rest back), the value and the saturation (from the middle
## of its range, 0.85 or kind 6's 0.9 of the rest), as fractions; a torch's point across and up.
static func _swing_of(l: PackedByteArray) -> Vector3:
	var kind := StageLights.kind_of(l)
	if kind == 8:
		return Vector3(maxf(absf(_f(l, 0xc0) - _f(l, 0x90)), absf(_f(l, 0xc8) - _f(l, 0x98))), absf(_f(l, 0xc4) - _f(l, 0x94)), 0.0)
	var yaw := 0.0 if kind == 6 else absf(fposmod(_f(l, 0x24) - _f(l, 0x50) + 0.5, 1.0) - 0.5)
	var value := absf(_f(l, 0xd8) / _f(l, 0xa8) - 1.0)
	var sat := absf(_f(l, 0xd4) / _f(l, 0xa4) - (0.9 if kind == 6 else 0.85)) if _f(l, 0xa4) > 0.0 else 0.0
	return Vector3(yaw, value, sat)


## FUN_00143760 / FUN_00143ac0 / FUN_00143e58's bounds of `_swing_of` for the amplitude A = +0x80: A / 45, A / 20, 0.15 A (kind 6:
## 0, A / 20, 0.1 A; kind 8: 0.2 and 0.25 of the largest 2 A).
static func _swing_bound(l: PackedByteArray) -> Vector3:
	var a := _f(l, StageLights.AMPLITUDE)
	if StageLights.kind_of(l) == 8:
		return Vector3(0.4 * a, 0.5 * a, 0.0)
	return Vector3(0.0, 0.05 * a, 0.1 * a) if StageLights.kind_of(l) == 6 else Vector3(a / 45.0, 0.05 * a, 0.15 * a)


## Every swing within its bound and reaching `share` of it (a saturation clamped at 1 only within).
static func _within(got: Vector3, bound: Vector3, share: float) -> bool:
	for i in 3:
		if got[i] > bound[i] * 1.002 + 1e-6 or (i < 2 and got[i] < share * bound[i]):
			return false
	return true


## The meteor and MeteoSun against the game (SC3_METEOR_CAPTURE=<tools/light_capture.py --force 18 --tasks 0x4b2490,0x4b2430
## json>, a4/0324): from the meteor task, the MeteoSun task and the two kind-9 lights of frame k, the world position frame k + 1
## gave (the task's +0xc0, or its value before the 3/4 blend in state 1) and the random draws frame k + 1's phases imply, one
## meteor_update + MeteoSun light pass must give frame k + 1's meteor (state, flash, level, heading, elevation) and lights.
## MeteoSun runs after the meteor; only clean reads, the lights from the same batch as the tasks.
func _meteor_capture(path: String) -> void:
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var mt := ""
	var st := ""
	for t in cap.tasks:
		if cap.tasks[t] == "4b2490":
			mt = t
		elif cap.tasks[t] == "4b2430":
			st = t
	var frames: Array = cap.frames
	var steps := 0
	var bad := 0
	var strikes := 0
	for k in frames.size() - 1:
		var fa: Dictionary = frames[k]
		var fb: Dictionary = frames[k + 1]
		if not fa.clean or not fb.clean or int(fb.counter) != int(fa.counter) + 1 or _b(fb.eval).decode_s32(StageLights.STAMPS + 4) - _b(fa.eval).decode_s32(StageLights.STAMPS + 4) != 1:
			continue
		var ma := _b(fa.tasks[mt])
		var mb := _b(fb.tasks[mt])
		if ma.decode_u32(0x88) > 2 or mb.decode_u32(0x88) > 2 or _f(ma, 0x6c) <= 0.0:
			continue                                        # the task's memory reused after the stage
		if ma == mb:
			continue                                        # the task ended with its bout: its memory stands still, the lights load anew
		var m := {t6c = _f(ma, 0x6c), t70 = _f(ma, 0x70), t74 = _f(ma, 0x74), r7c = _f(ma, 0x7c), r84 = _f(ma, 0x84),
				state = ma.decode_u32(0x88), flash = _f(ma, 0x64), level = _f(ma, 0x5c), target = _f(ma, 0x68),
				heading = _f(ma, 0x90), elev = _f(ma, 0x8c), pos = Vector3(_f(ma, 0xc0), _f(ma, 0xc4), _f(ma, 0xc8)),
				prev = Vector3(_f(ma, 0xa0), _f(ma, 0xa4), _f(ma, 0xa8))}
		var pb := Vector3(_f(mb, 0xc0), _f(mb, 0xc4), _f(mb, 0xc8))
		var world := pb if int(m.state) != 1 else (pb - (m.prev as Vector3) * 0.75) / 0.25
		var nf := 1.0                                       # DAT_00399570: the frames the game counted (2 when it lags)
		if _f(ma, 0x64) > 0.0 and _f(mb, 0x64) > 0.0:
			nf = roundf((_f(ma, 0x64) - _f(mb, 0x64)) / float(m.r7c))
		elif _f(ma, 0x64) == 0.0 and _f(ma, 0x5c) < _f(ma, 0x68) and _f(mb, 0x5c) < _f(mb, 0x68):
			nf = roundf((_f(mb, 0x5c) - _f(ma, 0x5c)) / float(m.r84))
		StageFx.meteor_update(m, world, nf)
		var m_sun := m                                      # MeteoSun runs after the meteor and sees this frame's [C capture]
		steps += 1
		if float(m.flash) > 0.0:
			strikes += 1
		# MeteoSun: its blocks and the two kind-9 lights of frame k, the draws frame k + 1 implies
		var sa := _b(fa.tasks[st])
		var sb := _b(fb.tasks[st])
		var sl := StageLights.new()
		var q := QueuedRng.new()
		sl.rng = q
		sl.meteo = {slots = [-1, -1], blocks = [], state = sa.decode_u32(0x5c), copies = [], factor = false}
		var want_lights := []
		for c in 2:
			var bp := PackedFloat32Array()
			var bb := PackedFloat32Array()
			for i in 0x18:
				bp.append(_f(sa, 0x70 + 0x60 * c + 4 * i))
				bb.append(_f(sb, 0x70 + 0x60 * c + 4 * i))
			sl.meteo.blocks.append(bp)
			# the light objects read in the same batch as the tasks (the lists are walked after it and can run a frame ahead)
			var key := "%x" % sa.decode_u32(0x54 + 4 * c)
			var la := _b(fa.lights[key]) if (fa.lights as Dictionary).has(key) else PackedByteArray()
			var lb := _b(fb.lights[key]) if (fb.lights as Dictionary).has(key) else PackedByteArray()
			sl.lights.append(la)
			want_lights.append([lb, bb])
			var d := float(m_sun.t6c) - float(m_sun.heading)
			if int(sl.meteo.state) == 2 or d <= 0.0:
				q.queue.append(_wrap(bb[0xc] - bp[0xc]) / 0.14142135)
				q.queue.append(_wrap(bb[0xd] - bp[0xd]) / 0.022360679)
			elif float(m_sun.flash) > 0.0 or int(sl.meteo.state) == 1:
				q.queue.append(_wrap(bb[4] - bp[4]) / 0.36999997)
				q.queue.append(_wrap(bb[5] - bp[4]) / 0.22999999)
				q.queue.append(_wrap(bb[6] - bp[6] - bp[9]) / bp[0xa] if bp[0xa] != 0.0 else 0.0)
		if sl.lights[0].is_empty() or sl.lights[1].is_empty() or (want_lights[0][0] as PackedByteArray).is_empty():
			continue
		for c in 2:
			sl._meteo_light(m_sun, c, sl.meteo.blocks[c])
		var got := [float(m.state), float(m.flash), float(m.level), float(m.heading), float(m.elev), float(sl.meteo.state)]
		var want := [float(mb.decode_u32(0x88)), _f(mb, 0x64), _f(mb, 0x5c), _f(mb, 0x90), _f(mb, 0x8c), float(sb.decode_u32(0x5c))]
		for c in 2:
			var lb: PackedByteArray = want_lights[c][0]
			var bb: PackedFloat32Array = want_lights[c][1]
			for o in [0xa0, 0xa4, 0xa8, 0x50, 0x54]:
				got.append(StageLights.gf(sl.lights[c], o))
				want.append(lb.decode_float(o) if lb.size() >= StageLights.LIGHT_SIZE else StageLights.gf(sl.lights[c], o))
			got.append(sl.meteo.blocks[c][7])
			want.append(bb[7])
		for i in got.size():
			var dv := absf(float(got[i]) - float(want[i]))
			if i in [3, 9, 10, 15, 16]:
				dv = minf(dv, absf(1.0 - dv))               # angles wrap at 1
			if i in [8, 14]:
				dv /= maxf(absf(float(want[i])), 1.0)       # the values through the game's exp / ln approximations
			if dv > METEOR_TOL:
				bad += 1
				print("meteor frame %d field %d: %s vs %s" % [k, i, got[i], want[i]])
				break
	print("meteor capture: %d steps (%d during a flash), %d mismatches" % [steps, strikes, bad])
	check(steps > 0 and strikes > 0, "the capture has steps through a flash")
	check(bad == 0, "the meteor and MeteoSun match the game (%d)" % bad)


static func _lists_kind9(f: Dictionary) -> bool:
	return (f.lists["1"] as Array).any(_kind9)


static func _kind9(it: Dictionary) -> bool:
	var lb := _b(it.light_bytes)
	return lb.size() >= StageLights.LIGHT_SIZE and lb[0x35] == 9


## FUN_0022bbc0 against the game: SC3_LIGHT_STAGE=<the captured stage's glb> loaded by StageLights.load_table must give the
## channel lists of the capture's first frame, light by light, in the fields the loader writes and the frame leaves alone.
func _loader(cap_path: String, glb: String) -> void:
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(cap_path))
	var ex := BoutHarness.glb_extras(glb)
	check(ex.has("sc3_lights"), "the stage glb carries extras.sc3_lights")
	if not ex.has("sc3_lights"):
		return
	var sl := StageLights.new()
	sl.load_table(_b(ex.sc3_lights.table))
	sl.update_lights()                                      # the first update enables what the loader requested
	var f0: Dictionary = cap.frames[0]
	var bad := 0
	for ch in 3:
		var want: Array = (f0.lists[str(ch)] as Array).filter(func(it): return _in_pool(cap, int(it.light)))
		var got: Array = sl.chans[ch]
		var game_kinds := want.map(func(it): return _b(it.light_bytes)[0x35])
		var port_kinds := got.map(func(n): return StageLights.kind_of(sl.lights[n.light]))
		check(game_kinds == port_kinds, "channel %d list kinds %s vs %s" % [ch, port_kinds, game_kinds])
		var pool := want.map(func(it): return (int(it.light) - _pool_base(cap)) / StageLights.LIGHT_SIZE)
		var port_pool := got.map(func(n): return int(n.light))
		check(pool == port_pool, "channel %d: the lights' indices are the pool's (FUN_0022b1f8 order) %s vs %s" % [ch, port_pool, pool])
		for j in mini(want.size(), got.size()):
			var g := _b(want[j].light_bytes)
			var l: PackedByteArray = sl.lights[got[j].light]
			for o in LOADER_FIELDS:
				if g[0x35] == 1 and o in SPEC_FIELDS:
					continue
				if (g[0x35] == 10 and o not in PARTNER_FIELDS) or (g[0x35] in [9, 10] and o == VIEW_LEVEL):
					continue
				var differs := l.decode_u32(o) != g.decode_u32(o)
				if differs and (o in INT_FIELDS or absf(l.decode_float(o) - g.decode_float(o)) > 1e-6):
					bad += 1
					print("loader ch %d #%d k%d +%x: %08x vs %08x" % [ch, j, g[0x35], o, l.decode_u32(o), g.decode_u32(o)])
	check(bad == 0, "the loader's lights match the game (%d)" % bad)


## A frame PINE read while the game was writing it: the evaluator clears the w of the diffuse colours on its only way out
## (FUN_00145378 tail), so a block holding them was read mid-evaluation.
static func _torn(f: Dictionary) -> bool:
	var ev := _b(f.eval)
	for ch in 3:
		for o in [0x6c, 0x7c, 0x8c, 0x9c]:
			if ev.decode_float(StageLights.BLOCK + StageLights.BLOCK_SIZE * ch + o) != 0.0:
				return true
	return false


## The camera moves at the end of a tick, after the evaluation: a read that caught it holds the next frame's camera angles
## (captures before the closing re-read of +0x5d0 in tools/light_capture.py).
static func _cam_ahead(a: Dictionary, b: Dictionary, c: Dictionary) -> bool:
	var ca := _b(a.ctx).slice(0x5d0, 0x5d8)
	var cb := _b(b.ctx).slice(0x5d0, 0x5d8)
	return ca != cb and cb == _b(c.ctx).slice(0x5d0, 0x5d8)


## A node of frame a's lists that frame b's lists no longer hold: an effect light that ended in b's tick. Frame b's evaluation
## still walked its node (light_attract7 step 1424: the blocks match with the node in, at any level, and not without it; the
## slot states can point at it too), whose light state then is not in the capture: the step is not checked.
static func _gone_after(a: Dictionary, b: Dictionary) -> bool:
	var in_b := {}
	for ch in b.lists:
		for it in b.lists[ch]:
			in_b[int(it.node)] = true
	for ch in a.lists:
		for it in a.lists[ch]:
			if not in_b.has(int(it.node)):
				return true
	return false


## A light table switch between frames a and b (FUN_00144a58, the next stage's loader): the pool's stage lights are other
## lights (their kind, priority or group changed; light_attract8 step 118), frame a's states are not b's inputs.
static func _table_switch(a: Dictionary, b: Dictionary) -> bool:
	for ad in a.lights:
		if not (b.lights as Dictionary).has(ad):
			continue
		var la := _b(a.lights[ad])
		var lb := _b(b.lights[ad])
		if la.size() < 0x5c or lb.size() < 0x5c or la.decode_u32(0x48) & 1 or lb.decode_u32(0x48) & 1:
			continue                                        # an effect light's memory taken by another one
		if la[0x35] != lb[0x35] or la[0x37] != lb[0x37] or la.decode_u32(0x58) != lb.decode_u32(0x58):
			return true
	return false


## The slot states (+0x174, read before the stamps +0x18d4) of frame `f` are not of the evaluation its stamps name: a slot
## whose step ramps (0 <= step < 1/24 under the same main: every smoothed evaluation moves it by (1/24 - step) / 100) moved
## by another count of evaluations than the stamps from frame `prev` (light_attract8 frame 1556: one step for two stamps,
## then two for one).
static func _ramp_off(prev: Dictionary, f: Dictionary) -> bool:
	if int(f.counter) != int(prev.counter) + 1:
		return false
	var ep := _b(prev.eval)
	var ef := _b(f.eval)
	const TOP := 0.041666664
	for ch in 3:
		var runs := ef.decode_s32(StageLights.STAMPS + 4 * ch) - ep.decode_s32(StageLights.STAMPS + 4 * ch)
		for s in 4:
			var o := StageLights.SLOT_STATE + 0x30 * ch + 0xc * s
			if ef.decode_u32(o) != ep.decode_u32(o):
				continue
			var s0 := ep.decode_float(o + 8)
			var s1 := ef.decode_float(o + 8)
			if s0 < 0.0 or s1 < 0.0 or s0 >= TOP or s1 >= TOP:
				continue
			var n := log((TOP - s0) / (TOP - s1)) / -log(0.99)
			if absf(n - float(runs)) > 0.3:
				return true
	return false


## Frame `f` caught a channel's evaluation half done: its stamp (written first, FUN_00145378) moved on from frame `prev`
## while the block's directions and colours (+0x00 .. +0x9f, written last) are still prev's bit for bit (light_attract7
## frames 1431 / 1588 / 1875: +0xa0 already holds the ambient's first write). Captures from before the closing re-read of the
## evaluator in tools/light_capture.py only.
static func _half_evaluated(prev: Dictionary, f: Dictionary) -> bool:
	if int(f.counter) != int(prev.counter) + 1:
		return false
	var ep := _b(prev.eval)
	var ef := _b(f.eval)
	for ch in 3:
		var st := StageLights.STAMPS + 4 * ch
		if ef.decode_s32(st) == ep.decode_s32(st):
			continue
		var o := StageLights.BLOCK + StageLights.BLOCK_SIZE * ch
		if ef.slice(o, o + 0xa0) == ep.slice(o, o + 0xa0):
			return true
	return false


## +0x700 holds the mean of the last channel whose point had more than one model: channel 2's unless it had one.
## Channel `ch`'s point of frame `f` when the read caught its sums (evaluator +0x600 + 0x10 ch) with the fighter's two draws in
## (the body's slot 1 and the weapon's slot 0x17, FUN_00115d70 -> FUN_00147cc0 [C PCSX2x6 probe, 2026-11-27]): (mean, 1), else
## w 0.  A read at the tick's end holds the shadow task's slot 3 too, added after the evaluation (FUN_001fbd18 [B03]): the
## captures with `body` (2026-12-24) give it to take off again.
static func _own_point(f: Dictionary, ch: int) -> Vector4:
	var v := StageLights.gv(_b(f.eval), StageLights.POINTS + 0x10 * ch)
	if v.w == 3.0 and f.has("body"):
		var s: Dictionary = f.body[ch - 1]
		var r: Array = s.rows[int(s.index)]
		v -= Vector4(r[0], r[1], r[2], 1.0)
	if v.w != 2.0:
		return Vector4.ZERO
	return Vector4(v.x / 2.0, v.y / 2.0, v.z / 2.0, 1.0)


static func _point_is_ch2(b: Dictionary) -> bool:
	var m := StageLights.gv(_b(b.eval), StageLights.CUR_POINT)
	var d1 := Vector2(m.x - float(b.p1[0]), m.z - float(b.p1[2])).length()
	var d2 := Vector2(m.x - float(b.p2[0]), m.z - float(b.p2[2])).length()
	return d2 <= d1


## A StageLights with the lights of frame `a`, the evaluator state of `a` and the inputs (points, factors, context) of `b`.
func _rig(a: Dictionary, b: Dictionary, addrs: Array, index: Dictionary) -> StageLights:
	var sl := StageLights.new()
	index = index.duplicate()                               # lights added for one frame stay out of the next
	var node_light := {}                                    # effect nodes are reused: the map comes from this step's lists
	for ad in addrs:
		sl.lights.append(_b(a.lights[ad]))
	var lists: Dictionary = b.lists
	var late := {}                                          # those stage lights: index -> address
	sl.set_meta("late", late)
	var in_a := {}                                          # the lights of frame a's lists by address (their bytes then)
	for ch in a.lists:
		for it in a.lists[ch]:
			in_a[int(it.light)] = it.light_bytes
	for ch in lists:
		for it in lists[ch]:
			var li: int = index.get(int(it.light), -1)
			# a stage light that came after the start (the next stage's, light_attract8): updated from frame a like the
			# others (a flickering one, whose random state is not captured, as frame b has it); effect lights (+0x48 bit 0)
			# are their tasks'
			if li < 0 and in_a.has(int(it.light)) and _b(in_a[int(it.light)]).decode_u32(0x48) & 1 == 0 \
					and _b(it.light_bytes).decode_u32(0x48) & 1 == 0:
				li = sl.lights.size()
				index[int(it.light)] = li
				var la := _b(in_a[int(it.light)])
				sl.lights.append(la)
				if la.decode_u32(0x18) != 0:
					var fl: Array = sl.get_meta("late_faders", [])
					fl.append([li, _b(it.light_bytes)])
					sl.set_meta("late_faders", fl)
				late[li] = int(it.light)
			# a task's light: as frame b has it (an ambient or a point light with +0x4a: EffectLights, ClipLights, AbyssLights and
			# the dark copies, tests/test_task_lights.gd; the stage's have 0 there, but for the loader's second A-SPEC light; one
			# already listed when the capture began sits among the stage lights' addresses, light_attract9 step 0)
			var lb := _b(it.light_bytes)
			if li < 0 or (li >= addrs.size() and not late.has(li)) or (lb.decode_u16(0x4a) != 0 and StageLights.kind_of(lb) != 1):
				if li < 0:
					li = sl.lights.size()
					index[int(it.light)] = li
					sl.lights.append(_b(it.light_bytes))
				var fx: Array = sl.get_meta("effect_lights", [])
				if not fx.any(func(e): return e[0] == li):
					fx.append([li, _b(it.light_bytes)])
					sl.set_meta("effect_lights", fx)
			var key := "%x" % int(it.node)
			var nb := _b(a.nodes[key]) if (a as Dictionary).has("nodes") and (a.nodes as Dictionary).has(key) else _b(it.node_bytes)
			node_light[int(it.node)] = li
			(sl.chans[int(ch)] as Array).append({light = li, prio = nb[7], flag2 = nb.decode_s16(2), w4 = 0, w8 = 0.0,
					wc = 0.0, w10 = 0.0, grp = nb.decode_s32(0x14), col = Vector4.ZERO, link = null})
	for ch in a.lists:                                      # a node gone since frame a: the slot states still point at it,
		for it in a.lists[ch]:                              # and the game reads its freed light (FUN_00145378, the old main)
			if not node_light.has(int(it.node)):
				node_light[int(it.node)] = sl.lights.size()
				sl.lights.append(_b(it.light_bytes))
	# the list +0x40 the update walks is not captured; its order matters only for a kind-10 light, which copies its kind-9
	# partner: the game updates the partner first (kind 10's +0x44 equals kind 9's of the same frame), as the address order
	# does (the loader takes the kind 9 from the pool first); the links +0x70 become light index + 1
	for i in sl.lights.size():
		var l := sl.lights[i]
		if l.size() < StageLights.LIGHT_SIZE:
			continue
		if StageLights.kind_of(l) in [9, 10]:
			l.encode_u32(0x70, int(index.get(l.decode_u32(0x70), -1)) + 1)
		if l.decode_u16(0x8) != 0:
			sl.order.append(i)
	var ea := _b(a.eval)
	var ev := _b(b.eval)
	# the state the evaluation carries from frame to frame comes from frame a
	for r in [[0x160, 0x10], [0x174, 0x300], [0x710, 0x100], [0x810, 0x100], [0x910, 0xc00], [0x1510, 0x100], [0x1650, 0x40],
			[0x1690, 0x200], [0x18d4, 0x40]]:
		for o in range(r[0], r[0] + r[1]):
			ev[o] = ea[o]
	for ch in 16:                                           # node pointers -> light index + 1
		for s in 4:
			var o := StageLights.SLOT_STATE + 0x30 * ch + 0xc * s
			ev.encode_s32(o, int(node_light.get(ev.decode_u32(o), -1)) + 1)
		var d := StageLights.DOM + 0x20 * ch
		ev.encode_s32(d, int(node_light.get(ev.decode_u32(d), -1)) + 1)
	sl.ev = ev
	# the channel points the frame accumulated are cleared after it; +0x700 keeps the mean of the last channel evaluated
	# (channel 2: exact), channel 1 takes fighter 1's root moved by the offset of that mean from fighter 2's root [L]
	# frame b's sums +0x600 may hold the draws that came after its evaluation (the read races sc3_frame's reset): cleared first
	for o in range(StageLights.POINTS, StageLights.POINTS + 0x10 * 16):
		ev[o] = 0
	var mean := StageLights.gv(ev, StageLights.CUR_POINT)
	var own1 := _own_point(b, 1)
	if own1.w > 0.0:                                        # frame b was read before the reset: channel 1's own two draws
		sl.add_point(1, Vector3(own1.x, own1.y, own1.z))
	else:
		var off := Vector3(mean.x - float(b.p2[0]), mean.y - float(b.p2[1]), mean.z - float(b.p2[2]))
		sl.add_point(1, Vector3(b.p1[0], b.p1[1], b.p1[2]) + off)
	sl.add_point(2, Vector3(mean.x, mean.y, mean.z))
	for c in [1, 2]:                                        # the fighters' draws mark them; sc3_frame clears +0x154 after them
		sl.mark_view(c)
	sl.frame = ev.decode_s32(StageLights.STAMPS + 4) + 1
	var ctx := _b(b.ctx)
	sl.view = _b(b.view).to_float32_array()
	sl.cam_pos = StageLights.gv(ctx, 0x480)
	var g := _b(b.globals)
	sl.view_dir = StageLights.gv(g, 0x20)
	sl.sun = StageLights.gv(_b(b.sun), 0)
	if b.has("scene"):                                      # *(ctx+0x414) = M^-1, *(ctx+0x418) = M (FUN_00162cc8)
		var m := _b(b.scene).to_float32_array()
		sl.scene_rot = m.slice(0, 16)
		sl.scene_inv = m.slice(16, 32)
	elif ctx.decode_u32(0x414) != 0:                        # older captures: slot 2's slow yaw
		sl.scene_rot = _roty(-StageLights.gf(ev, 0x5f4))
		sl.scene_inv = _roty(StageLights.gf(ev, 0x5f4))     # ctx+0x418 = the inverse rotation [C capture: spots follow it]
	sl.cam_pitch = StageLights.gf(ctx, 0x5d0)               # the camera's pitch and yaw (FUN_00143160 reads them)
	sl.cam_yaw = StageLights.gf(ctx, 0x5d4)
	return sl
