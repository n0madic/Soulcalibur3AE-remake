class_name BoutHarness
extends RefCounted
## What the bout tests share (tests/test_bout.gd, test_content.gd): two fighters of the viewer assets in one Bout, one tick of it,
## the stage's collision table, and a captured fighter object (test_motion_vm.gd, test_fighter_pose.gd, test_ai_brain.gd).  A bout
## is the array [Bout, FighterRig 1, FighterRig 2].

const ASSETS := "res://assets/"
const LOOK_STATE := 0x1d90                # pose object +0xc10 .. +0xc23: the look's counters and eased angles (FighterPose.look_state)

var holder: Node3D                       # the node the fighters' models hang from (in the scene tree, for their transforms)

static var _made: Array = []              # the bouts new_bout made, until dispose_all


## A fresh Bout (over `machine` when given) that a check may drop as it likes: dispose_all frees it with the others at the end.
## Regression: the checks dropped their bouts, which never free on their own (Bout.dispose), and every run leaked them at exit.
static func new_bout(machine: MotionVM = null) -> Bout:
	var b := Bout.new(machine)
	_made.append(b)
	return b


## A flow's bout as the viewer gets it (BoutViewer.next_bout): Mitsurugi (fighter_0008, motions_0608) on stage `stage` in game mode
## `mode` and battle kind `kind`, the keys driving the sides `humans`; the way back LegendFlow.SCENE (no flow runs in the tests).
static func flow_bout(stage: String, mode: int, kind: int, humans: Array) -> BoutSetup:
	var b := BoutSetup.files(stage, ASSETS + "fighter_0008.glb", ASSETS + "motions_0608.glb")
	b.flow = LegendFlow.SCENE
	b.mode = mode
	b.battle_kind = kind
	b.humans = humans
	return b


## The console's demonstration of fighter `id` on its files `fs` (EnbuDemo.files), as the arcade's flow hands it over (game mode 10,
## its battle kind, no side the keys drive) when `flow` names the way back, else as `--demo` runs it.
static func demo_bout(fs: Dictionary, id: int, flow := LegendFlow.SCENE) -> BoutSetup:
	var b := BoutSetup.files(fs.stage, fs.fighter, fs.motions, fs.weapon)
	b.demo = id
	if flow != "":
		b.flow = flow
		b.mode = EnbuDemo.MODE
		b.battle_kind = EnbuDemo.KIND
		b.humans = [false, false]
	return b


## The names of the weapon parts under a weight word of their file (WeaponAttach.WORD: the console's severed tails) that the fighter
## scene `node` draws.
static func word_parts(node: Node3D) -> Array:
	return node.find_children("*", "MeshInstance3D", true, false).filter(func(mi: MeshInstance3D) -> bool:
		return mi.has_meta(WeaponAttach.WORD) and mi.is_visible_in_tree()).map(func(mi: MeshInstance3D) -> String: return mi.name)


## Every bout new_bout made drops its cycles (Bout.dispose): the run ends without leaked objects.
static func dispose_all() -> void:
	for b in _made:
		(b as Bout).dispose()
	_made.clear()


## Every sound player under `node` stopped (the stage's loop voices, the BGM and any sound still on): a playback running at the
## quit leaked its AudioStreamPlaybackWAV and the stream.
## The voices waiting for their delay go too (VoiceRoom.silence): one keyed on after the stop and leaked the same way.
static func stop_sounds(node: Node) -> void:
	for room: VoiceRoom in node.find_children("*", "VoiceRoom", true, false):
		room.silence()
	for pl in sound_players(node):
		pl.stop()


## The sound players under `node`: the voices' (VoiceRoom), the music's.
static func sound_players(node: Node) -> Array[Node]:
	return node.find_children("*", "AudioStreamPlayer2D", true, false) + node.find_children("*", "AudioStreamPlayer", true, false)


## The longest drain_sounds waits for the audio server (ms).
const DRAIN_MS := 2000


## stop_sounds, then the frames until the audio server has let every stopped playback go (true; false after DRAIN_MS): it
## drops one only after its mix thread's next step and the main loop's next update, so a quit in the same frame as the stop
## (or as the players' free) left an AudioStreamPlaybackWAV and its AudioStreamWAV alive at the exit now and then.  Two physics
## frames first: an AudioStreamPlayer2D hands a play() to the server in its next physics step and, stopped before it, keeps
## that playback (`setplayback`, Godot 4.7.2 audio_stream_player_2d.cpp: stop() does not drop it) until it plays again or is
## freed.
## No node under `node` processes from here on (it is to be freed, or the test quits): an arcade or a viewer that ran on keyed
## new sounds on after the stop, now and then.
static func drain_sounds(tree: SceneTree, node: Node) -> bool:
	for n in [node] + node.find_children("*", "", true, false):
		n.set_process(false)
	for k in 2:
		await tree.physics_frame
	var held := playbacks(node)
	stop_sounds(node)
	return await released(tree, held)


