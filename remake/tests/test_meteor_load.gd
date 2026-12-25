extends SceneTree
## The meteor's light task MeteoSun across the light table switches of a bout's battle load (StageLights.meteo_*,
## docs/formats/stage-geometry.md 3.3 "Meteor strike", docs/03 2.4.1 "The battle load").  The game's MeteoSun holds two light
## objects of the light pool (FUN_0022b690); FUN_0016ac80 keeps a held one while it is on the list and of kind 9 (FUN_0016ac50),
## without both it ends its child tasks (the AMBIENT copies), not itself (FUN_00129118(task, 0)), and a copy whose light a
## list reset took off links it again in its next update (FUN_0016a978).  The stage's table loaded again refills the pool in its
## own order, so the same lights come back at the slots.  In a bout the meteor and MeteoSun are made at the stage load's case 3
## (sc3_stage_load_task, the loading task's word 2), right before the stage's light table, so they never see the VS set-up's.
## Regression: every flow bout on 0324 printed "Out of bounds get index 16 / 14 (on base: Array[PackedByteArray])" from
## StageLights.linked: the port's MeteoSun ran from the bout's start, its slots indices of the stage's table, through the VS
## table (13 lights); a lost light ended the task, and the copies' indices went stale at every table switch.  The release build
## died of it (SIGSEGV, EXC_BAD_ACCESS at 0x18) in the demonstration reel's Abyss piece on 0324 (`_reel_meteor`).
##
##   godot --headless --path remake --script res://tests/test_meteor_load.gd
## The flow checks need the viewer assets (`make import`: stage_0324.glb, fighter_0008.glb, motions_0608.glb; stage_0592.glb
## for LgtLight; the reel's: `make import`, EnbuDemo.files of Abyss and Olcadan) and are skipped without them; SC3_METEOR_CAPTURE=<absolute path of work/captures/light_meteor0324.json> adds the
## slots and copies on 0324's table against the game's (`_capture_slots`).

const FRAMES := 24                       # the unit runs' frames ...
const RELOAD_AT := 9                     # ... and the one the stage's table is loaded again at
const LOAD_FRAMES := 400                 # at most this many frames to the load's end
const AFTER := 30                        # frames run after the load
const METEO_FIELDS := [0xa0, 0xa4, 0xa8, 0xac, 0x50, 0x54]   # what FUN_0016af88 writes on a held light
const ABYSS := 0x26                      # the demonstration reel's Abyss piece (on 0324) ...
const OLCADAN := 0x25                    # ... and the piece before it (`GameFlow.reel_step` Left from Abyss)
const PIECE_FRAMES := 60                 # frames a reel piece runs past its load

var failures := 0


func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _run() -> void:
	_reload_keeps()
	_lost_light()
	var cap := OS.get_environment("SC3_METEOR_CAPTURE")
	if cap != "" and FileAccess.file_exists("res://assets/stage_0324.glb"):
		_capture_slots(cap)
	if not FileAccess.file_exists("res://assets/fighter_0008.glb") or not FileAccess.file_exists("res://assets/motions_0608.glb"):
		print("meteor load flow checks skipped (run make import)")
	else:
		if FileAccess.file_exists("res://assets/stage_0324.glb"):
			await _flow_meteor()
		if FileAccess.file_exists("res://assets/stage_0592.glb"):
			await _flow_lightning()
	await _reel_meteor()
	BoutHarness.dispose_all()
	BoutViewer.next_bout = null
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


## A light table of records (mask, kind) with HSV (0.5, 1, 1), weight 1.
static func _table(records: Array) -> PackedByteArray:
	var t := PackedByteArray()
	t.resize(0x50 + records.size() * 0xb0)
	t[0] = records.size()
	t[1] = 2
	for i in records.size():
		var o := 0x50 + 0xb0 * i
		t.encode_u32(o + 0x20, records[i][0])
		t[o + 0x24] = records[i][1]
		t.encode_float(o + 0x10, 0.5 + 0.25 * i)
		t.encode_float(o + 0x14, 1.0)
		t.encode_float(o + 0x18, 0.5)
		t.encode_float(o + 0x1c, 1.0)
		t.encode_float(o + 0x84, 1.0)
		t.encode_float(o + 0x88, 1.0)
	return t


## The stage-like table: an AMBIENT and a view light (kind 9 with its kind-10 partner) for the background and the fighters.
static func _stage_table() -> PackedByteArray:
	return _table([[StageLights.BG_MASK, 5], [StageLights.BG_MASK, 9], [StageLights.FIGHTER_MASK, 5],
			[StageLights.FIGHTER_MASK, 9]])


## The meteor on its approach at frame `f` (the blend moves every frame; no flash, no random draw).
static func _meteor(f: int) -> Dictionary:
	return {points = StageFx.METEOR_POINTS, t6c = 285.0 / 360.0, t70 = 250.0 / 360.0, t74 = 215.0 / 360.0, r7c = 0.0,
			r84 = 0.0, state = 0, flash = 0.0, level = 1.0, target = 1.0, heading = 0.78 - 0.005 * f, elev = 0.03}


static func _lights(table: PackedByteArray) -> StageLights:
	var sl := StageLights.new()
	sl.rng.seed_all(7)
	sl.load_table(table)
	sl.meteo_create(_meteor(0))
	return sl


## The lights on channel `c`'s list.
static func _on_channel(sl: StageLights, c: int) -> Array:
	return (sl.chans[c] as Array).map(func(nd: Dictionary) -> int: return nd.light)


## The load's end: the stage's table loaded again in the middle of a run gives the run without it.  MeteoSun keeps its slots (the
## same table's lights at the same places), the copies are back on their channels and every light MeteoSun writes, the copies'
## values too, equal the uninterrupted run's.
func _reload_keeps() -> void:
	var t := _stage_table()
	var a := _lights(t)
	var b := _lights(t)
	var slots := []
	for f in FRAMES:
		if f == RELOAD_AT:
			slots = (b.meteo.slots as Array).duplicate()
			b.load_table(t)
		for sl in [a, b]:
			sl.meteo_step(_meteor(f))
			sl.step()
	check(not b.meteo.is_empty() and b.meteo.slots == slots and b.meteo.slots == a.meteo.slots and int(slots[0]) >= 0
			and int(slots[1]) >= 0, "the reload keeps MeteoSun's slots (%s / %s)" % [b.meteo.slots, a.meteo.slots])
	var cb: Array = b.meteo.copies
	check(cb.size() == 2 and (a.meteo.copies as Array).size() == 2, "both runs keep their two copies")
	if cb.size() < 2:
		return
	for k in 2:
		var cp: StageLights.Copy = cb[k]
		var ca: StageLights.Copy = a.meteo.copies[k]
		check(cp.gen == b.generation and b.lights[cp.li] == cp.obj and b.linked(cp.li, cp.mask), "copy %d back on its channels" % k)
		check(cp.obj == ca.obj, "copy %d equals the uninterrupted run's (%f / %f)" % [k, StageLights.gf(cp.obj, 0xa8),
				StageLights.gf(ca.obj, 0xa8)])
		for c in StageLights.CHANNELS:
			if cp.mask & (1 << c):
				check(_on_channel(b, c).count(cp.li) == 1, "copy %d once on channel %d" % [k, c])
	for k in 2:
		var li: int = slots[k]
		var off := 0
		for o in METEO_FIELDS:
			off += int(StageLights.gf(b.lights[li], o) != StageLights.gf(a.lights[li], o))
		check(off == 0, "slot %d's light as without the reload (%d fields off)" % [k, off])