## Weak references to the playbacks of every sound player under `node` (no strong one kept here).  Taken before the code under
## test stops or frees its players (a stopped player no longer hands its playback out), then waited on by released.
static func playbacks(node: Node) -> Array[WeakRef]:
	var held: Array[WeakRef] = []
	for pl in sound_players(node):
		if pl.has_stream_playback():
			held.append(weakref(pl.get_stream_playback()))
	return held


## The frames until the audio server has let every playback of `held` go (true; false after DRAIN_MS); see drain_sounds.
static func released(tree: SceneTree, held: Array[WeakRef]) -> bool:
	var since := Time.get_ticks_msec()
	while held.any(func(r: WeakRef) -> bool: return r.get_ref() != null):
		if Time.get_ticks_msec() - since >= DRAIN_MS:
			return false
		await tree.process_frame
	return true


func _init(parent: Node3D) -> void:
	holder = parent


## A bout of `a` (P1, at -d/2 facing +x) against `b` (P2, at +d/2 facing -x); a = [fighter glb, motions glb] under ASSETS, optionally
## + a third item: the weapon glb (default: the costume's).
func bout(a: Array, b: Array, d: float) -> Array:
	return bout_at(a, b, Vector3(-d / 2, 0, 0), TAU * 0.25, Vector3(d / 2, 0, 0), TAU * 0.75)


## The same with each side's position and yaw (radians about +y).
func bout_at(a: Array, b: Array, pos1: Vector3, yaw1: float, pos2: Vector3, yaw2: float) -> Array:
	var bt := Bout.new()
	var r1 := FighterRig.new(ASSETS + a[0], ASSETS + a[1], holder, false, ASSETS + a[2] if a.size() > 2 else "")
	var r2 := FighterRig.new(ASSETS + b[0], ASSETS + b[1], holder, false, ASSETS + b[2] if b.size() > 2 else "")
	r1.join(bt, pos1, yaw1)
	r2.join(bt, pos2, yaw2)
	r1.set_opponent(r2)
	r2.set_opponent(r1)
	return [bt, r1, r2]


## One tick of the bout with the pads of P1 / P2.
static func tick(t: Array, p1: int, p2: int) -> void:
	var bt: Bout = t[0]
	bt.step(PackedInt32Array([p1, p2]), [t[1].pose, t[2].pose])
	bt.world_step()
	for k in 2:
		(t[1 + k] as FighterRig).apply_world_slots(bt.world)


## The bout is done: its models go and the Bout drops its cycles (Bout.dispose; without it every bout of a run stayed in memory
## with its clips, thousands of objects leaked at exit).
static func free_bout(t: Array) -> void:
	for k in 2:
		(t[1 + k] as FighterRig).node.queue_free()
	(t[0] as Bout).dispose()


## A captured fighter block (tools/motion_capture.py: its `fighter_ranges` back to back) as the fighter object: each range at its
## offset, zeros between, placed in address order.  Regression: an --ai capture appends +0x3de0 .. +0x3df0 after the matrix
## arrays, and the replays that took the ranges as ascending cut the object back to +0x3de0 and zeroed everything above it.
static func capture_fighter(blob: PackedByteArray, ranges: Array) -> PackedByteArray:
	var parts := []
	var pos := 0
	for r in ranges:
		parts.append([int(r[0]), int(r[1]), pos])
		pos += int(r[1]) - int(r[0])
	parts.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
	var region := PackedByteArray()
	for p in parts:
		region.resize(p[0])
		region.append_array(blob.slice(p[2], p[2] + p[1] - p[0]))
	region.resize(MotionVM.FIGHTER_SIZE)
	return region


## A captured frame's memory: the two fighters, the globals and the joint springs (add_joints) at their game addresses.
static func frame_mem(cap: Dictionary, fr: Dictionary) -> EeMem:
	var m := EeMem.new()
	for k in 2:
		var blob := Marshalls.base64_to_raw(fr["p%d" % (k + 1)]).decompress_dynamic(-1, FileAccess.COMPRESSION_DEFLATE)
		m.add(int(cap.fighters[k]), capture_fighter(blob, cap.fighter_ranges))
	add_globals(m, cap, fr)
	add_joints(m, cap, fr)
	return m