## A table without the fighters' view light (the VS set-up's kind of table): FUN_0016ac50 drops a slot whose pool object is now no
## kind-9 light on the list (the indices follow the allocation: last record first, a kind-9 record's kind-10 partner and itself,
## the defaults after; here the background's slot lands on an A-SPEC default, the fighters' on an AMBIENT), the task stays and
## ends its children, their lights off every channel, and the next frame finds the background's view light again and runs it
## alone; the stage's table again: both found, the copies made anew.
func _lost_light() -> void:
	var t := _stage_table()
	var sl := _lights(t)
	for f in 3:
		sl.meteo_step(_meteor(f))
		sl.step()
	var bg_held: int = sl.meteo.slots[0]
	sl.load_table(_table([[StageLights.BG_MASK, 9], [StageLights.BG_MASK, 5], [StageLights.BG_MASK, 5]]))
	sl.meteo_step(_meteor(3))
	check(not sl.meteo.is_empty(), "regression: the task lives on without a light (it ended)")
	if sl.meteo.is_empty():
		return
	check(int(sl.meteo.slots[1]) == -1, "the fighters' slot dropped (%d)" % int(sl.meteo.slots[1]))
	check((sl.meteo.copies as Array).is_empty(), "the children ended")
	var copies := 0
	for li in sl.lights.size():
		var l := sl.lights[li]
		copies += int(l.decode_u16(0x4a) == 1 and StageLights.kind_of(l) == 5 and l[0xd] == 1 and sl.linked(li, 0xffff))
	check(copies == 0, "no copy on a channel (%d)" % copies)
	check(int(sl.meteo.slots[0]) == -1, "the background's slot dropped too (%d, was %d)" % [int(sl.meteo.slots[0]), bg_held])
	sl.meteo_step(_meteor(4))
	var held: int = sl.meteo.slots[0]
	check(held >= 0 and StageLights.kind_of(sl.lights[held]) == 9 and sl.linked(held, StageLights.BG_MASK),
			"the next frame finds the background's view light (%d)" % held)
	check(held < 0 or StageLights.gf(sl.lights[held], 0x50) != 0.0, "the held light runs alone")
	check(int(sl.meteo.slots[1]) == -1 and (sl.meteo.copies as Array).is_empty(), "no view light on channel 1: none found")
	sl.load_table(t)
	sl.meteo_step(_meteor(5))
	sl.meteo_step(_meteor(6))
	check(int(sl.meteo.slots[0]) >= 0 and int(sl.meteo.slots[1]) >= 0, "the stage's table: both found (%s)" % [sl.meteo.slots])
	check((sl.meteo.copies as Array).size() == 2, "the copies made anew (%d)" % (sl.meteo.copies as Array).size())
	for cp: StageLights.Copy in sl.meteo.copies:
		check(sl.linked(cp.li, cp.mask), "a new copy on its channels")


## SC3_METEOR_CAPTURE=<absolute path of work/captures/light_meteor0324.json> (+ the viewer's stage_0324.glb): MeteoSun on 0324's own
## light table holds what the game's holds in the capture's first frame (mid-bout; its slots filled at the stage load and kept
## since [C code]): two kind-9 lights with the channel bits of the game's slot objects (+0x54 / +0x58), the colours and angles
## the game's blocks saved (P[0x10..0x13], P[0], P[1]), and two copies whose tasks' masks (+0x54) and lights (+0x70: channel bits,
## hue, saturation) are the game's; the same after the table is loaded again (the load's end).
func _capture_slots(path: String) -> void:
	var cap: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var ex := BoutHarness.glb_extras("res://assets/stage_0324.glb")
	check(ex.has("sc3_lights"), "stage_0324.glb carries extras.sc3_lights")
	if not ex.has("sc3_lights"):
		return
	var t := Marshalls.base64_to_raw(ex.sc3_lights.table)
	var f0: Dictionary = cap.frames[0]
	var sun := PackedByteArray()
	var game_copies := {}                                   # the copy task's mask -> its light object (task + 0x70)
	for a: String in cap.tasks:
		var tb := Marshalls.base64_to_raw(f0.tasks[a])
		if cap.tasks[a] == "4b2430":
			sun = tb
		elif cap.tasks[a] == "4b2460":
			game_copies[tb.decode_u32(0x54)] = Marshalls.base64_to_raw(f0.lights["%x" % (a.hex_to_int() + 0x70)])
	check(not sun.is_empty() and game_copies.size() == 2, "the capture holds MeteoSun and its two copies")
	if sun.is_empty():
		return
	var sl := _lights(t)
	for run in 2:
		var when := "after the reload" if run else "on the stage's table"
		if run:
			sl.load_table(t)
		sl.meteo_step(_meteor(0))
		sl.step()
		for k in 2:
			var li: int = sl.meteo.slots[k]
			var gl := Marshalls.base64_to_raw(f0.lights["%x" % sun.decode_u32(0x54 + 4 * k)])
			check(li >= 0 and StageLights.kind_of(sl.lights[li]) == 9 and gl[0x35] == 9
					and sl.lights[li].decode_u16(0x8) == gl.decode_u16(0x8),
					"slot %d %s: a kind-9 light on the game's channels (0x%x / 0x%x)" % [k, when,
					sl.lights[li].decode_u16(0x8) if li >= 0 else -1, gl.decode_u16(0x8)])
			var bp: PackedFloat32Array = sl.meteo.blocks[k]
			for i in [0x10, 0x11, 0x12, 0x13, 0, 1]:
				var want := sun.decode_float(0x70 + 0x60 * k + 4 * i)
				check(absf(bp[i] - want) < 1e-6, "slot %d %s: saved P[0x%x] %f, the game's %f" % [k, when, i, bp[i], want])
		var cps: Array = sl.meteo.copies
		check(cps.size() == 2, "two copies %s (%d)" % [when, cps.size()])
		for cp: StageLights.Copy in cps:
			var gl: PackedByteArray = game_copies.get(cp.mask, PackedByteArray())
			check(not gl.is_empty(), "a copy of mask 0x%x as in the game" % cp.mask)
			if gl.is_empty():
				continue
			check(cp.obj.decode_u16(0x8) == gl.decode_u16(0x8) and cp.obj[0x35] == gl[0x35] and cp.obj[0xd] == gl[0xd],
					"copy 0x%x %s: the game's channel bits, kind and dark flag" % [cp.mask, when])
			for o in [0xa0, 0xa4, 0xac]:
				check(absf(StageLights.gf(cp.obj, o) - gl.decode_float(o)) < 1e-6, "copy 0x%x %s: +0x%x %f, the game's %f" % [
						cp.mask, when, o, StageLights.gf(cp.obj, o), gl.decode_float(o)])
	print("meteor capture: slots %s on 0324's table, the game's 0x%x / 0x%x, copies %d" % [sl.meteo.slots, sun.decode_u32(0x54),
			sun.decode_u32(0x58), (sl.meteo.copies as Array).size()])


func _viewer(stage: String) -> BoutViewer:
	BoutViewer.next_bout = BoutHarness.flow_bout(stage, GameFlow.MODE_ATTRACT, 1, [false, false])
	var w: BoutViewer = load("res://viewer/viewer.gd").new()
	root.add_child(w)
	w.set_process(false)
	return w


## One frame of the viewer as its _process runs it: the VM's tick (the load's step, _loading_frame), the stage, the lights.
static func _frame(w: BoutViewer) -> void:
	w._vm_tick()
	w._stage_frame(BoutViewer.FRAME)
	w._light_frame()


## An attract bout on 0324 through its battle load: no MeteoSun before the stage load (the VS set-up's table in between), MeteoSun
## on the stage's table from it (the first kind-9 light of channels 0 and 1), the same slots after the load's end, which loads
## the table again, the copies back on their channels.  While the stage is hidden (to BattleLoad.stage_shown, step 171; the port's
## draw from the tick after) the meteor stands and the copies wait off the lists [C code, B03 0x16b710 / 0x16a978; C capture `load_tasks0324.json`].
## Regression: both ran from the stage load on, the ambient darkened by the copies six frames early.
func _flow_meteor() -> void:
	var w := _viewer("res://assets/stage_0324.glb")
	var r := w.bout.round
	check(r.loading() and w.stage_fx.waiting and w.lights.meteo.is_empty(), "the bout starts with its load, no MeteoSun")
	var n := 0
	var vs_seen := false
	var early := 0
	while not r.load.stage_in() and n < LOAD_FRAMES:
		_frame(w)
		n += 1
		vs_seen = vs_seen or w.loading.vs_posed
		early += int(not w.lights.meteo.is_empty())
	check(vs_seen and early == 0, "the VS set-up's table with no MeteoSun (%d frames with one)" % early)
	_frame(w)                                               # the stage's first tick, the one after the load's (BoutViewer.stage_due)
	n += 1
	check(r.loading() and r.load.stage_in() and not w.stage_fx.waiting, "the stage load during the battle load (frame %d)" % n)
	var gen := w.lights.generation
	_frame(w)
	n += 1
	var slots: Array = (w.lights.meteo.get("slots", [-1, -1]) as Array).duplicate()
	var want := []
	for mask in [StageLights.BG_MASK, 0x80000002]:          # the first kind-9 light of each mask's first channel
		var ch := 0 if mask == StageLights.BG_MASK else 1
		var first := -1
		for li in _on_channel(w.lights, ch):
			if StageLights.kind_of(w.lights.lights[li]) == 9:
				first = li
				break
		want.append(first)
	check(not w.lights.meteo.is_empty() and slots == want and int(want[0]) >= 0 and int(want[1]) >= 0,
			"MeteoSun on the stage's table: %s (its first view lights %s)" % [slots, want])
	check(w.lights.lights.size() == 17, "the stage's 17 lights alone, hidden (%d)" % w.lights.lights.size())
	var m: Dictionary = w.stage_fx.meteors[0]
	var at := [m.pos, m.prev, m.heading, m.elev, m.level, m.flash]
	var moved := 0
	var linked := 0
	while w.stream_waiting and n < LOAD_FRAMES:
		linked += w.lights.meteo.copies.filter(func(cp: StageLights.Copy) -> bool: return cp.li >= 0).size()
		linked += int(w.lights.meteo.copies.size() != 2)
		moved += int(at != [m.pos, m.prev, m.heading, m.elev, m.level, m.flash])
		_frame(w)
		n += 1
	check(not r.loading(), "the stage's first draw in the load's last tick")
	check(moved == 0, "the meteor stands while the stage is hidden (%d frames)" % moved)
	check(linked == 0, "MeteoSun's two copies off the lists while hidden (%d)" % linked)
	check(w.lights.lights.size() == 17 + 2 and at != [m.pos, m.prev, m.heading, m.elev, m.level, m.flash],
			"the stage shown: the two copies linked (%d lights), the meteor moves" % w.lights.lights.size())
	while r.loading() and n < LOAD_FRAMES:
		_frame(w)
		n += 1
	check(not r.loading(), "the load ends (frame %d)" % n)
	for i in AFTER:
		_frame(w)
	check(w.lights.generation > gen, "the load's end loaded the stage's table again")
	check(not w.lights.meteo.is_empty() and w.lights.meteo.slots == slots, "the slots kept after the load (%s, %s)" % [
			w.lights.meteo.get("slots"), slots])
	var cps: Array = w.lights.meteo.get("copies", [])
	check(cps.size() == 2, "two copies after the load (%d)" % cps.size())
	for cp: StageLights.Copy in cps:
		check(cp.gen == w.lights.generation and w.lights.linked(cp.li, cp.mask), "a copy back on its channels after the load")
	check(await BoutHarness.drain_sounds(self, w), "the bout's sounds let go")
	w.queue_free()
	await process_frame