## A captured frame's global ranges at their (data-shifted) game addresses.
static func add_globals(m: EeMem, cap: Dictionary, fr: Dictionary) -> void:
	var g := Marshalls.base64_to_raw(fr.g).decompress_dynamic(-1, FileAccess.COMPRESSION_DEFLATE)
	var at := 0
	for r in cap.global_ranges:
		var n := int(r[1]) - int(r[0])
		m.add(int(r[0]) + int(cap.data_shift), g.slice(at, at + n))
		at += n


## The chained weapons' joint-spring objects of a `--joints` frame (tools/motion_capture.py `j`: P1's then P2's, at the addresses
## of `joint_layouts[fr.joints]`); nothing for other frames.
static func add_joints(m: EeMem, cap: Dictionary, fr: Dictionary) -> void:
	if not fr.has("j") or not cap.has("joint_layouts"):
		return
	var blob := Marshalls.base64_to_raw(fr.j).decompress_dynamic(-1, FileAccess.COMPRESSION_DEFLATE)
	var n := int(cap.joint_size)
	var at := 0
	for side in joint_addrs(cap, fr):
		for addr in side:
			m.add(int(addr), blob.slice(at, at + n))
			at += n


## Both fighters' joint-spring addresses of a `--joints` frame, [[P1's], [P2's]] ([[], []] without them).
static func joint_addrs(cap: Dictionary, fr: Dictionary) -> Array:
	if not fr.has("j") or not cap.has("joint_layouts"):
		return [[], []]
	return cap.joint_layouts[int(fr.joints)]


## The command file of a capture's `cmd` entry (tools/motion_capture.py --ai): the DVD's file (`make import`) with the bytes the
## capture wrote over it (`patch`, --ai-actions); empty without the file.  `files` keeps the DVD's files by their slots.
static func command_file(c: Dictionary, files: Dictionary) -> PackedByteArray:
	var slot := int(c.a1)
	var key := "c%d" % slot
	if not files.has(key):
		files[key] = FileAccess.get_file_as_bytes("res://assets/ai/cmd_%04d.bin" % slot)
	var file: PackedByteArray = files[key]
	if c.has("patch") and not file.is_empty():
		file = file.duplicate()
		for p: Array in c.patch:
			var bytes := (p[1] as String).hex_decode()
			for i in bytes.size():
				file[int(p[0]) + i] = bytes[i]
	return file


## The extras of a glb's scene root read from its JSON chunk (no import needed); {} without the file.
static func glb_extras(path: String) -> Dictionary:
	var b := FileAccess.get_file_as_bytes(path)
	if b.size() < 20 or b.slice(0, 4).get_string_from_ascii() != "glTF":
		return {}
	var j: Variant = JSON.parse_string(b.slice(20, 20 + b.decode_u32(12)).get_string_from_utf8())
	if not j is Dictionary:
		return {}
	var root: int = j.scenes[int(j.get("scene", 0))].nodes[0]
	return j.nodes[root].get("extras", {})


## extras.sc3_collision_table of the stage glb `name` under ASSETS (empty without the file).
static func stage_table(name: String) -> PackedByteArray:
	if not ResourceLoader.exists(ASSETS + name):
		return PackedByteArray()
	var st := (load(ASSETS + name) as PackedScene).instantiate()
	var sr: Node = st if st.name == "stage" else st.find_child("stage", true, false)
	var t := Marshalls.base64_to_raw(str(sr.get_meta("extras", {}).get("sc3_collision_table", ""))) if sr else PackedByteArray()
	st.free()
	return t


## The look's state of a captured fighter (LOOK_STATE: its counters and eased angles) as FighterPose.look_state.
static func look_state(m: EeMem, f: int) -> Dictionary:
	return {c12 = m.s16(f + LOOK_STATE + 2), c14 = m.s16(f + LOOK_STATE + 4), c18 = m.f32(f + LOOK_STATE + 8),
			c1c = m.f32(f + LOOK_STATE + 0xc), c20 = m.f32(f + LOOK_STATE + 0x10)}