## The lightning's LgtLight (0592) is made with the stage's node records as well: none on the VS set-up's table, made at the stage
## load, and the load's end does not make it again (its level runs on).
func _flow_lightning() -> void:
	var w := _viewer("res://assets/stage_0592.glb")
	var r := w.bout.round
	check(not w.stage_fx.lightning.is_empty() and w.lights.lgt.is_empty(), "0592's lightning, no LgtLight before the stage load")
	var n := 0
	var early := 0
	while not r.load.stage_in() and n < LOAD_FRAMES:
		_frame(w)
		n += 1
		early += int(not w.lights.lgt.is_empty())
	check(early == 0, "no LgtLight on the VS set-up's table (%d frames)" % early)
	_frame(w)
	check(not w.lights.lgt.is_empty(), "LgtLight made at the stage load")
	var level := float(w.lights.lgt.get("level", 0.0))
	while r.loading() and n < LOAD_FRAMES:
		_frame(w)
		n += 1
	_frame(w)
	check(float(w.lights.lgt.get("level", 0.0)) > level, "the load's end keeps LgtLight: its level runs on (%f after %f)" % [
			float(w.lights.lgt.get("level", 0.0)), level])
	check(await BoutHarness.drain_sounds(self, w), "the bout's sounds let go")
	w.queue_free()
	await process_frame