## A collision table (formats/stage-geometry.md 6) of one 20 m column and cell: a floor at y 0 of surface class `floor_class` and a wall at x = 2
## facing -x of surface class `wall_class`.
static func push_table(wall_class: int, floor_class := 7) -> PackedByteArray:
	var t := PackedByteArray()
	t.resize(0x30 + 0x10 + 2 * 0x40 + 4 * 0x40)
	for k in 7:
		t.encode_float(4 * k, [20.0, -10.0, -10.0, 10.0, 10.0, 20.0, 20.0][k])
	t.encode_u16(0x1c, 1)
	t.encode_u16(0x1e, 4)
	t.encode_u16(0x20, 2)
	t.encode_u16(0x22, 0x0301)
	t.encode_u32(0x24, t.size())
	for k in 5:
		t.encode_u16(0x30 + 2 * k, [0, 1, 1, 1, 2][k])
	for c in 2:
		var o := 0x40 + 0x40 * c
		t.encode_float(o, -10.0)
		t.encode_float(o + 4, 10.0)
		t.encode_u16(o + 8, 2 * c)
		t.encode_u16(o + 10, 2 * c + 1)
		t.encode_u16(o + 12, 0xffff)
	var tris := [[Vector3(-10, 0, -10), Vector3(10, 0, -10), Vector3(10, 0, 10)], [Vector3(-10, 0, -10), Vector3(10, 0, 10), Vector3(-10, 0, 10)],
			[Vector3(2, -1, -10), Vector3(2, 3, -10), Vector3(2, 3, 10)], [Vector3(2, -1, -10), Vector3(2, 3, 10), Vector3(2, -1, 10)]]
	for i in 4:
		var o := 0xc0 + 0x40 * i
		for v in 3:
			for c in 3:
				t.encode_float(o + 0x10 * v + 4 * c, tris[i][v][c])
		var floor := i < 2
		t.encode_u32(o + 0xc, floor_class << 3 if floor else wall_class << 3 | 1)
		t.encode_u32(o + 0x1c, 1 if floor else 0)
		var n := Vector3.UP if floor else Vector3.LEFT
		for c in 3:
			t.encode_float(o + 0x30 + 4 * c, n[c])
		t.encode_float(o + 0x3c, 0.0 if floor else 2.0)
	return t


static var _tables := {}                   # captured_table's: polygon offset in a collision table -> the table

## The captured stage's collision table put into a captured frame's memory: the stage (its table at the captured header address) is
## the file of the extracted a4 folder `a4_dir` whose table (chunk 1, up to its payload) puts the polygons where DAT_00426a1c points
## (the variants of a stage share one table).  -> that offset, -1 without the folder or a table that fits.
static func captured_table(m: EeMem, a4_dir: String) -> int:
	var grid := MotionVM.g(StagePush.GRID)
	if a4_dir == "" or not m.has(grid, 0x10) or m.u32(grid) == 0:
		return -1
	var off := m.u32(grid + 0xc) - m.u32(grid)
	if _tables.is_empty():
		for fn in DirAccess.get_files_at(a4_dir):
			if not fn.ends_with(".bin"):
				continue
			var b := FileAccess.get_file_as_bytes("%s/%s" % [a4_dir, fn])
			if b.size() < 16 or b.decode_u32(12) > b.size() or b.decode_u32(12) < b.decode_u32(8):
				continue
			var c := b.slice(b.decode_u32(8), b.decode_u32(12))
			if c.size() < 0x30 or c.decode_u16(0x22) != 0x0301:
				continue
			var t := 0x30 + 0x10 * c.decode_u16(0x1c) + 0x40 * c.decode_u16(0x20)
			if not _tables.has(t):
				_tables[t] = c.slice(0, c.decode_u32(0x24))
	if not _tables.has(off):
		return -1
	m.add(m.u32(grid), _tables[off])
	return off


## The position of a fighter offset / a global (A10) in a captured block (its ranges back to back), -1 when not captured.
static func range_at(ranges: Array, a: int) -> int:
	var pos := 0
	for r in ranges:
		if a >= int(r[0]) and a < int(r[1]):
			return pos + a - int(r[0])
		pos += int(r[1]) - int(r[0])
	return -1


const FRAME_STATE := 0x39954d              # A10 data, s8: 0xff / 0xfe once the tick is over, the VSync handler counts it to 0
const IDLE_VSYNC := 0x3db688               # the VSync counter of the idle wait's last re-seeding (FUN_00155520)


## Whether the globals `g` were read inside a tick: sc3_frame neither waited for its frame time (the idle wait FUN_00155520 stores
## the VSync counter) nor for the VSync behind it (the frame state below 0).  tools/motion_capture.py keeps no such frame since
## 2026-12-23 (`tick_done`).
static func inside_tick(cap: Dictionary, g: PackedByteArray) -> bool:
	return (g.decode_s8(range_at(cap.global_ranges, FRAME_STATE)) >= 0
			and g.decode_u32(range_at(cap.global_ranges, IDLE_VSYNC)) != g.decode_u32(range_at(cap.global_ranges, AiVm.VSYNC)))