## A piece of the demonstration reel as game/arcade.gd's `bout_picked` makes it (the console's demonstration, game mode 10).
func _demo_piece(id: int) -> BoutViewer:
	var fs := EnbuDemo.files(id)
	BoutViewer.next_bout = BoutHarness.demo_bout(fs, id)
	var w: BoutViewer = load("res://viewer/viewer.gd").new()
	root.add_child(w)
	w.set_process(false)
	return w


## The demonstration reel (`--demo-reel`, Left / Right `GameFlow.reel_step`): Abyss's demonstration on 0324 as a fresh BoutViewer
## after another piece (Olcadan's).  Its short load's VS set-up puts the VS table on the list (fewer lights than the stage's), the
## stage load after it the stage's table with MeteoSun, and the load's end the stage's table again, in the tick the copies' lights
## come, past the VS table's: the copies on their channels at every frame from then on, the slots kept.  Regression: the release build
## died there (exit 139, EXC_BAD_ACCESS at 0x18) where the debug build printed "Out of bounds get index 17" from
## StageLights.meteo_step's link: the copies kept their light indices (17, 18) across the load's table loads.
func _reel_meteor() -> void:
	var abyss := EnbuDemo.files(ABYSS)
	if abyss.is_empty() or EnbuDemo.files(OLCADAN).is_empty() or abyss.stage != "res://assets/stage_0324.glb":
		print("reel check skipped (Abyss's and Olcadan's demonstrations, Abyss on stage_0324.glb: make import)")
		return
	var a := _demo_piece(OLCADAN)
	var k := 0
	while a.bout.round.loading() and k < LOAD_FRAMES:
		_frame(a)
		k += 1
	for i in PIECE_FRAMES:
		_frame(a)
	check(not a.bout.round.loading(), "Olcadan's piece past its load (frame %d, phase 0x%x)" % [k, a.bout.round.phase()])
	check(await BoutHarness.drain_sounds(self, a), "Olcadan's piece's sounds let go")
	a.queue_free()
	await process_frame
	var w := _demo_piece(ABYSS)
	var r := w.bout.round
	check(r.loading() and w.stage_fx.waiting and w.lights.meteo.is_empty(), "Abyss's piece starts with its load, no MeteoSun")
	var vs_lights := -1
	var early := 0
	var gen := -1
	var slots := []
	var past := 0
	var off := 0
	var after := 0
	var n := 0
	while after < PIECE_FRAMES and n < LOAD_FRAMES + PIECE_FRAMES:
		_frame(w)
		n += 1
		var meteo := w.lights.meteo
		if w.loading.vs_posed and vs_lights < 0:
			vs_lights = w.lights.lights.size() - (w.side_lights[0] as AbyssLights).shades.size()   # the table's own
		if r.load != null and not r.load.stage_in():       # the load ends with the round's BattleLoad gone
			early += int(not meteo.is_empty())
			continue
		if slots.is_empty() and not meteo.is_empty():
			slots = (meteo.slots as Array).duplicate()
			gen = w.lights.generation
		past = maxi(past, meteo.get("copies", []).filter(func(cp: StageLights.Copy) -> bool: return cp.li >= vs_lights).size())
		if r.loading():
			continue
		after += 1
		check(not meteo.is_empty() and meteo.slots == slots, "frame %d: the slots kept (%s, %s)" % [n, meteo.get("slots"), slots])
		for cp: StageLights.Copy in meteo.get("copies", []):
			off += int(cp.gen != w.lights.generation or cp.li >= w.lights.lights.size() or w.lights.lights[cp.li] != cp.obj
					or not w.lights.linked(cp.li, cp.mask))
	check(vs_lights > 0 and vs_lights < 17 and early == 0, "the VS table (%d lights) with no MeteoSun (%d frames with one)" % [
			vs_lights, early])
	check(past == 2, "MeteoSun's two copies past the VS table's lights (%d)" % past)
	check(after == PIECE_FRAMES and w.lights.generation > gen, "the load's end loaded the stage's table again (frame %d)" % n)
	check(off == 0 and (w.lights.meteo.get("copies", []) as Array).size() == 2, "the copies on their channels after the load (%d off)" % off)
	check(await BoutHarness.drain_sounds(self, w), "Abyss's piece's sounds let go")
	w.queue_free()
	await process_frame
