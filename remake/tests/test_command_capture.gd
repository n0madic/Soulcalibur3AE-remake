extends SceneTree
## The motion commands' effects 5000 .. 6015 and 6027 (engine/command_fx.gd) and the dust of 6016 .. 6026 (engine/fighter_fx.gd) vs the
## game (docs/formats/motion-commands.md 5 "The effect commands 5000 .. 6015", "The dust commands", "The tear"): with SC3_COMMAND_CAPTURE=<absolute paths of tools/sprite_capture.py commands json files, comma-separated>
## * every pair of reads of one task (address and serial +0x34): the port's task with the first read's fields, stepped as many
##   updates as the task's clock moved, equals the second read (what libc rand draws in the update apart);
## * the fields a command sets for good equal those of one of the port's tasks for the calls the capture forced (its `calls`), for the
##   captured fighters;
## * a task's point at its first update is a matrix of its fighters: of the frame before for what the command's case reads, of the
##   frame itself for what the task's init or update reads, and for a script that ran after the pose (a hit reaction's);
## * the smokes a dust task made in its frame start at the task's bones, with the port's speed for their size;
## * 5007 / 5009 (`--calls`, commands_twister1.json): a whirl's new arcs from the state of libc rand in their frame, and type 65's grass
##   (StageGrass): each blade's way under the pull, the count, the blades gone and put back;
## * 2018 / 2019 (`--calls`, commands_impact1.json), a body's impact (BodyImpact, HitBurst): the bursts' steps and draws, the frame's
##   bursts made again from MT19937's state in the frame before, their order and rows a call, their point at the root.
##
##   SC3_COMMAND_CAPTURE=/abs/path/commands_forced3.json godot --headless --path remake --script res://tests/test_command_capture.gd

const SERIAL := 0x34
const STATE := 0x24                     # a task's: 0 before its init
const CLOCK := 0x2c
const BLEND := 0x50
const RECORD := 0x70                    # the sprite record of the tasks that hold one
const RECORD_SIZE := 0x50
const STATE_SIZE := 0x20                # a sprite's step state beside its record
const R_VEL := 0x10
const R_COLOUR := 0x20
const R_HALF := 0x30
const R_TURN := 0x3c
const R_SHOWN := 0x4c
const VERTEX := 0x40
const SLOT_SIZE := 0x40
const SLOTS := 0x58
const MAX_STEPS := 5                    # updates looked at between two reads
const EPS := 2e-5
const PLACE_EPS := 1e-3
const DRAW_EPS := 5e-5
const STATE_EPS := 5e-4
const PILLAR_EPS := 3e-4                # its vertices' steps add up over its life
const RINGS_TURN := 0.04                # FUN_002e3b10: x (1 - alpha)^2
const RINGS_EPS := 2e-4                 # the alpha comes from a difference of floats
const NO_FLOOR := -1e6
const ENDED := 0x25                     # the task's end flag
## The draw header +0x50 of a sprite or strip task (tools/draw_records.py HEADER): the type's bits of +0xc, the records' count, PRIM, UV
## table, texture (0: a set's sprite), matrix mode, w bias, UV offset, Z scale; a sprite record's fields past its turn; a vertex.
const TYPE := 0xc
const TYPE_MASK := 0x1f
const SPRITES := [3, 5]                 # FUN_00112028, FUN_00110d30: 5 with the near fade
const TURNED := 5                       # and the turn, which 3 does not read: the lava's records keep a stale one
const STRIPS := [9, 20]                 # FUN_00113388, FUN_00113f40
const H_COUNT := 0x58
const H_PRIM := 0x5b
const H_TABLE := 0x60
const H_SHEET := 0x68
const H_CLUT := 0x6c
const H_MODE := 0x6d
const H_BIASED := 0x6f
const H_UV := 0x70
const H_Z := 0x78
const S_OFFSET := 0x10
const S_Z := 0x38
const S_SCALE := 0x40
const S_CELL := 0x48
const S_FORMAT := 0x4a                  # 4: a float colour
const BYTE_COLOUR := 0x100              # ... and four bytes
const S_FLIP := 0x4d
const UV_ENTRY := 0x40
const GRIDS := {0x53d330: Vector2i(8, 4), 0x53db30: Vector2i(4, 4)}   # tables the game makes at its start, plain grids [C: save states]
const V_KILL := 0xc                     # no triangle ends at the vertex
const V_POS := 0x10
const V_COLOUR := 0x20
const FAN := 5
const CORNERS := [0, 1, 2, 2, 1, 3]     # FxDraw.sprite's triangles in the record's corners: top left, top right, bottom left, bottom right
const IMAGE_BASE := 0x100000
const SEARCH := 4000                    # draws of rand looked through for a frame's whirl
const BLADE_JUMP := 0.5                 # metres: a blade put back at the view's edge
const BLADE_EPS := 1e-4
const INSIDE_MAX := 2                   # pairs of a kind and capture with a record read inside its own update

var failures := 0
var counts := {}
var verbose := 0
var discs_drawn := 0                    # of the state's tears
var split := false                       # the frame's pair of reads caught the smokes' pass half done
var insides := {}                       # kind -> pairs a record read inside its update takes out
var first_impacts := {}                  # the serials of the bursts seen
var lava_made := {}                      # the serials of the lava's flames and smokes seen,
var lava_done := 0                       # and the slots under
var leftovers := {6: {}, 7: {}}           # the texture coordinates the states' shells hold in the records nothing writes them in
var image := PackedByteArray()          # SC3_B03_IMAGE: the sprites' UV tables; without it their UVs are not compared
var ground := NO_FLOOR                    # the floor of the step: a bounce of the game gives it (the stage is not in the capture)


func _initialize() -> void:
	var paths := OS.get_environment("SC3_COMMAND_CAPTURE")
	var states := OS.get_environment("SC3_COMMAND_STATES")
	if paths == "" and states == "":
		print("SKIP: SC3_COMMAND_CAPTURE and SC3_COMMAND_STATES not set")
		quit(0)
		return
	verbose = OS.get_environment("SC3_COMMAND_VERBOSE").to_int()
	var b03 := OS.get_environment("SC3_B03_IMAGE")
	if b03 != "":
		image = FileAccess.get_file_as_bytes(b03)
		check(not image.is_empty(), "the B03 image", b03)
	else:
		print("skip: SC3_B03_IMAGE not set (the sprites' UVs)")
	for path in paths.split(",", false) + states.split(",", false):
		if not FileAccess.file_exists(path):
			printerr("FAIL: no capture at %s" % path)
			quit(1)
			return
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		if data.has("frames"):
			_capture(data)
		else:
			_state(data, path.get_file())
	for k: int in leftovers:
		if not leftovers[k].is_empty():
			print("  dome shell corner %d: %d different texture coordinates" % [k, leftovers[k].size()])
	var keys := counts.keys()
	keys.sort()
	for k in keys:
		print("  %s: %d" % [k, counts[k]])
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


func _count(k: String) -> void:
	counts[k] = counts.get(k, 0) + 1


func check(ok: bool, what: String, detail := "") -> void:
	_count("%s %s" % [what, "ok" if ok else "OFF"])
	if ok:
		return
	failures += 1
	if verbose > 0:
		verbose -= 1
		print("  %s: %s" % [what, detail])


func near(what: String, port: float, game: float, detail := "", eps := EPS) -> void:
	check(absf(port - game) <= eps * maxf(1.0, absf(game)), what, "%s: %f, the game %f" % [detail, port, game])


func near3(what: String, port: Vector3, game: Vector3, detail := "", eps := EPS) -> void:
	check((port - game).length() <= eps * maxf(1.0, game.length()), what, "%s: %s, the game %s" % [detail, port, game])


## One read of a task.
class Read:
	var kind := ""
	var b: PackedByteArray
	var data: Array = []
	var frame := 0
	var clock := 0                          # the frame counter DAT_00398f90 before the frame's reads
	var clock_end := 0                      # and after them

	func f(o: int) -> float:
		return b.decode_float(o)

	func u(o: int) -> int:
		return b.decode_u32(o)

	func v(o: int) -> Vector3:
		return Vector3(f(o), f(o + 4), f(o + 8))

	func colour(o: int) -> Color:
		return Color(f(o), f(o + 4), f(o + 8), f(o + 12))

	func basis(o: int) -> Basis:
		return Basis(v(o), v(o + 16), v(o + 32))

	func key(o: int) -> Array:
		return [f(o), f(o + 4), f(o + 8), b.decode_s32(o + 12)]


static func colour_of(b: PackedByteArray, o: int) -> Color:
	return Color(b.decode_float(o), b.decode_float(o + 4), b.decode_float(o + 8), b.decode_float(o + 12))


static func vec(b: PackedByteArray, o: int) -> Vector3:
	return Vector3(b.decode_float(o), b.decode_float(o + 4), b.decode_float(o + 8))


func _capture(cap: Dictionary) -> void:
	var frames: Array = cap["frames"]
	var reads: Array = []
	for i in frames.size():
		var by := {}
		for e: Dictionary in frames[i]["effects"]:
			if e["torn"]:
				_count("torn reads")
				continue
			var r := Read.new()
			r.kind = e["kind"]
			r.b = Marshalls.base64_to_raw(e["bytes"])
			r.data = (e["data"] as Array).map(func(d: String) -> PackedByteArray: return Marshalls.base64_to_raw(d))
			r.frame = int(frames[i]["counter"])
			r.clock = int(frames[i].get("clocks", [0])[0])
			r.clock_end = int(frames[i].get("clocks", [0])[-1])
			by["%x:%d" % [int(e["addr"]), r.u(SERIAL)]] = r
		reads.append(by)
	var first := {}
	for i in reads.size():
		_lava_seen(reads[i])
		_whirl_step(frames, reads, i, first)
		split = i + 1 < reads.size() and _smokes_split(reads[i], reads[i + 1])
		for key: String in reads[i]:
			var r: Read = reads[i][key]
			if not first.has(key):
				first[key] = true
				if i > 0 and int(frames[i]["counter"]) == int(frames[i - 1]["counter"]) + 1:
					_place(r, frames[i], frames[i + 1] if i + 1 < frames.size() else frames[i])
				_wave_place(r, frames, i)
				_lava_place(r, frames[i], reads[i])
			var next: Read = (reads[i + 1] as Dictionary).get(key) if i + 1 < reads.size() else null
			if next and next.kind == r.kind and next.frame - r.frame in range(0, MAX_STEPS + 1):
				_pair(r, next, reads[i + 1])
		if i > 0 and int(frames[i]["counter"]) == int(frames[i - 1]["counter"]) + 1 and frames[i]["clean"] and frames[i - 1]["clean"]:
			_births(frames[i], reads[i], reads[i - 1])
		if i > 0 and frames[i].has("mt"):
			_impacts(cap["calls"], frames, i, reads[i].values().filter(_new_impact))
			for r: Read in reads[i].values():
				if r.kind == "impact":
					first_impacts[r.u(SERIAL)] = true
	if cap.has("calls"):
		_fields(cap["calls"], frames, reads)
	for kind: String in insides:
		check(insides[kind] <= INSIDE_MAX, "%s: few reads inside an update" % kind, str(insides[kind]))
	insides.clear()
	first_impacts.clear()
	if lava_done > 0:
		check(lava_made.size() == 3 * lava_done, "lava: three tasks a slot", "%d for %d slots" % [lava_made.size(), lava_done])
	lava_made.clear()
	lava_done = 0


func _new_impact(r: Read) -> bool:
	return r.kind == "impact" and not first_impacts.has(r.u(SERIAL))


## The emulator runs on while PINE reads: a record whose words are of two updates (its clock moved and its point not, say).
func _inside(kind: String) -> void:
	insides[kind] = insides.get(kind, 0) + 1
	_count("%s: read inside its update" % kind)


func _host() -> CommandFx:
	var h := CommandFx.new()
	h.ground = func(_x: float, _z: float) -> Vector2: return Vector2(ground, 0.0)
	return h


## Updates between two reads by a clock that runs `way` a frame; -1 when they are not whole or too many.
func _steps(kind: String, from: float, to: float, way := 1.0) -> int:
	var n := (to - from) * way
	var k := roundi(n)
	if absf(n - k) > 1e-3 or k < 0 or k > MAX_STEPS:
		_count("%s: clock off the frame" % kind)
		return -1
	if k == 0:
		_count("%s: no update between the reads" % kind)
	return k


func _run(t: FxTask, n: int) -> void:
	var h := _host()
	for i in n:
		t.step(h, 1.0)


func _pair(a: Read, b: Read, all_b: Dictionary) -> void:
	var at := "frame %d %s" % [a.frame, a.kind]
	if (a.data + b.data).any(func(d: PackedByteArray) -> bool: return d.is_empty()):
		_count("%s: made after its group's pass, no init yet" % a.kind)
		return
	match a.kind:
		"star":
			_star(a, b, at)
		"dome":
			_dome(a, b, at)
		"dome_rings":
			_rings(a, b, all_b, at)
		"aura":
			var n := _steps(a.kind, a.f(0x64), b.f(0x64), -1.0)
			if n > 0:
				check(a.f(0x60) == b.f(0x60), "aura size", at)
		"aura_glow":
			_glow(a, b, at)
		"blast_burst":
			_burst(a, b, at)
		"blast_light":
			_light(a, b, at)
		"blast_puff":
			_puff(a, b, at)
		"blast_point", "blast_chip":
			_point(a, b, at)
		"mist":
			_steps(a.kind, a.f(0x70), b.f(0x70), -1.0)
		"mist_puff":
			_cloud(a, b, at)
		"warp_ring":
			_warp_ring(a, b, at)
		"beam":
			_beam(a, b, at)
		"inhale":
			_inhale(a, b, at)
		"inhale_specks":
			_specks(a, b, at)
		"cone_up", "cone_down", "flame_up", "flame_down":
			_cone(a, b, at)
		"sweat":
			_sweat(a, b, at)
		"pillar", "pillar_polar":
			_pillar(a, b, at)
		"rock":
			_rock(a, b, at)
		"rock_dust":
			_dust(a, b, at)
		"mesh_piece":
			_mesh(a, b, at)
		"whirl":
			_whirl(a, b, all_b, at)
		"whirl_arc":
			_whirl_arc(a, b, at)
		"grass":
			_grass(a, b, all_b, at)
		"tear":
			_tear(a, b, at)
		"stain":
			_stain(a, b, at)
		"impact":
			_impact(a, b, at)
		"lava":
			_lava(a, b, all_b, at)
		"lava_flame", "lava_smoke":
			_lava_sprites(a, b, at)
		_:
			if a.kind.begins_with("smoke_"):
				if split:
					_count("smoke: a read inside the pass")
				else:
					_smoke(a, b, at)


## What the game draws of the task `b` by its header and records, as FxDraw's items: the sprite records `picks`, or the strip or fan.
func _game_items(b: Read, picks: Array) -> Array[FxDraw.Item]:
	var out: Array[FxDraw.Item] = []
	var type := b.b[TYPE] & TYPE_MASK
	var strip := type in STRIPS
	var rs := b.b.slice(RECORD) if b.data.is_empty() or b.kind == "mesh_piece" or b.kind == "star" else b.data[0] as PackedByteArray
	for k: int in ([0] if strip else picks):
		var it := FxDraw.Item.new()
		it.sheet = b.b[H_SHEET]
		it.blend = b.u(BLEND)
		if strip:
			_game_strip(b, rs, it)
		else:
			_game_sprite(b, rs, k * RECORD_SIZE, type, it)
		out.append(it)
	return out


func _game_sprite(b: Read, rs: PackedByteArray, o: int, type: int, it: FxDraw.Item) -> void:
	var place := vec(rs, o) + vec(rs, o + S_OFFSET)
	var half := Vector2(rs.decode_float(o + R_HALF) * rs.decode_float(o + S_SCALE), rs.decode_float(o + R_HALF + 4) * rs.decode_float(o + S_SCALE + 4))
	var sc := Vector2.from_angle(rs.decode_float(o + R_TURN) * TAU) if type == TURNED else Vector2.RIGHT
	var entry := b.u(H_TABLE) - IMAGE_BASE + rs.decode_u16(o + S_CELL) * UV_ENTRY
	var bytes := rs.decode_u16(o + S_FORMAT) == BYTE_COLOUR
	check(bytes or rs.decode_u16(o + S_FORMAT) == 4, "%s colour format" % b.kind)
	var sent := GsDepth.of_bytes(Vector3i(rs[o + R_COLOUR], rs[o + R_COLOUR + 1], rs[o + R_COLOUR + 2]), rs[o + R_COLOUR + 3])
	for c: int in CORNERS:
		var q := Vector2(half.x if c & 1 else -half.x, -half.y if c & 2 else half.y)
		it.verts.append(place)
		if b.u(H_TABLE) == 0:                                  # FUN_0010fd20: the whole sheet
			it.uvs.append(Vector2(c & 1, c >> 1))
		elif GRIDS.has(b.u(H_TABLE)):
			var grid: Vector2i = GRIDS[b.u(H_TABLE)]
			var k := c ^ (rs[o + S_FLIP] & 3)
			var cell := rs.decode_u16(o + S_CELL)
			it.uvs.append(Vector2(cell % grid.x + (k & 1), cell / grid.x + (k >> 1)) / Vector2(grid))
		elif not image.is_empty():
			var e := entry + 16 * (c ^ (rs[o + S_FLIP] & 3))
			it.uvs.append(Vector2(image.decode_float(e), image.decode_float(e + 4)))
		for i in 4:
			it.colours.append(sent[i] if bytes else rs.decode_float(o + R_COLOUR + 4 * i))
		it.extra.append_array([q.x * sc.x - q.y * sc.y, q.x * sc.y + q.y * sc.x, rs.decode_float(o + S_Z), 1.0 if type == 5 else 0.0])


func _game_strip(b: Read, rs: PackedByteArray, it: FxDraw.Item) -> void:
	check(b.b[H_BIASED] == 0, "%s depth by a scale" % b.kind)
	var xf := Transform3D(b.basis(0x80), b.v(0xb0)) if b.b[H_MODE] == 1 else Transform3D.IDENTITY
	var fan := (b.b[H_PRIM] | 4) & 7 == FAN
	for i in range(2, b.b.decode_u16(H_COUNT)):
		if rs.decode_u32(i * VERTEX + V_KILL) != 0:
			continue
		for k: int in [0 if fan else i - 2, i - 1, i]:
			var o := k * VERTEX
			it.verts.append(xf * vec(rs, o + V_POS))
			it.uvs.append(Vector2(rs.decode_float(o) + b.f(H_UV), rs.decode_float(o + 4) + b.f(H_UV + 4)))
			for c in 4:
				it.colours.append(rs.decode_float(o + V_COLOUR + 4 * c))
			it.extra.append_array([0.0, 0.0, b.f(H_Z), 0.0])


## The port's task `t`, in the state of the read `b`, draws the game's records: sheet, ALPHA, vertices, UVs, colours, a sprite's turned
## corners, Z scale and near fade (its draw type).  What the init or the frame draws by libc `rand` the caller takes from the records.
func _drawn(t: FxTask, b: Read, at: String, picks := [0], eps := DRAW_EPS) -> void:
	var out := FxDraw.new()
	var game := _game_items(b, picks)
	var eye := game[0].verts[0] if not game.is_empty() else Vector3.ZERO
	out.begin(Transform3D(Basis.IDENTITY, eye + Vector3(0.0, 0.0, 20.0)))
	t.draw(out)
	check(b.b[H_CLUT] == 0 or b.kind == "dome_rings", "%s texture of the set" % b.kind, at)
	check(out.items.size() == game.size(), "%s draws" % b.kind, "%s: %d, the game %d" % [at, out.items.size(), game.size()])
	if out.items.size() == game.size():
		for i in game.size():
			_same_item(b.kind, out.items[i], game[i], "%s draw %d" % [at, i], eps)


func _same_item(kind: String, port: FxDraw.Item, game: FxDraw.Item, at: String, eps := DRAW_EPS) -> void:
	check(port.sheet == game.sheet and port.blend == game.blend, "%s drawn sheet and ALPHA" % kind,
			"%s: %x %x, the game %x %x" % [at, port.sheet, port.blend, game.sheet, game.blend])
	if port.verts.size() != game.verts.size():
		check(false, "%s drawn triangles" % kind, "%s: %d, the game %d" % [at, port.verts.size(), game.verts.size()])
		return
	var off := 0.0
	for i in port.verts.size():
		off = maxf(off, (port.verts[i] - game.verts[i]).length() / maxf(1.0, game.verts[i].length()))
	check(off <= eps, "%s drawn place" % kind, "%s: %f off" % [at, off])
	if not game.uvs.is_empty():
		check(range(port.uvs.size()).all(func(i: int) -> bool: return (port.uvs[i] - game.uvs[i]).length() <= DRAW_EPS), "%s drawn UVs" % kind,
				"%s: %s, the game %s" % [at, port.uvs, game.uvs])
	_same_floats("%s drawn colour" % kind, port.colours, game.colours, at)
	_same_floats("%s drawn corners, Z scale and fade" % kind, port.extra, game.extra, at)


func _same_floats(what: String, port: PackedFloat32Array, game: PackedFloat32Array, at: String) -> void:
	for i in port.size():
		if absf(port[i] - game[i]) > DRAW_EPS * maxf(1.0, absf(game[i])):
			check(false, what, "%s [%d]: %f, the game %f" % [at, i, port[i], game[i]])
			return
	check(true, what)


func _star(a: Read, b: Read, at: String) -> void:
	var n := _steps(a.kind, a.f(CLOCK), b.f(CLOCK))
	if n <= 0:
		return
	var t := FxStar.new(a.v(0xd0), int(a.f(0xf0)), a.f(0xf4), a.colour(0xe0))
	t.age = a.f(CLOCK)
	t.clock = a.f(0xf8)
	check(t.sparks.size() == a.b[0xfc], "star slots", "%s: %d, the game %d" % [at, t.sparks.size(), a.b[0xfc]])
	for i in t.sparks.size():
		var s := t.sparks[i]
		s.pos = vec(a.data[0], i * VERTEX)
		s.vel = vec(a.data[0], i * VERTEX + 0x10)
		s.life = a.data[0].decode_float(i * VERTEX + 0x1c)
	var held := t.sparks.map(func(s: FxStar.Spark) -> bool: return 0.0 < s.life)
	var flown := []
	for i in n:
		_run(t, 1)
		flown.append_array(t.sparks.map(func(s: FxStar.Spark) -> Vector3: return s.pos))
	near("star clock", t.clock, b.f(0xf8), at)
	for i in t.sparks.size():
		var s := t.sparks[i]
		var life: float = b.data[0].decode_float(i * VERTEX + 0x1c)
		if held[i]:
			near("star spark life", s.life, life, at)
			if 0.0 < life:
				near("star spark alpha", s.colour.a, b.data[0].decode_float(i * VERTEX + 0x2c), at)
			near3("star spark place", s.pos, vec(b.data[0], i * VERTEX), at)
			near3("star spark speed", s.vel, vec(b.data[0], i * VERTEX + 0x10), at)
		else:
			check((0.0 < s.life) == (0.0 < life), "star spark start", at)
	_star_drawn(t, a, b, flown, at)


## The task draws its sparks' sprites itself (FUN_002e04c8), one at a time in the one record at +0x70: it keeps the last one, the coloured
## sprite of the last spark, of the update before where the read fell between an update and its draw.  PINE reads the sparks after the
## task: in a slow frame the record is an update's between the two reads of the sparks (a spark flies its own way: `flown`, its place after each).
func _star_drawn(t: FxStar, a: Read, b: Read, flown: Array, at: String) -> void:
	for r: Read in [b, a]:
		var s := _last_spark(r)
		if s == null or s.pos != b.v(RECORD):
			continue
		if r == a:
			_count("star: read between its update and its draw")
		var out := FxDraw.new()
		out.begin(Transform3D(Basis.IDENTITY, s.pos + Vector3(0.0, 0.0, 20.0)))
		t.sparks = [s]
		t.draw(out)
		check(out.items.size() == 2, "star draws", at)
		_same_item("star", out.items[1], _game_items(b, [0])[0], at)
		return
	if b.b[RECORD + R_SHOWN] == 0 or b.v(RECORD) == Vector3.ZERO:
		_count("star: no draw yet")
		return
	check(flown.any(func(p: Vector3) -> bool: return (p - b.v(RECORD)).length() < EPS * 4.0), "star record of an update between", at)


static func _last_spark(r: Read) -> FxStar.Spark:
	for o in range((r.b[0xfc] - 1) * VERTEX, -1, -VERTEX):
		if 0.0 < r.data[0].decode_float(o + 0x1c):
			var s := FxStar.Spark.new()
			s.pos = vec(r.data[0], o)
			s.life = r.data[0].decode_float(o + 0x1c)
			s.colour = colour_of(r.data[0], o + 0x20)
			s.size = r.data[0].decode_float(o + 0x30)
			s.turn = r.data[0].decode_float(o + 0x34)
			return s
	return null


func _dome_of(a: Read) -> FxDome:
	var t := FxDome.new()
	t.life = a.f(0xa0)
	t.from = a.f(0xa8)
	t.to = a.f(0xac)
	t.tones = [a.colour(0x80), a.colour(0x90)]
	t.place = a.v(0x60)
	t.radius = a.f(0xa4)
	t.colour = a.colour(0x70)
	t.age = a.f(CLOCK)
	return t


func _dome(a: Read, b: Read, at: String) -> void:
	if a.f(0xc0) == 0.0:                                   # made after its group's pass: no init yet
		if b.f(0xc0) != 0.0:
			near("dome init", a.f(0xac) / (FxDome.EDGE * 2.0), b.f(0xac), at)
		return
	var n := _steps(a.kind, a.f(CLOCK), b.f(CLOCK)) + b.b[ENDED]    # its last update leaves the clock
	if n <= 0:
		return
	var t := _dome_of(a)
	_run(t, n)
	check(t.dead == (b.b[ENDED] != 0), "dome end", at)
	near("dome radius", t.radius, b.f(0xa4), at)
	for c in 4:
		near("dome colour", t.colour[c], b.f(0x70 + 4 * c), at)
	near3("dome place", t.place, b.v(0x60), at)


func _rings(a: Read, b: Read, all_b: Dictionary, at: String) -> void:
	var dome: Read = null
	for key: String in all_b:
		if key.begins_with("%x:" % b.u(0x128)) and all_b[key].kind == "dome":
			dome = all_b[key]
	if is_equal_approx(a.f(0x118), b.f(0x118)):
		_count("dome rings: no update between the reads")
		return
	if a.u(0x128) == 0:
		_rings_alone(a, b, at)
		return
	if b.u(0x128) == 0 or dome == null:
		_count("dome rings: their dome ends between the reads")
		return
	var d := _dome_of(dome)
	var t := FxDome.Rings.new(d, a.f(0x118))
	t.start(_host())
	var n := roundi((a.f(0x118) - b.f(0x118)) / FxDome.Rings.TURN)
	if n < 1 or n > MAX_STEPS:
		_count("dome rings: clock off the frame")
		return
	_run(t, n)
	near("dome rings turn", t.phase, b.f(0x118), at)
	if is_equal_approx(b.f(0x120), t.wide):
		near("dome rings width", t.wide, b.f(0x120), at)
		near("dome rings height", t.high, b.f(0x124), at)
	else:
		_count("dome rings: read between the dome's update and theirs")


## After their dome: the alpha is in the records' own memory, which the capture leaves out, and no clock tells the updates.  For n
## updates the turn's step gives the alpha (the root of a sum of n squares); the width must follow from one of them.
func _rings_alone(a: Read, b: Read, at: String) -> void:
	var t: FxDome.Rings
	for n in range(1, 2 * MAX_STEPS + 1):                   # a slow frame of the emulator runs six
		var c := (b.f(0x118) - a.f(0x118) + n * FxDome.Rings.TURN) / RINGS_TURN      # the sum of (gone + FADE i)^2, i < n
		var half := FxDome.Rings.FADE * (n - 1) / 2.0
		var rest := FxDome.Rings.FADE * FxDome.Rings.FADE * (n - 1) * (2 * n - 1) / 6.0
		var gone := -half + sqrt(maxf(half * half - rest + c / n, 0.0))                # 1 - alpha of the first update
		t = FxDome.Rings.new(FxDome.new(), a.f(0x118))
		t.start(_host())
		t.dome = null
		t.wide = a.f(0x120)
		t.high = a.f(0x124)
		t.alphas.fill(1.0 - gone + FxDome.Rings.FADE)
		_run(t, n)
		if absf(t.wide - b.f(0x120)) < RINGS_EPS and absf(t.phase - b.f(0x118)) < RINGS_EPS:
			break
	near("dome rings alone turn", t.phase, b.f(0x118), at, RINGS_EPS)
	near("dome rings alone width", t.wide, b.f(0x120), at, RINGS_EPS)
	near("dome rings alone height", t.high, b.f(0x124), at)


## 'TwisterM' beside a read as CommandFx.twister; its last 5009's frame at +0x68.
static func _twister_of(all: Dictionary) -> Read:
	for r: Read in all.values():
		if r.kind == "twister":
			return r
	return null


func _whirl(a: Read, b: Read, all_b: Dictionary, at: String) -> void:
	check(a.v(0x50) == b.v(0x50), "whirl place", at)
	var m := _twister_of(all_b)
	if m == null:
		_count("whirl: its manager's read torn")
		return
	var set_now := m.u(0x68) in range(a.clock, b.clock_end + 1)
	if set_now and (b.f(0x60) != m.f(0x64) or b.b[0x6c] != m.b[0x60]):
		_count("whirl: read before 5009 reached it")            # its update comes after the scripts
		return
	var same := b.f(0x60) == a.f(0x60) and b.b[0x6c] == a.b[0x6c]
	check(same or set_now, "whirl keeps its size and switch", at)
	_count("whirl: set by 5009" if not same else "whirl: as it was")


func _whirl_arc(a: Read, b: Read, at: String) -> void:
	var n := roundi((a.f(0x158) - b.f(0x158)) / FxTwister.Arc.TURN)
	if n < 1 or n > MAX_STEPS:
		_count("whirl arc: no update between the reads")
		return
	var t := FxTwister.Arc.new(Transform3D(a.basis(0xc0), a.v(0xf0)), a.f(0x15c), a.f(0x158))
	t.start(_host())
	for i in t.points.size():
		near3("whirl arc shape", t.points[i], vec(b.data[0], i * VERTEX + V_POS), at)
		var uv := Vector2(b.data[0].decode_float(i * VERTEX), b.data[0].decode_float(i * VERTEX + 4))
		check((t.uvs[i] - uv).length() < EPS, "whirl arc UVs", "%s: %s, the game %s" % [at, t.uvs[i], uv])
		t.alphas[i] = a.data[0].decode_float(i * VERTEX + V_COLOUR + 12)
	_run(t, n)
	if not is_equal_approx(t.alphas[3], b.data[0].decode_float(3 * VERTEX + V_COLOUR + 12)):
		_inside(b.kind)
		return
	for i in t.points.size():
		near("whirl arc alpha", t.alphas[i], b.data[0].decode_float(i * VERTEX + V_COLOUR + 12), at)
	check(t.dead == (b.b[ENDED] != 0), "whirl arc end", at)
	near("whirl arc size", t.radius, b.f(0x15c), at)
	near("whirl arc turn", t.phase, b.f(0x158), at)
	var xf := t.world()
	for i in 3:
		near3("whirl arc matrix", xf.basis[i], b.v(0x80 + 0x10 * i), at)
	near3("whirl arc matrix", xf.origin, b.v(0xb0), at)
	check(b.u(0x154) == FxDome.DISC_SHEET % FxDraw.PALETTE and b.b[H_CLUT] == 2, "whirl arc sheet", at)
	var out := FxDraw.new()
	out.begin(Transform3D(Basis.IDENTITY, xf.origin + Vector3(0.0, 0.0, 60.0)))
	t.draw(out)
	var game := _game_items(b, [0])
	game[0].sheet = FxDome.DISC_SHEET                          # the task holds its own copy of the sheet's register
	check(out.items.size() == 1, "whirl arc draws", at)
	if out.items.size() == 1:
		_same_item(b.kind, out.items[0], game[0], at)


## The new arcs of a frame: FxTwister's update from the state of libc `rand` before it, found in the frame's draws, gives the five arcs of
## each whirl bit for bit (within a float's last places), their turn counted from the captured one.
func _whirl_step(frames: Array, reads: Array, i: int, first: Dictionary) -> void:
	var whirls: Array = reads[i].values().filter(func(r: Read) -> bool: return r.kind == "whirl" and r.f(0x60) > 0.0 and r.b[0x6c] != 0)
	var arcs: Array = reads[i].keys().filter(func(k: String) -> bool: return reads[i][k].kind == "whirl_arc" and not first.has(k)).map(
			func(k: String) -> Read: return reads[i][k])
	arcs.sort_custom(func(x: Read, y: Read) -> bool: return x.u(SERIAL) < y.u(SERIAL))
	if whirls.is_empty() or arcs.is_empty() or i == 0:
		return
	if arcs.size() != FxTwister.COUNT * whirls.size() or arcs.any(func(r: Read) -> bool:
			return r.data[0].is_empty() or not is_equal_approx(r.data[0].decode_float(3 * VERTEX + V_COLOUR + 12), FxTwister.Arc.ALPHA * FxTwister.Arc.FADE)):
		_count("whirl: a frame's arcs torn or of two updates")
		return
	var at := "frame %d whirl" % int(frames[i]["counter"])
	var rng := GameRng.new()
	rng.libc = (frames[i - 1]["seeds"][0] as String).hex_decode().decode_s64(0)
	var phase: float = arcs[0].f(0x158) + FxTwister.Arc.TURN
	var back: Array[int] = []                                  # the states before the last draws
	var found := false
	for d in SEARCH:
		back.append(rng.libc)
		if back.size() > 3:
			back.pop_front()
		if absf(rng.libc_float() - phase) < 1e-6 and back.size() == 3:
			var h := _host()
			h.rng = rng.copy()
			h.rng.libc = back[0]                              # the batch's first draw, the arc's height, its turn
			if _same_whirls(h, whirls, arcs, Vector2(frames[i]["whirl_turn"][0], frames[i]["whirl_turn"][1])):
				found = true
				break
	check(found, "whirl's five arcs", at)


func _same_whirls(h: CommandFx, whirls: Array, arcs: Array, turn: Vector2) -> bool:
	for late in range(-2 * whirls.size(), 1):                    # the turn read before or after the update
		var g := _host()
		g.rng = h.rng.copy()
		g.twister_turn = turn + Vector2.ONE * FxTwister.TURN * late
		for w: Read in whirls:
			var t := FxTwister.new(w.v(0x50))
			t.size = w.f(0x60)
			t.step(g, 1.0)
		var made: Array = g.groups[0]
		if range(arcs.size()).all(func(k: int) -> bool: return _same_arc(made[k], arcs[k], g)):
			return true
	return false


func _same_arc(p: FxTwister.Arc, r: Read, host: CommandFx) -> bool:
	p.start(host)
	p.step(host, 1.0)
	for q in 3:
		if (p.frame.basis[q] - r.v(0xc0 + 0x10 * q)).length() > EPS * 10.0:
			return false
	return (p.frame.origin - r.v(0xf0)).length() < PLACE_EPS and absf(p.radius - r.f(0x15c)) < PLACE_EPS and absf(p.phase - r.f(0x158)) < EPS


## Type 65's blades (StageGrass): their way with the Twister's pull, the strength, the count that lets them come back, a gone blade
## standing still, one put back unseen.
func _grass(a: Read, b: Read, all_b: Dictionary, at: String) -> void:
	var va: PackedByteArray = a.data[0]
	var vb: PackedByteArray = b.data[0]
	var n := b.clock - a.clock
	var steps := {}
	for i in StageGrass.BLADES:                                 # a blade on its way tells the updates between the reads
		var o := i * 8 * VERTEX
		if _blade_on(va, i) and _blade_on(vb, i) and absf(va.decode_float(o + 0xf0)) > 1e-3:
			var turns := (vb.decode_float(o + 0xb0) - va.decode_float(o + 0xb0)) / va.decode_float(o + 0xf0)
			steps[roundi(turns)] = true
	if steps.size() > 1:
		_inside(b.kind)
		return
	if not steps.is_empty():
		n = steps.keys()[0]
		# the clock steps ahead of the stage's effects: a read may hold the blades of the frame before its clock's
		check(n >= b.clock - a.clock_end - 1 and n <= b.clock_end - a.clock + 1, "grass: an update a frame", "%s: %d updates, clocks %d .. %d" % [at, n, a.clock, b.clock_end])
	if n < 1 or n > MAX_STEPS:
		_count("grass: no update between the reads")
		return
	var g := StageGrass.new(null, GameRng.seeded(0))
	var m := _twister_of(all_b)
	var active := m != null and m.b[0x60] != 0
	if m:
		g.twister = {center = m.v(0x50), active = active, radius = m.f(0x64)}
		if m.u(0x68) in range(a.clock, b.clock_end + 1) or (active and a.f(0xf8) < StageGrass.TWIST_HOLD):
			_count("grass: 5007 or 5009 between the reads")
			return
	elif a.f(0xf8) == StageGrass.TWIST_HOLD:
		_count("grass: the Twister ends between the reads")
		return
	g.strength = a.f(0xf8)
	check(b.u(0xf0) == (StageGrass.BLADES if active else a.u(0xf0)), "grass count", "%s: %d" % [at, b.u(0xf0)])
	for k in n:
		g.strength = StageGrass.TWIST_HOLD if active else maxf(g.strength - 1.0, 0.0)
		for i in StageGrass.BLADES:
			var o := i * 8 * VERTEX
			if k == 0:
				g.blades[i] = {pos = vec(va, o + 0x30), v = vec(va, o + 0x70), rot = vec(va, o + 0xb0), spin = vec(va, o + 0xf0)}
			if _blade_on(va, i):
				g.move(g.blades[i])
	near("grass strength", g.strength, b.f(0xf8), at)
	for i in StageGrass.BLADES:
		var o := i * 8 * VERTEX
		var p := vec(vb, o + 0x30)
		var off := (p - (g.blades[i].pos as Vector3)).length()
		if not _blade_on(va, i):
			if not _blade_on(vb, i):
				check(off == 0.0 and vec(vb, o + 0xb0) == g.blades[i].rot, "grass: a gone blade stands still", "%s blade %d: %f" % [at, i, off])
			else:
				check(b.u(0xf0) > 0, "grass: a gone blade comes back by the count alone", "%s blade %d" % [at, i])
			continue
		if not _blade_on(vb, i):
			check(b.u(0xf0) == 0, "grass: a blade goes without the count alone", "%s blade %d" % [at, i])
			continue
		near3("grass turn", g.blades[i].rot, vec(vb, o + 0xb0), at)
		if off > BLADE_JUMP or (off > BLADE_EPS and vb.decode_float(o + 0x2c) == 0.0):
			if n == 1:
				check(vb.decode_float(o + 0x2c) == 0.0, "grass: a blade put back is unseen", "%s blade %d: %f" % [at, i, vb.decode_float(o + 0x2c)])
			continue
		check(off < BLADE_EPS, "grass place%s" % (" under the Twister" if m and g.strength > 0.0 else ""), "%s blade %d: %f off" % [at, i, off])


## A blade's third vertex says whether it is drawn (the kick flag of its strip).
static func _blade_on(v: PackedByteArray, i: int) -> bool:
	return v.decode_u32(i * 8 * VERTEX + 0x8c) == 0


func _glow(a: Read, b: Read, at: String) -> void:
	var n := _steps(a.kind, a.f(CLOCK), b.f(CLOCK))
	var row: Array = []
	for g: Array in FxSwarm.Aura.GLOWS:
		var same: bool = a.b[0x68] == g[0] and a.u(BLEND) == g[1]
		for k in 3:
			var key := a.key(0xc0 + 0x10 * k)
			same = same and range(4).all(func(i: int) -> bool: return is_equal_approx(float(key[i]), float(g[3 + k][i])))
		var tone: Color = g[2]
		var game := a.colour(RECORD + R_COLOUR)
		if same and (a.f(CLOCK) == 0.0 or Vector3(tone.r, tone.g, tone.b).is_equal_approx(Vector3(game.r, game.g, game.b))):
			row = g
	check(not row.is_empty(), "aura glow row", at)
	if n != 1 or row.is_empty():
		return
	if a.f(0x104) < FxSwarm.Glow.AFTER and a.f(0x104) <= b.f(0x104):
		_count("aura glow: read before its aura's update")       # which sets its place, size and time
		return
	var t := FxSwarm.Glow.new(row)
	t.age = a.f(CLOCK)
	t.at = a.v(0xf0)
	t.scale = a.f(0x100)
	t.left = a.f(0x104)
	_run(t, 1)
	near3("aura glow place", t.at, b.v(RECORD), at)
	if row[4][3] != FxSwarm.RANDOM:
		near("aura glow size", t.half, b.f(RECORD + R_HALF), at)
	near("aura glow alpha", t.alpha, b.f(RECORD + R_COLOUR + 12), at)
	if row[3][3] != FxSwarm.RANDOM:
		near("aura glow turn", t.turn, b.f(RECORD + R_TURN), at)
	else:
		t.turn = b.f(RECORD + R_TURN)
	if row[4][3] == FxSwarm.RANDOM:
		t.half = b.f(RECORD + R_HALF)
	if 0.0 < t.half:
		_drawn(t, b, at)


func _burst(a: Read, b: Read, at: String) -> void:
	if a.b.decode_u16(0x58) == 0:
		_count("blast_burst: no init yet")
		return
	var t := FxBlast.Smoke.new(a.v(0xc0), [a.f(0x118), a.f(0x104) * 2.0, 0.0, 0.0, 0.0, a.colour(0xe0), a.colour(0xf0), a.u(BLEND), 0])
	var n := -1
	for i in a.b.decode_u16(0x58):
		var r := i * RECORD_SIZE
		var s := i * STATE_SIZE
		var bit := FxBlast.Bit.new()
		bit.pos = vec(a.data[0], r)
		bit.dir = vec(a.data[1], s)
		bit.delay = a.data[1].decode_float(s + 0x10)
		bit.life = a.data[1].decode_float(s + 0x14)
		bit.age = a.data[1].decode_float(s + 0x18)
		bit.shown = a.data[0][r + R_SHOWN] != 0
		bit.colour = colour_of(a.data[0], r + R_COLOUR)
		bit.turn = a.data[0].decode_float(r + R_TURN)
		bit.cell = a.data[0].decode_u16(r + S_CELL)
		bit.flips = a.data[0][r + S_FLIP]
		t.bits.append(bit)
		if n < 0:
			if bit.shown and b.data[0][r + R_SHOWN] != 0:
				n = _steps(a.kind, bit.age, b.data[1].decode_float(s + 0x18))
			elif 0.0 < bit.delay and 0.0 < b.data[1].decode_float(s + 0x10):
				n = _steps(a.kind, bit.delay, b.data[1].decode_float(s + 0x10), -1.0)
	if n <= 0:
		return
	var before := t.bits.map(func(x: FxBlast.Bit) -> Array: return [x.shown and x.delay < 0.0, x.pos])
	_run(t, n)
	for i in t.bits.size():
		var r := i * RECORD_SIZE
		var s := i * STATE_SIZE
		var bit := t.bits[i]
		var shown: bool = b.data[0][r + R_SHOWN] != 0
		check(bit.shown == shown, "blast smoke shown", "%s bit %d: %s, the game %s" % [at, i, bit.shown, shown])
		if not shown or not bit.shown:
			continue
		near("blast smoke age", bit.age, b.data[1].decode_float(s + 0x18), at)
		near("blast smoke size", bit.half, b.data[0].decode_float(r + R_HALF), at)
		near("blast smoke alpha", bit.colour.a, b.data[0].decode_float(r + R_COLOUR + 12), at)
		if before[i][0]:
			near3("blast smoke place", bit.pos, vec(b.data[0], r), at)
			near3("blast smoke drift", bit.offset, vec(b.data[0], r + R_VEL), at)
		elif n == 1:                                             # its direction is drawn; a delay that ends on 0 jumps twice
			var dir := vec(b.data[1], s)
			near3("blast smoke jump", before[i][1] + dir * FxBlast.JUMP, vec(b.data[0], r), at)
			check(dir.length() <= a.f(0x118) + EPS, "blast smoke direction", at)
	var picks := []
	var kept: Array[FxBlast.Bit] = []
	for i in t.bits.size():
		if before[i][0] and t.bits[i].shown and b.data[0][i * RECORD_SIZE + R_SHOWN] != 0:
			picks.append(i)
			kept.append(t.bits[i])
	t.bits = kept
	_drawn(t, b, at, picks)


func _light(a: Read, b: Read, at: String) -> void:
	var n := _steps(a.kind, a.f(CLOCK), b.f(CLOCK))
	if n <= 0:
		return
	if a.f(0xe0) == 0.0:
		_count("blast_light: no init yet")
		return
	var t := FxBlast.Light.new(a.v(RECORD), a.f(RECORD + R_HALF) * 2.0, a.colour(RECORD + R_COLOUR))
	t.age = a.f(CLOCK)
	t.life = a.f(0xe0)
	_run(t, n)
	near("blast light size", t.half, b.f(RECORD + R_HALF), at)
	near("blast light alpha", t.colour.a, b.f(RECORD + R_COLOUR + 12), at)
	t.turn = a.f(RECORD + R_TURN)
	t.flips = a.b[RECORD + S_FLIP]
	_drawn(t, b, at)


func _puff(a: Read, b: Read, at: String) -> void:
	var n := _steps(a.kind, a.f(CLOCK), b.f(CLOCK))
	if n <= 0:
		return
	if a.f(RECORD + R_HALF) == 0.0:
		_count("blast_puff: no init yet")
		return
	var t := FxBlast.Puff.new(a.v(RECORD), a.f(0xd0))
	t.age = a.f(CLOCK)
	t.half = a.f(RECORD + R_HALF)
	_run(t, n)
	near("blast puff size", t.half, b.f(RECORD + R_HALF), at)
	for c in 4:
		near("blast puff colour", t.colour[c], b.f(RECORD + R_COLOUR + 4 * c), at)
	t.cell = a.b.decode_u16(RECORD + S_CELL)
	t.flips = a.b[RECORD + S_FLIP]
	_drawn(t, b, at)


func _point(a: Read, b: Read, at: String) -> void:
	var n := _steps(a.kind, a.f(0xe0), b.f(0xe0), -1.0)
	if n <= 0:
		return
	var chip := a.kind == "blast_chip"
	var fall := FxBlast.CHIP_GRAVITY if chip else FxBlast.POINT_GRAVITY
	var free := a.f(0xc4) - fall * n
	var bounced := absf(b.f(0xc4) + free * FxBlast.BOUNCE) < absf(b.f(0xc4) - free)
	if n > 1 and absf(b.f(0xc4) - free) > EPS:
		_count("%s: a bounce between two updates" % a.kind)
		return
	var moved := (b.f(0xd0) - a.f(0xd0)) / a.f(0xc0)            # its horizontal speed stands
	if absf(moved - roundf(moved)) < 1e-2 and roundi(moved) != n:
		_inside(a.kind)
		return
	ground = b.f(0xd4) + a.f(0xd4) + a.f(0xc4) if bounced else NO_FLOOR
	if bounced:
		_count("%s: a bounce" % a.kind)
	var t: FxBlast.Point = FxBlast.Chip.new(a.v(0xd0), a.v(0xc0)) if chip else FxBlast.Point.new(a.v(0xd0), a.v(0xc0), 0.0)
	t.life = a.f(0xe0)
	t.clock = a.f(CLOCK)
	_run(t, n)
	near3("%s place" % a.kind, t.at, b.v(0xd0), at)
	near3("%s speed" % a.kind, t.vel, b.v(0xc0), at)
	if chip:
		var c := t as FxBlast.Chip
		near("blast_chip alpha", c.alpha, b.f(RECORD + R_COLOUR + 12), at)
		if a.b.decode_u16(H_COUNT) == 0:
			_count("blast_chip: no init yet")
			return
		c.cell = a.b.decode_u16(RECORD + S_CELL)
		c.turn = a.f(RECORD + R_TURN)
		c.flips = a.b[RECORD + S_FLIP]
		_drawn(c, b, at)
	else:
		near("blast_point clock", t.clock, b.f(CLOCK), at)
		check(b.b.decode_u16(H_COUNT) == 0, "blast_point draws nothing", at)


func _cloud(a: Read, b: Read, at: String) -> void:
	var tone := a.colour(0x100)
	var t := FxSwarm.Cloud.new(a.f(0x110), a.f(0xc4), a.f(0xd4), tone)
	var n := -1
	check(t.puffs.size() == a.b.decode_u16(0x58), "mist slots", "%s: %d, the game %d" % [at, t.puffs.size(), a.b.decode_u16(0x58)])
	for i in t.puffs.size():
		if a.data[0][i * RECORD_SIZE + R_SHOWN] != 0:
			t.puffs[i] = {at = vec(a.data[0], i * RECORD_SIZE), v = vec(a.data[1], i * STATE_SIZE),
					age = a.data[1].decode_float(i * STATE_SIZE + 0x10), half = 0.0, alpha = 0.0,
					turn = a.data[0].decode_float(i * RECORD_SIZE + R_TURN)}
			if n < 0 and b.data[0][i * RECORD_SIZE + R_SHOWN] != 0:
				n = _steps(a.kind, t.puffs[i].age, b.data[1].decode_float(i * STATE_SIZE + 0x10))
	if n <= 0:
		return
	_run(t, n)
	for i in t.puffs.size():
		var p := t.puffs[i]
		if p.is_empty():
			continue
		near("mist age", p.age, b.data[1].decode_float(i * STATE_SIZE + 0x10), at)
		near3("mist place", p.at, vec(b.data[0], i * RECORD_SIZE), at)
		near("mist size", p.half, b.data[0].decode_float(i * RECORD_SIZE + R_HALF), at)
		near("mist alpha", p.alpha, b.data[0].decode_float(i * RECORD_SIZE + R_COLOUR + 12), at)
	_drawn(t, b, at, range(t.puffs.size()).filter(func(i: int) -> bool: return not t.puffs[i].is_empty()))


func _warp_ring(a: Read, b: Read, at: String) -> void:
	for n in range(1, MAX_STEPS + 1):
		var g := FrameWarp.Ring.new()
		g.delay = a.f(0xd0)
		g.radius = a.f(0xd8)
		g.speed = a.f(0xdc)
		for i in n:
			FrameWarp.ring_step(g)
		if is_equal_approx(g.delay, b.f(0xd0)) and is_equal_approx(g.speed, b.f(0xdc)) and absf(g.radius - b.f(0xd8)) < 1e-3:
			near("warp ring radius", g.radius, b.f(0xd8), at)
			return
	check(a.f(0xd8) == b.f(0xd8) and a.f(0xd0) == b.f(0xd0), "warp ring clock", at)


func _beam(a: Read, b: Read, at: String) -> void:
	var speed := a.v(0xe0)
	var n := roundi((b.v(0xd0) - a.v(0xd0)).dot(speed) / speed.length_squared())
	if n < 1 or n > MAX_STEPS:
		_count("beam: no update between the reads")
		return
	near3("beam reach", a.v(0xd0) + speed * n, b.v(0xd0), at)
	near3("beam speed", speed, b.v(0xe0), at)
	if a.f(0x104) == b.f(0x104) and a.f(0x100) == b.f(0x100):
		_count("beam: seen end on, its time stands")
		return
	var t := FxBeam.new(Transform3D(a.basis(0x80), a.v(0xc0)), Callable(), speed, a.f(0x100), a.f(0x104), 0, Color.WHITE, FxDraw.ADD)
	var h := _host()
	h.camera = Transform3D(Basis.looking_at(speed.cross(Vector3(0.3, 1.0, 0.2))), a.v(0xc0) - speed.cross(Vector3(0.3, 1.0, 0.2)).normalized() * 9.0)
	for i in n:
		t.step(h, 1.0)
	if t.time - b.f(0x104) == 1.0 and absf(t.width - b.f(0x100)) < EPS:
		_inside(a.kind)
		return
	near("beam time", t.time, b.f(0x104), at)
	near("beam width", t.width, b.f(0x100), at)
	t.colour = a.colour(0xf0)                                 # its vertices and UVs take the frame's camera, which the capture has not:
	t.points = PackedVector3Array()                           # the save states' check has them (_beam_drawn)
	t.uvs = PackedVector2Array()
	for k in b.b.decode_u16(H_COUNT):
		t.points.append(vec(b.data[0], k * VERTEX + V_POS))
		t.uvs.append(Vector2(b.data[0].decode_float(k * VERTEX), b.data[0].decode_float(k * VERTEX + 4)))
	var out := FxDraw.new()
	out.begin(Transform3D(Basis.IDENTITY, t.points[0] + Vector3(0.0, 0.0, 20.0)))
	t.draw(out)
	_same_item("beam", out.items[0], _game_items(b, [])[0], at)


func _inhale(a: Read, b: Read, at: String) -> void:
	var n := _steps(a.kind, a.f(0xd0), b.f(0xd0), -1.0)
	if n <= 0:
		return
	var sw := FxInhale.Swirl.new(Callable(), Callable(), GameRng.seeded(0))
	var t := FxInhale.new(a.f(0xd0), sw)
	sw.fx.clock = a.f(CLOCK)
	_run(t, n)
	if sw.fx.clock != b.f(CLOCK) and b.f(CLOCK) in [0.0, 1.0]:   # it swings between the two
		_inside(a.kind)
		return
	near("inhale clock", sw.fx.clock, b.f(CLOCK), at)


func _specks(a: Read, b: Read, at: String) -> void:
	var place := b.v(0x100)
	var sw := FxInhale.Swirl.new(func() -> Transform3D: return Transform3D(Basis.IDENTITY, place), Callable(), GameRng.seeded(0))
	sw.fx.radius = a.f(0x128)
	sw.fx.pull = a.f(0x12c)
	sw.fx.spread = a.f(0x130)
	sw.fx.turn = a.basis(0xc0)
	check(a.b.decode_s32(0x13c) == sw.fx.parts.size(), "inhale count", at)
	var n := -1
	for i in sw.fx.parts.size():
		var p: Dictionary = sw.fx.parts[i]
		var s := i * STATE_SIZE
		p.awake = a.data[0][i * RECORD_SIZE + R_SHOWN] != 0
		p.centre = vec(a.data[1], s)
		p.r = a.data[1].decode_float(s + 0x10)
		p.a = a.data[1].decode_float(s + 0x14)
		p.b = a.data[1].decode_float(s + 0x18)
		p.age = a.data[1].decode_float(s + 0x1c)
		if n < 0 and p.awake and b.data[0][i * RECORD_SIZE + R_SHOWN] != 0:
			n = _steps(a.kind, p.age, b.data[1].decode_float(s + 0x1c))
	if n <= 0:
		return
	var held := sw.fx.parts.map(func(p: Dictionary) -> bool: return p.awake)
	_run(sw, n)
	for i in sw.fx.parts.size():
		var p: Dictionary = sw.fx.parts[i]
		var s := i * STATE_SIZE
		if not held[i] or b.data[1].decode_float(s + 0x1c) < float(p.age) - 0.5:    # asleep, or woken again between the reads
			continue
		check(p.awake == (b.data[0][i * RECORD_SIZE + R_SHOWN] != 0), "inhale speck awake", at)
		near("inhale speck radius", p.r, b.data[1].decode_float(s + 0x10), at)
		near("inhale speck turn", p.b, b.data[1].decode_float(s + 0x18), at)
		near("inhale speck alpha", p.alpha, b.data[0].decode_float(i * RECORD_SIZE + R_COLOUR + 12), at)
		near3("inhale speck place", p.pos, vec(b.data[0], i * RECORD_SIZE), at)
	for i in sw.fx.parts.size():                               # those the loop left out: woken again between the reads, or asleep
		var p: Dictionary = sw.fx.parts[i]
		p.awake = held[i] and p.awake and float(p.age) - 0.5 <= b.data[1].decode_float(i * STATE_SIZE + 0x1c)
	sw.fx.colour = b.colour(0x110)
	sw.fx.size = b.f(0x134)
	_drawn(sw, b, at, range(sw.fx.parts.size()).filter(func(i: int) -> bool: return sw.fx.parts[i].awake))


func _cone(a: Read, b: Read, at: String) -> void:
	var n := _steps(a.kind, a.f(CLOCK), b.f(CLOCK), -1.0)
	if n <= 0:
		return
	var p := EffectObjects.Piece.new()
	p.down = a.kind.ends_with("down")
	p.whole = a.kind.begins_with("cone")
	p.xf = Transform3D(a.basis(0x80), a.v(0xb0))
	p.colour = a.colour(0xc0)
	p.radius = a.f(0xd8)
	p.growth = a.f(0xdc)
	p.speed = a.f(0xe0)
	p.thick = a.f(0xe4)
	p.total = a.f(0xe8)
	EffectObjects.piece_init(p)
	p.left = a.f(CLOCK)
	for i in n:
		EffectObjects.piece_step(p)
	near("cone radius", p.radius, b.f(0xd8), at)
	near3("cone place", p.xf.origin, b.v(0xb0), at)
	for i in EffectObjects.FAN:
		near("cone alpha", p.alpha[i], b.data[0].decode_float(i * VERTEX + 0x2c), at)
		near3("cone vertex", p.pos[i], vec(b.data[0], i * VERTEX + 0x10), at)
	p.sprite = a.b[H_SHEET]                                    # `_fields` holds it and the ALPHA to the call
	var w := FxShapes.Wave.new(Callable(), p, a.u(BLEND))
	w.pieces = [p]
	_drawn(w, b, at)


func _sweat(a: Read, b: Read, at: String) -> void:
	var n := _steps(a.kind, a.f(CLOCK), b.f(CLOCK), -1.0)
	if n <= 0:
		return
	var t := FxSweat.new(Callable(), Vector3.ZERO, Color.WHITE, a.f(0x80), a.f(0x88))
	t.left = a.f(CLOCK)
	for i in FxSweat.COUNT:
		var o := 0x30 * i
		t.at.append(a.v(0x90 + o))
		t.v.append(a.v(0xa0 + o))
		t.lives.append(a.f(0xb0 + o))
		t.totals.append(a.f(0xb4 + o))
	_run(t, n)
	for i in FxSweat.COUNT:
		var o := 0x30 * i
		near3("sweat place", t.at[i], b.v(0x90 + o), at)
		near3("sweat speed", t.v[i], b.v(0xa0 + o), at)
		near("sweat life", t.lives[i], b.f(0xb0 + o), at)


func _pillar(a: Read, b: Read, at: String) -> void:
	var n := _steps(a.kind, a.f(CLOCK), b.f(CLOCK), -1.0)
	if n <= 0:
		return
	var t := FxShapes.Pillar.new()
	t.polar = a.kind == "pillar_polar"
	t.colour = a.colour(0xc0)
	t.height = a.f(0xd0)
	t.rise = a.f(0xd4)
	t.far = a.f(0xd8)
	t.spread = a.f(0xdc)
	t.base = a.f(0xe0)
	t.widen = a.f(0xe4)
	t.life = a.f(0xec)
	t.left = a.f(CLOCK)
	t.turn = a.f(0xe8)
	_run(t, n)
	near("pillar height", t.height, b.f(0xd0), at)
	near("pillar far radius", t.far, b.f(0xd8), at)
	near("pillar base radius", t.base, b.f(0xe0), at)
	for i in FxShapes.Pillar.PAIRS:
		var low := vec(b.data[0], 2 * i * VERTEX + 0x10)
		var high := vec(b.data[0], (2 * i + 1) * VERTEX + 0x10)
		var sc := VuTrig.sincos(b.f(0xe8) + i * FxShapes.Pillar.STEP)
		near3("pillar low vertex", Vector3(0.0, t.base * sc.y, t.base * sc.x), low, at, PILLAR_EPS)
		near3("pillar high vertex", Vector3(high.x, t.far * sc.y, t.far * sc.x), high, at, PILLAR_EPS)
		check(absf(high.x - t.height) <= absf(t.height) * FxShapes.Pillar.JITTER * 0.5 + EPS, "pillar jitter", at)
		near("pillar alpha", t.tones[2 * i].a, b.data[0].decode_float(2 * i * VERTEX + 0x2c), at)
	var like := FxShapes.Pillar.new()                          # its init makes the UVs and the frame
	like.polar = t.polar
	like.bone = func() -> Transform3D: return Transform3D(Basis.IDENTITY, a.v(0xb0))
	ground = a.f(0xb4)
	like.start(_host())
	t.uvs = like.uvs
	t.sheet = a.b[H_SHEET]
	t.blend = a.u(BLEND)
	t.points.clear()
	for i in FxShapes.Pillar.PAIRS:                            # the turn and the heights are drawn
		var sc := VuTrig.sincos(b.f(0xe8) + i * FxShapes.Pillar.STEP)
		t.points.append(like.frame * Vector3(0.0, t.base * sc.y, t.base * sc.x))
		t.points.append(like.frame * Vector3(b.data[0].decode_float((2 * i + 1) * VERTEX + V_POS), t.far * sc.y, t.far * sc.x))
	_drawn(t, b, at, [0], PILLAR_EPS)


func _rock(a: Read, b: Read, at: String) -> void:
	var n := _steps(a.kind, a.f(CLOCK), b.f(CLOCK), -1.0)
	if n <= 0:
		return
	var bounced := a.f(0xe4) != b.f(0xe4)
	if bounced and n > 1:
		_count("rock: a bounce between two updates")
		return
	ground = b.f(RECORD + 4) - a.f(0xe0) if bounced else NO_FLOOR
	var h := _host()
	var t := FxRocks.new(Callable(), 0.0, 0.0, 0.0, a.colour(0xd0))
	var r := FxRocks.Rock.new(a.v(RECORD), a.v(0xc0), a.f(0xe0), a.f(CLOCK), h.rng)
	r.spin = a.f(0xe4)
	r.turn = a.f(RECORD + R_TURN)
	r.half = a.f(RECORD + R_HALF)
	for i in n:
		t._fly(h, r, 1.0)
	near("rock spin", r.spin, b.f(0xe4), at)
	near("rock turn", r.turn, b.f(RECORD + R_TURN), at)
	near("rock alpha", r.alpha, b.f(RECORD + R_COLOUR + 12), at)
	if not bounced and r.alpha > 0.0:
		t.rocks = [r]
		_drawn(t, b, at)
	if bounced:                                             # its direction is drawn
		near("rock bounce speed", r.v.length(), b.v(0xc0).length(), at)
		near("rock bounce height", r.at.y, b.f(RECORD + 4), at)
		return
	near3("rock place", r.at, b.v(RECORD), at)
	near3("rock speed", r.v, b.v(0xc0), at)


func _dust(a: Read, b: Read, at: String) -> void:
	var n := roundi((b.f(RECORD + R_HALF) - a.f(RECORD + R_HALF)) / FxRocks.Dust.GROW)
	if n < 1 or n > MAX_STEPS:
		_count("rock dust: clock off the frame")
		return
	for i in FxRocks.Dust.PER_CHILD:
		var r := RECORD + RECORD_SIZE * i
		var free := maxf(a.f(r + R_VEL + 4) - FxRocks.Dust.FALL, FxRocks.Dust.FALL_MAX) * FxRocks.Dust.DRAG
		var speed := b.f(r + R_VEL + 4)                         # its floor rises with its size, so it may turn down too
		var bounced := absf(speed - free * FxRocks.Dust.BOUNCE) < absf(speed - free)
		if bounced and n > 1:
			_count("rock dust: a bounce between two updates")
			continue
		ground = b.f(r + 4) - b.f(RECORD + R_HALF) if bounced else NO_FLOOR
		var t := FxRocks.Dust.new(Callable(), a.f(RECORD + R_HALF), 0.0, 60.0, Color.WHITE)
		for k in FxRocks.Dust.COUNT:
			t.at.append(a.v(r))
			t.v.append(a.v(r + R_VEL))
			t.turns.append(0.0)
		_run(t, n)
		if n > 1 and absf(t.v[0].y - speed) > EPS:
			_count("rock dust: a bounce between two updates")
			continue
		near3("rock dust place", t.at[0], b.v(r), at)
		near3("rock dust speed", t.v[0], b.v(r + R_VEL), at)
		if bounced:
			_count("rock dust: a bounce")
	_dust_drawn(b, at)


## The clock is the parent task's: the alpha gives what is left of the life, that the cell.
func _dust_drawn(b: Read, at: String) -> void:
	var t := FxRocks.Dust.new(Callable(), b.f(RECORD + R_HALF), 0.0, 60.0, Color.WHITE)
	var tone := b.colour(RECORD + R_COLOUR)
	t.colour = Color(tone.r, tone.g, tone.b, 1.0)
	t.alpha = tone.a
	t.cell = b.b.decode_u16(RECORD + S_CELL)
	var gone := (1.0 - asin(clampf(tone.a, 0.0, 1.0)) / TAU * 4.0) * 31.0
	check(absf(gone - t.cell - 0.5) < 0.5 + 1e-2, "rock dust cell", "%s: %f, the game %d" % [at, gone, t.cell])
	for i in FxRocks.Dust.COUNT:
		var r := RECORD + RECORD_SIZE * (i % FxRocks.Dust.PER_CHILD)
		t.at.append(b.v(r))
		t.v.append(b.v(r + R_VEL))
		t.turns.append(b.f(r + R_TURN))
	var out := FxDraw.new()
	out.begin(Transform3D(Basis.IDENTITY, t.at[0] + Vector3(0.0, 0.0, 20.0)))
	t.draw(out)
	var game := _game_items(b, range(FxRocks.Dust.PER_CHILD))
	for i in game.size():
		_same_item("rock dust", out.items[i], game[i], at)


## 6027's drop: the speed counts its updates in the air, the size those on the floor.  The alpha is the draws' (the camera's distance), so
## taken from the later read.
func _tear(a: Read, b: Read, at: String) -> void:
	var fallen := roundi((a.f(0x64) - b.f(0x64)) / FxTear.GRAVITY)
	var lain := roundi((b.f(0x88) - a.f(0x88)) / FxTear.SPREAD)
	if fallen + lain < 1 or fallen + lain > MAX_STEPS:
		_count("tear: no update between the reads" if fallen + lain == 0 else "tear: clock off the frame")
		return
	var lands := a.b[0x94] == 0 and b.b[0x94] == 1
	var t := FxTear.new(a.v(0x50), a.colour(0x70), a.u(0x80), a.f(0x88), a.f(0x90))
	t.v = a.v(0x60)
	t.tail = a.f(0x8c)
	t.down = a.b[0x94] == 1
	ground = b.f(0x54) if lands else NO_FLOOR
	_run(t, fallen + lain)
	near3("tear place", t.at, b.v(0x50), at)
	near3("tear speed", t.v, b.v(0x60), at)
	near("tear size", t.size, b.f(0x88), at)
	near("tear tail", t.tail, b.f(0x8c), at)
	check(int(t.down) == b.b[0x94], "tear on the floor", at)
	check(b.f(0x7c) <= a.f(0x7c), "tear alpha only falls", at)
	if lands:
		_count("tear: lands")


func _stain(a: Read, b: Read, at: String) -> void:
	var n := _steps(a.kind, a.f(CLOCK), b.f(CLOCK), -1.0)
	if n <= 0:
		return
	var t := FxTear.Stain.new(a.v(0xb0) - Vector3(0.0, FxTear.Stain.LIFT, 0.0), a.f(0xd0), a.colour(0xc0), a.u(BLEND))
	t.left = a.f(CLOCK)
	_run(t, n)
	near("stain size", t.size, b.f(0xd0), at)
	near("stain alpha", t.alpha, b.data[0].decode_float(V_COLOUR + 12), at)
	_drawn(t, b, at)


## A smoke on (FUN_002a2990); the wind it takes is not in the capture: its speed's share of it is what the game's has over the port's, up to
## WIND_MOST, so a pair more than an update apart is looked at only when it has none.
const WIND_MOST := 0.05                 # metres a frame: a hit's blast on the smokes beside it reaches 0.025

func _smoke(a: Read, b: Read, at: String) -> void:
	var n := _steps("smoke", a.f(CLOCK), b.f(CLOCK), -1.0)
	if n <= 0 or a.kind.ends_with("_wet"):
		return
	if a.b[STATE] == 0:                                        # an animal's: the stage makes it after the effects' pass
		_count("smoke: read before its init")
		return
	if a.v(RECORD) == b.v(RECORD):
		_inside("smoke")
		return
	var fx := FighterFx.new({})
	var sm := {p = a.v(RECORD), v = a.v(0xd0), size = a.f(0xf8), base = 0.0, grow = a.f(0xfc), life = a.f(CLOCK), life0 = a.f(0x104),
			turn = a.f(RECORD + R_TURN), spin = a.f(0x100), colour = a.colour(0xe0), alpha = 0.0, wet = false}
	for i in n:
		fx._smoke_step(sm, func(_x: float, _z: float) -> Vector2: return Vector2(NO_FLOOR, 0.0), null)
	if sm.life != b.f(CLOCK) or absf(sm.alpha - b.f(RECORD + R_COLOUR + 12)) > EPS:
		_inside("smoke")
		return
	var gust := b.v(0xd0) - (sm.v as Vector3)
	check(gust.length() < WIND_MOST, "smoke wind", "%s: %s" % [at, gust])
	if gust.length() > EPS:
		_count("smoke: in the wind")
		if n > 1:
			return
	sm.p += gust
	var rest := b.f(RECORD + 4)
	if rest > sm.p.y + EPS:                                    # held above its floor
		_count("smoke: on the floor")
		sm.p.y = rest
	var level := Vector3(1, 0, 1)
	var behind := (b.v(RECORD) - (sm.p as Vector3)) * level
	if n == 1 and (behind - b.v(0xd0) * level).length() < 0.1 * (b.v(0xd0) * level).length():        # `a`'s place is one update older than its clock
		_inside("smoke")
		return
	near3("smoke place", sm.p, b.v(RECORD), at)
	near("smoke size", sm.half, b.f(RECORD + R_HALF), at)
	near("smoke turn", sm.turn, b.f(RECORD + R_TURN), at)


const LAVA_LEVEL := 0x54                # the lava task's start height is its place's y
const LAVA_DONE := 0x74                 # a byte a slot
const LAVA_BEGUN := 0x4f                # a sprite's
const FLAME_AGES := 0xe8
const SMOKE_AGES := 0xf4
const SMOKE_LIFE := 0x108


## The lava's splash (stage 0x11): a slot gives its two flames and its smoke in the update its done byte turns on.
func _lava(a: Read, b: Read, all_b: Dictionary, at: String) -> void:
	near("lava height", a.f(LAVA_LEVEL), b.f(LAVA_LEVEL), at)
	for i in FxLava.SLOTS.size():
		check(a.b[LAVA_DONE + i] <= b.b[LAVA_DONE + i], "lava: a slot stays done", at)
	_lava_seen(all_b)
	check(lava_made.size() <= 3 * lava_done, "lava: no task before its slot", "%s: %d for %d slots" % [at, lava_made.size(), lava_done])


## A flame first read stands on a slot of its splash in the fallen fighter's matrices of the frame that made it (its own, or the array
## before when the pose has moved on), and the splash's height is that of slot 2 in the frame of its first flames.
func _lava_place(r: Read, frame: Dictionary, reads: Dictionary) -> void:
	if r.kind == "lava":
		var flames := reads.values().filter(func(x: Read) -> bool: return x.kind == "lava_flame")
		if flames.is_empty():
			_count("lava: first seen without its flames")
		else:
			check(flames.any(func(x: Read) -> bool: return x.f(0xc4) == r.f(LAVA_LEVEL)), "lava: a flame at the splash's own height", "frame %d" % r.frame)
	if r.kind != "lava_flame":
		return
	if r.f(CLOCK) > 2.0:
		_count("lava_flame: first read updates later")
		return
	var at := r.v(0xc0)
	var on := false
	for array: String in ["now", "before"]:
		for side in 2:
			var m := Marshalls.base64_to_raw(frame["mats"][array][side])
			on = on or FxLava.SLOTS.any(func(slot: int) -> bool: return (vec(m, slot * SLOT_SIZE + 0x30) - at).length() < PLACE_EPS)
	check(on, "lava_flame on a slot of its splash", "frame %d: %s" % [r.frame, at])


func _lava_seen(reads: Dictionary) -> void:
	for r: Read in reads.values():
		if r.kind == "lava":
			lava_done = maxi(lava_done, range(FxLava.SLOTS.size()).filter(func(i: int) -> bool: return r.b[LAVA_DONE + i] != 0).size())
		elif r.kind.begins_with("lava_"):
			lava_made[r.u(SERIAL)] = true


func _lava_sprites(a: Read, b: Read, at: String) -> void:
	var n := _steps(a.kind, a.f(CLOCK), b.f(CLOCK))
	if n <= 0:
		return
	var flame := a.kind == "lava_flame"
	var ages := FLAME_AGES if flame else SMOKE_AGES
	var t: FxLava.Sprites
	if flame:
		t = FxLava.Flame.new(a.v(0xc0), a.colour(0xd0), a.u(0xe0))
	else:
		t = FxLava.Smoke.new(a.v(0xc0), a.f(SMOKE_LIFE))
		check(a.colour(0xd0).is_equal_approx(FxLava.SMOKE_FROM) and a.colour(0xe0).is_equal_approx(FxLava.SMOKE_TO), "lava smoke colours", at)
		check(a.u(0xf0) == t.blend, "lava smoke ALPHA", at)
		check(a.f(SMOKE_LIFE) >= FxLava.SMOKE_LIFE and a.f(SMOKE_LIFE) < FxLava.SMOKE_LIFE + FxLava.SMOKE_SPREAD, "lava smoke life", at)
	t.serial = a.u(SERIAL)
	t.clock = a.f(CLOCK)
	for i in FxLava.COUNT:
		var r := i * RECORD_SIZE
		var bit := FxLava.Bit.new()
		bit.pos = vec(a.data[0], r)
		bit.half = Vector2(a.data[0].decode_float(r + R_HALF), a.data[0].decode_float(r + R_HALF + 4))
		bit.colour = colour_of(a.data[0], r + R_COLOUR)
		bit.cell = a.data[0].decode_u16(r + S_CELL)
		bit.flips = a.data[0][r + S_FLIP]
		bit.depth = a.data[0].decode_float(r + S_Z)
		bit.age = a.f(ages + 4 * i)
		bit.begun = a.data[0][r + LAVA_BEGUN] != 0
		bit.shown = a.data[0][r + R_SHOWN] != 0
		if not flame:
			near("lava smoke Z scale", t.serial % 10 * FxLava.Smoke.DEPTH_TASK + 1.0 + i * FxLava.Smoke.DEPTH_STEP, bit.depth, at)
		t.bits.append(bit)
	var old := t.bits.map(func(x: FxLava.Bit) -> bool: return x.begun)
	_run(t, n)
	near("%s clock" % a.kind, t.clock, b.f(CLOCK), at)
	var picks := []
	var kept: Array[FxLava.Bit] = []
	for i in FxLava.COUNT:
		var r := i * RECORD_SIZE
		var bit := t.bits[i]
		check(bit.begun == (b.data[0][r + LAVA_BEGUN] != 0), "%s: a sprite's start" % a.kind, "%s sprite %d" % [at, i])
		check(bit.shown == (b.data[0][r + R_SHOWN] != 0), "%s: a sprite shown" % a.kind, "%s sprite %d" % [at, i])
		if not bit.shown or b.data[0][r + R_SHOWN] == 0:
			continue
		var place := vec(b.data[0], r)
		near("%s age" % a.kind, bit.age, b.f(ages + 4 * i), at)
		near("%s height" % a.kind, bit.pos.y, place.y, at)
		if flame or old[i]:                                      # a smoke's start is drawn by libc `rand`
			near3("%s place" % a.kind, bit.pos, place, at)
			picks.append(i)
			kept.append(bit)
		else:
			check(maxf(absf(place.x - t.at.x), absf(place.z - t.at.z)) <= 0.5 * (1.0 + n * FxLava.Smoke.DRIFT) + EPS, "lava_smoke start", at)
			_count("lava_smoke: a sprite's start")
	t.bits = kept
	if not picks.is_empty():
		_drawn(t, b, at, picks)


## Did only some of the smokes run between the reads?  Then one of the frames was read inside the tasks' pass.
func _smokes_split(reads: Dictionary, next: Dictionary) -> bool:
	var ran := {}
	for key: String in reads:
		var a: Read = reads[key]
		var b: Read = next.get(key)
		if b and a.kind.begins_with("smoke_") and a.b[STATE] != 0 and 0.0 < a.f(CLOCK):
			ran[a.f(CLOCK) - b.f(CLOCK)] = true
	return ran.size() > 1


## The smokes a frame's dust tasks made (`old`: the reads of the frame before): a new one's start +0xc0 and size (its growth / FighterFx.GROWTH) are
## the constructor's, its speed that of its first update, which runs in the pass that makes it (its clock is one below its life).  In the
## air (6017, 6019) it starts at the bone itself, else over the bone's place on the floor.
func _births(frame: Dictionary, now: Dictionary, old: Dictionary) -> void:
	var makers: Array = now.values().filter(func(r: Read) -> bool: return r.kind.begins_with("dust"))
	if makers.is_empty():
		return
	var mats := {}
	for array: String in ["now", "before"]:
		mats[array] = [0, 1].map(func(s: int) -> PackedByteArray: return Marshalls.base64_to_raw(frame["mats"][array][s]))
	for key: String in now:
		var r: Read = now[key]
		if not r.kind.begins_with("smoke_") or old.has(key) or r.kind.ends_with("_wet"):
			continue
		if r.f(CLOCK) != r.f(0x104) - 1.0:                         # not run yet, or an update later
			_count("smoke: first read off its first update")
			continue
		for m: Read in makers:
			if m.kind == "dust_line" and m.f(0x6c) == r.f(0x104):      # 6026's call: both its bones are one
				check(Vector2(r.f(0xd0), r.f(0xd8)) != Vector2.ZERO, "dust_line: makes no smoke", "frame %d" % r.frame)
		var why := ""
		var least := INF
		for m: Read in makers:                                     # the two rings of a command stand on one bone
			for side in 2:
				var off := _born(m, r, mats.now[side], mats.before[side])
				if off < least:
					least = off
					why = m.kind
		if why == "":
			_count("smoke: of no dust task on the frame's matrices")          # another effect's, or a task that ended in the frame
			continue
		check(least <= BORN_EPS, "%s: its smoke's speed" % why, "frame %d: %f of it off" % [r.frame, least])


const BORN_EPS := 2e-3


## A burst of a body's impact (FUN_0027f588): the row by the record's +0xde, its data the eight records and the eight speeds, w the counter.
const BURST_ROWS := {0: HitBurst.DUST, 8: HitBurst.FLASH, 9: HitBurst.FLASH_SMOKE}
const BURST_WORDS := HitBurst.DRAWS * HitBurst.GROUND_COUNT
const MT_SEARCH := 12000                                   # words looked through: the game's wait for the next frame draws them too
const MT_BACK := 6                                         # frames looked back


func _burst_of(r: Read) -> HitBurst:
	var t := HitBurst.new(GameRng.seeded(1), BURST_ROWS[r.b.decode_s16(0xde)], Vector3.ZERO, 1.0, 1.0)
	t.alpha = r.f(0xe0)
	t.half = r.data[0].decode_float(R_HALF)
	t.scale = r.data[0].decode_float(S_SCALE)
	for i in HitBurst.GROUND_COUNT:
		var o := RECORD_SIZE * i
		t.at[i] = vec(r.data[0], o)
		t.v[i] = vec(r.data[1], 16 * i)
		t.counters[i] = r.data[1].decode_float(16 * i + 12)
		t.cells[i] = r.data[0].decode_u16(o + S_CELL)
		t.flips[i] = r.data[0][o + S_FLIP]
	return t


func _impact(a: Read, b: Read, at: String) -> void:
	var t := _burst_of(a)
	var n := roundi((a.f(0xe0) - b.f(0xe0)) / float(t.row.fade))
	var w := roundi((b.data[1].decode_float(12) - a.data[1].decode_float(12)) / float(t.row.rate))
	if n != w or n > MAX_STEPS:
		_inside(a.kind)
		return
	if n == 0:
		_count("impact: no update between the reads")
	_run(t, n)
	var like := _burst_of(b)
	near("impact alpha", t.alpha, like.alpha, at)
	near("impact size", t.half * t.scale, like.half * like.scale, at)
	for i in t.at.size():
		near3("impact place", t.at[i], like.at[i], at)
		near3("impact speed", t.v[i], like.v[i], at)
		near("impact counter", t.counters[i], like.counters[i], at)
		check(t.cells[i] == like.cells[i], "impact cell", "%s: %d, the game %d" % [at, t.cells[i], like.cells[i]])
	_drawn(t, b, at, range(HitBurst.GROUND_COUNT))


## The bursts `made` first read in the frame `i`: each is the port's from some word of MT19937 after the state read in a frame before (a
## state read while the generator renewed its words finds none), all of a call's in the port's order, one behind the other; their point is
## the root's on the matrices the script saw, or the weapon tip's.
func _impacts(calls: Array, frames: Array, i: int, made: Array) -> void:
	if made.is_empty():
		return
	var left := made.duplicate()
	for k in range(1, mini(i, MT_BACK) + 1):
		var g := GameRng.seeded(1)
		var words := Marshalls.base64_to_raw(frames[i - k]["mt"][0])
		for w in GameRng.MT_N:
			g.mt[w] = words.decode_u32(4 * w)
		g.mti = int(frames[i - k]["mt"][1])
		var raw := PackedInt64Array()
		var h := g.copy()
		for w in MT_SEARCH:
			raw.append(h.mt_int())
		var found := []                                      # [word, row, half]
		for r: Read in left.duplicate():
			var o := _burst_word(raw, _burst_of(r))
			if o >= 0:
				left.erase(r)
				h = g.copy()
				for w in o:
					h.mt_int()
				found.append(_impact_born(h, r, frames[i], int(frames[i]["counter"]) - int(frames[i - 1]["counter"])) + [o])
		if found.size() == made.size():
			_impact_order(calls, found, frames[i])
		if left.is_empty():
			return
	for r: Read in left:
		_count("impact: not from the words after the frames before")


## The port's burst from the generator `h` is the read `r`, `apart` frames after the one before.  [row, half size].
func _impact_born(h: GameRng, r: Read, now: Dictionary, apart: int) -> Array:
	var like := _burst_of(r)
	var row: int = BURST_ROWS[r.b.decode_s16(0xde)]
	var t := HitBurst.new(h, row, Vector3.ZERO, like.half / float(HitBurst.ROWS[row].half), r.f(0xbc) / float(HitBurst.ROWS[row].ring))
	var age := roundi((t.alpha - like.alpha) / float(t.row.fade))
	_run(t, age)
	var at := "frame %d row %d" % [r.frame, row]
	var point := like.at[0] - t.at[0]
	for i in t.at.size():
		near3("impact born with the speed", t.v[i], like.v[i], at)
		near3("impact born about its point", t.at[i] + point, like.at[i], at)
	if now["clean"] and apart == 1 and age <= 1:
		var spots: Array = []
		for array: String in ["now", "before"]:
			for s in 2:
				var m := Marshalls.base64_to_raw(now["mats"][array][s])
				spots.append(vec(m, BodyImpact.ROOT * SLOT_SIZE + 0x30))
				spots.append(_tip(m, int(now["ids"][s][1])))
		check(spots.any(func(p: Vector3) -> bool: return Vector2(p.x - point.x, p.z - point.z).length() < PLACE_EPS), "impact at a root or a tip",
				"%s: %s, %s" % [at, point, spots])
	return [row, like.half]


## The tip 0x103 (StagePush.tip_of) of the weapon of layer id `id` on a matrix array.
static func _tip(m: PackedByteArray, id: int) -> Vector3:
	for e: Array in StagePush.TIPS_SET:
		if e[0] == 0 and e[1] == mini(id, 0x30):
			var o := 23 * SLOT_SIZE
			return vec(m, o + 0x30) + vec(m, o) * float(e[2]) + vec(m, o + 0x10) * float(e[3]) + vec(m, o + 0x20) * float(e[4])
	return vec(m, 23 * SLOT_SIZE + 0x30)


## The first of `raw`'s words from which `like`'s eight flips come and its first particle flies its way, -1.
func _burst_word(raw: PackedInt64Array, like: HitBurst) -> int:
	for o in raw.size() - BURST_WORDS:
		if raw[o] & 3 == like.flips[0] and raw[o + 9] & 3 == like.flips[1] and raw[o + 18] & 3 == like.flips[2]:
			if range(3, HitBurst.GROUND_COUNT).all(func(i: int) -> bool: return raw[o + 9 * i] & 3 == like.flips[i]):
				var speeds := range(HitBurst.GROUND_COUNT).all(func(i: int) -> bool:
					var u := float(raw[o + 9 * i + 8] & 0x7fffff) * GameRng.F23 * float(like.row.speed) * like.half / float(like.row.half)
					var v := like.v[i] - like.rise * roundi((float(like.row.alpha) - like.alpha) / float(like.row.fade))
					return absf(v.length() - u) < 1e-5)
				if speeds:
					return o
	return -1


## The frame's bursts in the order of their words split into the port's bursts for the forced calls.
func _impact_order(calls: Array, found: Array, now: Dictionary) -> void:
	found.sort_custom(func(a: Array, b: Array) -> bool: return a[2] < b[2])
	var game := found.map(func(e: Array) -> String: return "%d %.4f" % [e[0], e[1]])
	var kinds := {}
	for call: Array in calls:
		for side in 2:
			var h := _host()
			BodyImpact.command(h, PackedInt32Array(call), Vector3.ZERO, int(now["ids"][side][1]), BodyImpact.Reach.new())
			kinds[h.groups[CommandFx.SHARED].map(func(t: HitBurst) -> String: return "%d %.4f" % [HitBurst.ROWS.find_key(t.row), t.half])] = call
	check(_splits(game, kinds.keys()), "impact rows and sizes a call", "frame %d: %s of %s" % [now["counter"], game, kinds.keys()])
	for i in range(1, found.size()):
		check(found[i][2] == found[i - 1][2] + BURST_WORDS, "impact bursts one behind the other", "frame %d: %s" % [now["counter"], found])


func _splits(what: Array, parts: Array) -> bool:
	return what.is_empty() or parts.any(func(p: Array) -> bool:
		return not p.is_empty() and what.slice(0, p.size()) == p and _splits(what.slice(p.size()), parts))


## How far the smoke `r` is from the speed of one that the dust task `m` makes on these matrices of a fighter, its share; INF when it starts elsewhere.
func _born(m: Read, r: Read, now: PackedByteArray, before: PackedByteArray) -> float:
	var ring := m.kind.begins_with("dust_ring")
	var air := m.kind.ends_with("_air")
	var slot := _slot(m, 0x90 if ring else 0x78)
	if slot < 0 or m.kind == "dust_line" or m.f(0x80 if ring else 0x6c) != r.f(0x104):
		return INF
	var p := vec(now, slot * SLOT_SIZE + 0x30)
	var q := vec(before, slot * SLOT_SIZE + 0x30)
	if ring or not air:
		return _born_at(m, r, p, q, vec(now, slot * SLOT_SIZE))
	var least := INF
	for ends: Array in [[p, q], [Vector3(p.x, q.y, p.z), q], [p, Vector3(q.x, p.y, q.z)]]:       # no floor under one: the other's height
		least = minf(least, _born_at(m, r, ends[0], ends[1], vec(now, slot * SLOT_SIZE)))
	return least


func _born_at(m: Read, r: Read, p: Vector3, q: Vector3, axis: Vector3) -> float:
	var ring := m.kind.begins_with("dust_ring")
	var air := m.kind.ends_with("_air")
	var flat := Vector3.ONE if air else Vector3(1, 0, 1)
	var size := r.f(0xfc) / FighterFx.GROWTH
	if not air and r.f(0xc4) <= 0.0:                             # a step's own: it starts on the floor (0 and -0.02 here), not over it
		return INF
	var from := (r.v(0xc0) - p) * flat
	var push := 0.0
	if ring:
		if from.length() > PLACE_EPS:
			return INF
		push = m.f(0x7c) * (FighterFx.RING_SHRINK - size / m.f(0x78))
	else:
		var way := (q - p) * flat
		var d := way.normalized()
		var along := from.dot(d)
		if along < -PLACE_EPS or along > way.length() + PLACE_EPS or (from - d * along).length() > PLACE_EPS:
			return INF
		push = (d + axis * FighterFx.DIR).length() * size
	var want := minf(push * 0.5, size * 0.5) * FighterFx.DRAG
	return absf(Vector2(r.v(0xd0).x, r.v(0xd0).z).length() - want) / want


func _mesh(a: Read, b: Read, at: String) -> void:
	var n := _steps(a.kind, a.f(CLOCK), b.f(CLOCK), -1.0)
	if n <= 0:
		return
	if a.f(0xe4) != b.f(0xe4):
		_count("mesh piece: a bounce")                             # its height is drawn
		return
	var s := EffectObjects.Spark.new()
	s.pos = vec(a.data[0], 0)
	s.vel = a.v(0xc0)
	s.size = a.f(0xe0)
	s.rate = a.f(0xe4)
	s.turn = a.data[0].decode_float(R_TURN)
	s.left = a.f(CLOCK)
	for i in n:
		EffectObjects.step_spark(GameRng.seeded(0), s, func(_x: float, _z: float) -> Vector2: return Vector2(NO_FLOOR, 0.0))
	near3("mesh piece place", s.pos, vec(b.data[0], 0), at)
	near3("mesh piece speed", s.vel, b.v(0xc0), at)
	near("mesh piece turn", s.turn, b.data[0].decode_float(R_TURN), at)
	var t := FxShapes.SparkMesh.new(Callable(), Color.WHITE, a.u(BLEND), 0.0, 0.0, 0.0)
	s.cell = a.b.decode_u16(RECORD + S_CELL)
	s.colour = a.colour(RECORD + R_COLOUR)                     # fades below; its call's own
	t.sparks = [s]
	_drawn(t, b, at)


## Where a task's own point lies at its first update: [kind, the point's offset, the array it is read from, its clock].
const PLACES := {star = [0xd0, "before", CLOCK, 1.0], blast_burst = [0xc0, "before", 0, 0.0], sweat = [0x50, "now", 0, 0.0],
	warp_lens = [0xc0, "before", 0, 0.0], aura = [0x50, "now", 0, 0.0], mist = [0x50, "now", 0, 0.0]}


func _place(r: Read, frame: Dictionary, after: Dictionary) -> void:
	if not PLACES.has(r.kind) or not frame["clean"]:
		return
	var how: Array = PLACES[r.kind]
	var at := r.v(how[0])
	if at == Vector3.ZERO or how[2] and r.f(how[2]) != how[3] or r.kind == "blast_burst" and r.b.decode_u16(0x58) == 0:
		return
	var found := {}                                         # array -> the side whose matrix it is
	for array: String in ["now", "before"]:
		for side in 2:
			var m := Marshalls.base64_to_raw(frame["mats"][array][side])
			for slot in SLOTS:
				if (vec(m, slot * SLOT_SIZE + 0x30) - at).length() < PLACE_EPS:
					found[array] = side
					break
	if found.is_empty():                                    # read frames later, or with the matrices of another frame
		_count("%s: first seen on no matrix of the frame" % r.kind)
	elif how[1] == "before" and not found.has("before") and frame["motions"][found["now"]] != after["motions"][found["now"]]:
		_count("%s on the matrices now: a script after the pose" % r.kind)    # a hit reaction's: channel 0 moves on a frame later
	else:
		check(found.has(how[1]), "%s on the matrices %s" % [r.kind, how[1]], "frame %d: %s" % [r.frame, found])


const WAVE_HIT_LIFE := 180.0                                # 6001's only call


## A wave of 6000 / 6001, first read after some updates, flies straight along its axis x: taken back by them it stands on a slot of the
## matrices of the frame its init ran in, where that frame is in the capture.
func _wave_place(r: Read, frames: Array, i: int) -> void:
	if not (r.kind.begins_with("cone") or r.kind.begins_with("flame") and r.f(0xe8) == WAVE_HIT_LIFE):
		return
	var n := roundi(r.f(0xe8) - r.f(CLOCK))
	var born := i - n + 1
	if n < 1 or born < 0 or int(frames[i]["counter"]) - int(frames[born]["counter"]) != n - 1:
		return
	if frames.slice(born, i + 1).any(func(f: Dictionary) -> bool: return not f["clean"]):
		return                                                     # the game ran on within one of the reads
	var at := r.v(0xb0) - r.v(0x80) * r.f(0xe0) * n
	check(_on_slot(frames[born], at), "%s on the matrices now" % r.kind, "frame %d: %s" % [r.frame, at])


func _on_slot(frame: Dictionary, at: Vector3) -> bool:
	for side in 2:
		var m := Marshalls.base64_to_raw(frame["mats"]["now"][side])
		for slot in SLOTS:
			if (vec(m, slot * SLOT_SIZE + 0x30) - at).length() < PLACE_EPS:
				return true
	return false


## The fields each task keeps for good, in the port for the forced calls and in the capture.
func _fields(calls: Array, frames: Array, reads: Array) -> void:
	var ids := {}
	for fr: Dictionary in frames:
		for s in 2:
			ids[fr["ids"][s]] = true
	var made := {}
	for id: Array in ids:
		for call: Array in calls:
			for t: Array in _made(PackedInt32Array(call), int(id[0]), int(id[1])):
				if not made.has(t[0]):
					made[t[0]] = {}
				made[t[0]][_text(t[1])] = call
	var seen := {}
	for by: Dictionary in reads:
		for key: String in by:
			var r: Read = by[key]
			var own := _own(r)
			if own.is_empty() or seen.has(key):
				continue
			seen[key] = true
			if own[0].begins_with("flame"):                      # 6001's wave is the hits' own class: theirs live 10 frames
				if not made.get(own[0], {}).has(_text(own[1])):
					check(r.f(0xe8) < WAVE_HIT_LIFE, "%s fields" % own[0], "frame %d: %s" % [r.frame, _text(own[1])])
					_count("%s: a hit's own wave" % own[0])
					continue
				_count("%s: a wave of 6001" % own[0])
			if own[0] == "dust_ring" and not made.get(own[0], {}).has(_text(own[1])):
				_count("dust_ring: the bouts' own call")              # 6018 / 6022, which the capture does not force
				continue
			check(made.get(own[0], {}).has(_text(own[1])), "%s fields" % own[0], "frame %d: %s" % [r.frame, _text(own[1])])


static func _text(v: Array) -> String:
	return " ".join(v.map(func(x: float) -> String: return "%.3f" % (snappedf(x, 0.002) + 0.0)))


static func _rgb(c: Color) -> Array:
	return [c.r, c.g, c.b]


func _own(r: Read) -> Array:
	match r.kind:
		"star":
			return ["star", [r.f(0xf0), r.f(0xf4)] + _rgb(r.colour(0xe0))]
		"dome":
			if r.f(0xc0) != 0.0:
				return ["dome", [r.f(0xa0), r.f(0xa8), r.f(0xac), r.f(0xb0), r.u(0xbc)] + _rgb(r.colour(0x80)) + _rgb(r.colour(0x90))]
		"aura":
			return ["aura", [r.f(0x60)]]
		"blast_burst":
			if r.b.decode_u16(0x58) != 0:                        # its init has run
				return ["blast_burst", [r.f(0x118), r.f(0x104), r.b.decode_u16(0x58), r.u(BLEND)] + _rgb(r.colour(0xe0)) + _rgb(r.colour(0xf0))]
		"mist":
			return ["mist", [r.f(0x74), r.f(0x78)] + _rgb(r.colour(0x60))]
		"mist_puff":
			return ["mist_puff", [r.f(0x110), r.f(0xc4), r.f(0xd4)] + _rgb(r.colour(0x100))]
		"beam":
			return ["beam", [r.v(0xe0).x, r.v(0xe0).y, r.v(0xe0).z, r.u(0x110), r.u(BLEND)] + _rgb(r.colour(0xf0))]
		"inhale_specks":
			return ["inhale_specks", [r.f(0x128), r.f(0x12c), r.f(0x130), r.f(0x134)] + _rgb(r.colour(0x110))]
		"cone_up", "cone_down", "flame_up", "flame_down":
			return [r.kind, [r.f(0xdc), r.f(0xe0), r.f(0xe4), r.f(0xe8), r.b[0x68], r.u(BLEND)] + _rgb(r.colour(0xc0)) + [r.f(0xcc)]]
		"sweat":
			return ["sweat", [r.f(0x80), r.f(0x88)] + _rgb(r.colour(0x70))]
		"tear":
			if r.b[0x94] == 0:                                   # on the floor it grows
				return ["tear", [r.f(0x88) * TINY, r.f(0x90) * TINY, r.u(0x80)] + _rgb(r.colour(0x70))]
		"dust_air", "dust_line":
			return [r.kind, [r.f(0x68), r.f(0x6c), r.f(0x70), _slot(r, 0x78), _slot(r, 0x80) if r.kind == "dust_line" else 0]]
		"dust_ring", "dust_ring_air":
			return [r.kind, [r.f(0x78), r.f(0x7c), r.f(0x80), r.b[0x88], _slot(r, 0x90)]]
		"pillar", "pillar_polar":
			return [r.kind, [r.f(0xd4), r.f(0xdc), r.f(0xe4), r.f(0xec), r.b[0x68], r.u(BLEND)] + _rgb(r.colour(0xc0))]
	return []


## The matrix slot of a dust task's bone (0x8017: the weapon's slot 23 of every fighter).
static func _slot(r: Read, o: int) -> int:
	return int((FighterFx.set_slots(r.b.decode_u16(o)) + [-1])[0])


const TINY := 100.0                                         # the tear's sizes are below _text's step


## [[kind, fields]] of the port's tasks for one call.
func _made(args: PackedInt32Array, fighter: int, resource: int) -> Array:
	var fx := FighterFx.new({})
	fx.fighter_id = fighter
	fx.resource_id = resource
	var here := func(_slot: int) -> Transform3D: return Transform3D.IDENTITY
	var h := _host()
	var out := []
	if fx.command(args):
		for tk: Dictionary in fx.tasks:
			out.append(["dust_line" if tk.to >= 0 else "dust_air" if tk.air else "dust", [tk.s, tk.life, tk.t0, tk.slot, maxi(tk.to, 0)]])
		for rg: Dictionary in fx.rings:
			out.append(["dust_ring_air" if rg.air else "dust_ring", [rg.size, rg.speed, rg.life, rg.n, rg.slot]])
		return out
	h.command(args, CommandFx.Source.new(fx, here, here))
	for g: Array in h.groups:
		for t: FxTask in g.duplicate():
			if t is FxBeam:                                     # its init doubles the alpha alone
				out.append(["beam", [t.vel.x, t.vel.y, t.vel.z, t.flags, t.blend] + _rgb(t.colour)])
			t.start(h)
			if t is FxStar:
				out.append(["star", [t.time, t.size] + _rgb(t.colour)])
			elif t is FxDome:
				out.append(["dome", [t.life, t.from, t.to, t.rings_height, t.blend] + _rgb(t.tones[0]) + _rgb(t.tones[1])])
			elif t is FxSwarm.Aura:
				out.append(["aura", [t.size]])
			elif t is FxBlast.Smoke:
				out.append(["blast_burst", [t.how[0], t.how[1] * 0.5, t.how[8], t.how[7]] + _rgb(t.how[5]) + _rgb(t.how[6])])
			elif t is FxSwarm.Mist:
				var c: FxSwarm.Cloud = t.cloud
				out.append(["mist", [c.life, c.speed[1]] + _rgb(c.colour)])
				out.append(["mist_puff", [c.life, c.speed[1], c.size[1]] + _rgb(c.colour)])
			elif t is FxInhale:
				var f: InhaleFx = t.swirl.fx
				out.append(["inhale_specks", [f.radius, f.pull, f.spread, f.size] + _rgb(f.colour)])
			elif t is FxShapes.Wave:
				for p: EffectObjects.Piece in t.pieces:
					var kind := "%s_%s" % ["cone" if p.whole else "flame", "down" if p.down else "up"]
					out.append([kind, [p.growth, p.speed, p.thick, p.total, p.sprite, t.blend] + _rgb(p.colour)
							+ [p.colour.a]])
			elif t is FxSweat:
				out.append(["sweat", [t.speed, t.life] + _rgb(t.colour)])
			elif t is FxTear:
				out.append(["tear", [t.size * TINY, t.rate * TINY, t.blend] + _rgb(t.colour)])
			elif t is FxShapes.Pillar:
				out.append(["pillar_polar" if t.polar else "pillar", [t.rise, t.spread, t.widen, t.life, t.sheet, t.blend] + _rgb(t.colour)])
	return out


# --- save states during the forced commands (tools/state_capture.py extract): the frame's camera and every draw task -----------------

const DEPTH := 0x7c                     # the header's +0x2c: 1 / a strip's key in the ordering table
const FRAME_OFF := Vector2(2048.0 - 320.0, 2048.0 - 224.0)   # the GS's XYOFFSET
const SPRITE_EPS := 0.2                 # pixels
const LINE_EPS := 0.1                   # pixels: a line's ends are 1/16 apart
const DISC_EPS := 0.18                  # a disc's: the centre and the rim are cut to 1/16 one after the other
const LINE_VERTS := 6                    # FxDraw.line: two triangles
const GS_SPAN := 4096.0


## The effects drawn from the camera or by tasks the frame captures leave out: the dome's shells and disc, its rings, the beam and the sweat's lines.
func _state(data: Dictionary, name: String) -> void:
	var view := ShadowState.mat(Marshalls.base64_to_raw(data.fx_camera.view), 0).affine_inverse()
	var cam := Transform3D(Basis(-view.basis.x, view.basis.y, -view.basis.z), view.origin)
	var strips: Array = data.draws.clipped + data.draws.tasks.filter(func(t: Dictionary) -> bool:
			return int(t.type) == 9 and _sheet_of(t.texture) == FxDome.DISC_SHEET)
	var drops := 0
	discs_drawn = 0
	var cut: Array[FxDraw.Item] = []                       # the draw type 20's items
	for e: Dictionary in data.draws.commands:
		var r := Read.new()
		r.kind = e.kind
		r.b = Marshalls.base64_to_raw(e.bytes)
		r.data = (e.data as Array).map(func(d: String) -> PackedByteArray: return Marshalls.base64_to_raw(d))
		var out := FxDraw.new()
		out.begin(cam, 0.5 * GsDepth.FRAME_ROWS / absf(Marshalls.base64_to_raw(data.fx_camera.proj).decode_float(20)))
		var at := "%s %s %x" % [name, r.kind, int(e.addr)]
		match r.kind:
			"dome":
				if r.f(0xc0) != 0.0 and r.f(CLOCK) > 0.0:
					_shell_corners(strips)
					_dome_drawn(r, out, strips, at)
					cut.append_array(out.items)
			"dome_rings":
				_rings_drawn(r, out, strips, data.draws.commands, int(e.addr), at)
			"beam":
				_beam_drawn(r, out, at)
				cut.append_array(out.items)
			"star":
				_star_sprites(r, out, data, at)
			"sweat":
				drops += _sweat_drawn(r, out, data, at)
			"tear":
				drops += _tear_drawn(r, out, data, at)
	check(discs_drawn == data.draws.get("discs", []).size(), "the frame's discs are the tears'", "%s: %d" % [name, discs_drawn])
	check(drops == data.draws.lines.size(), "the frame's lines are the sweat's and the tears'", "%s: %d, the game %d" % [name, drops, data.draws.lines.size()])
	_same_packets(cut, data.draws.packets, name)


## The domes' and beams' items, those cut at the frame's edge too, are the frame's packets of draw type 20, each in its slot of the ordering table.
func _same_packets(items: Array[FxDraw.Item], packets: Array, at: String) -> void:
	var left := packets.filter(func(p: Dictionary) -> bool: return int(p.triangles) > 0)
	check(items.size() == left.size(), "draw type 20's packets", "%s: %d, the game %d" % [at, items.size(), left.size()])
	for it in items:
		var best := -1
		for i in left.size():
			var p: Dictionary = left[i]
			if _sheet_of(p.texture) == it.sheet and int(p.alpha) == it.blend and (best < 0 or absi(int(p.slot) - it.bucket) < absi(int(left[best].slot) - it.bucket)):
				best = i
		check(best >= 0, "a draw's packet", at)
		if best >= 0:
			_same_bucket("draw type 20", it.bucket, int(left[best].slot), at)
			left.remove_at(best)


static func _sheet_of(tex: Variant) -> int:
	if tex == null or tex[0] != "fx":
		return -1
	return int(tex[1]) + (FxDraw.PALETTE * (int(tex[2]) + 1) if int(tex[2]) else 0)


## A type-9 or type-20 task of the state as FxDraw's item, its bucket the game's key's.
func _state_item(t: Dictionary) -> FxDraw.Item:
	var r := Read.new()
	r.kind = "dome"
	r.b.resize(BLEND)
	r.b.append_array(Marshalls.base64_to_raw(t.header))
	r.b[TYPE] = int(t.type)
	r.data = [Marshalls.base64_to_raw(t.records)]
	var it := _game_items(r, [])[0]
	it.sheet = _sheet_of(t.texture)
	it.bucket = _bucket(r)
	return it


static func _bucket(r: Read) -> int:
	return int(minf(FxDraw.KEY_SCALE / r.f(DEPTH), 1.0) * FxDraw.BUCKETS)


## Each item of `out` is one of the state's strips: the one of its sheet that lies nearest; what is left of one cut at the frame's edge aside.
func _on_strips(out: FxDraw, strips: Array, kind: String, at: String) -> void:
	for it in out.items:
		if not strips.any(func(t: Dictionary) -> bool: return _twins(_state_item(t), it)):
			_count("%s: cut at the frame's edge" % kind)
			continue
		var best: FxDraw.Item = null
		var least := INF
		for t: Dictionary in strips:
			var g := _state_item(t)
			if not _twins(g, it):
				continue
			var off := 0.0
			for i in g.verts.size():
				off = maxf(off, (g.verts[i] - it.verts[i]).length())
			if off < least:
				least = off
				best = g
		check(best != null, "%s draws" % kind, "%s: sheet %x" % [at, it.sheet])
		if best != null:
			_same_item(kind, it, best, at, STATE_EPS)
			_same_bucket(kind, it.bucket, best.bucket, at)


static func _twins(a: FxDraw.Item, b: FxDraw.Item) -> bool:
	return a.sheet == b.sheet and a.blend == b.blend and a.verts.size() == b.verts.size()


func _same_bucket(kind: String, port: int, game: int, at: String) -> void:
	check(absi(port - game) <= 1, "%s place in the ordering table" % kind, "%s: %d, the game %d" % [at, port, game])


## The shells' last two records: nothing writes their texture coordinates, so they hold what their memory held before, and one record
## of one task holds another pair in another state.
func _shell_corners(strips: Array) -> void:
	for t: Dictionary in strips:
		if _sheet_of(t.texture) != FxDome.SHELL_SHEET:
			continue
		var b := Marshalls.base64_to_raw(t.records)
		for k in [6, 7]:
			check(b.decode_u32(VERTEX * k + 12) == 1, "a shell's corners 6 and 7 are hidden")
			leftovers[k][b.slice(VERTEX * k, VERTEX * k + 8).hex_encode()] = true


func _dome_drawn(r: Read, out: FxDraw, strips: Array, at: String) -> void:
	var t := _dome_of(r)
	t.blend = r.u(0xbc)
	t.outer = r.b[0xd0] == 1
	t.draw(out)
	_on_strips(out, strips, "dome shell and disc", at)


## Its own strip and its ten children's, each the strip on a turned, scaled and lifted frame of its own that libc `rand` gave its init.
func _rings_drawn(r: Read, out: FxDraw, strips: Array, commands: Array, addr: int, at: String) -> void:
	var dome := FxDome.new()
	dome.rings_height = r.f(0x11c)
	var t := FxDome.Rings.new(dome, r.f(0x118))
	t.start(_host())
	var own: Array = strips.filter(func(s: Dictionary) -> bool: return int(s.task) == addr)
	if own.is_empty():
		_count("dome rings: not drawn yet")
		return
	t.wide = r.f(0x120)
	t.high = r.f(0x124)
	var m := Transform3D(r.basis(0x80), r.v(0xb0))
	t.at = m.origin
	var records := Marshalls.base64_to_raw(own[0].records)
	var a := records.decode_float(3 * VERTEX + V_COLOUR + 12)
	for d: Dictionary in commands:
		if d.kind == "dome" and int(d.addr) == r.u(0x128):
			var b := Marshalls.base64_to_raw(d.bytes)
			near("dome rings alpha", b.decode_float(0x7c) * 0.25 + 0.5, a, at)
	t.alphas.fill(a)
	for i: int in FxDome.Rings.ENDS:
		t.alphas[i] = 0.0
	t.others.clear()
	for s: Dictionary in strips:
		if s.records != own[0].records or int(s.task) == addr:
			continue
		var o := m.affine_inverse() * ShadowState.mat(Marshalls.base64_to_raw(s.table), 0)
		var k := o.basis.x.length()
		var low := sqrt(maxf(1.0 - o.origin.y * o.origin.y, 0.0))       # the sphere's radius at its height, up to a tenth wider
		check(absf(o.origin.x) + absf(o.origin.z) < 1e-3 and low - 1e-3 <= k and k <= low * 1.1 + 1e-3, "dome ring on its sphere",
				"%s: %s scale %f, at the height %f" % [at, o.origin, k, low])
		check(o.basis.is_equal_approx(Basis(o.basis.get_rotation_quaternion()).scaled(Vector3.ONE * k)) and absf(o.basis.y.y / k - 1.0) < 1e-3,
				"dome ring turned about the upright axis", at)
		t.others.append(o)
	check(t.others.size() == FxDome.Rings.COUNT, "dome rings' children", "%s: %d" % [at, t.others.size()])
	t.draw(out)
	_on_strips(out, strips, "dome rings", at)


func _beam_drawn(r: Read, out: FxDraw, at: String) -> void:
	if r.data[0].is_empty():
		_count("beam: no init yet")
		return
	var half := r.f(0x100) + (FxBeam.NARROW if r.f(0x104) <= 0.0 else 0.0)            # it narrows behind its shape
	var t := FxBeam.new(Transform3D(r.basis(0x80), r.v(0xc0)), Callable(), r.v(0xe0), half, r.f(0x104), 0, r.colour(0xf0), r.u(BLEND))
	var s := FxBeam.shape(t.frame.origin, t.frame * r.v(0xd0), half, out.camera)
	t.points = s[0]
	t.uvs = s[1]
	_count("beam: seen %s" % ("end on" if s[2] else "from the side"))
	t.draw(out)
	_same_item("beam in its frame", out.items[0], _game_items(r, [])[0], at, STATE_EPS)
	_same_bucket("beam", out.items[0].bucket, _bucket(r), at)


## The drops with a line in the frame's packets.
func _sweat_drawn(r: Read, out: FxDraw, data: Dictionary, at: String) -> int:
	var t := FxSweat.new(Callable(), Vector3.ZERO, r.colour(0x70), r.f(0x80), r.f(0x88))
	for i in FxSweat.COUNT:
		var o := 0x90 + 0x30 * i
		t.at.append(r.v(o))
		t.v.append(r.v(o + 0x10))
		t.lives.append(r.f(o + 0x20))
		t.totals.append(r.f(o + 0x24))
	t.draw(out)
	_lines_drawn("sweat", out.items, data, at)
	return out.items.size()


## The tear's line in the frame's packets.  The state's alpha has the frame's fade by the camera's distance in it: the draw starts from the
## one before, and the disc, which only shows on the floor, has that one's.
func _tear_drawn(r: Read, out: FxDraw, data: Dictionary, at: String) -> int:
	var t := FxTear.new(r.v(0x50), r.colour(0x70), r.u(0x80), r.f(0x88), r.f(0x90))
	t.v = r.v(0x60)
	t.tail = r.f(0x8c)
	t.down = r.b[0x94] == 1
	var far := out.camera.origin.distance_to(t.at)
	if FxTear.FADE_FROM < far and far < FxTear.FADE_TO:
		t.colour.a /= 1.0 - (far - FxTear.FADE_FROM) / (FxTear.FADE_TO - FxTear.FADE_FROM)
		_count("tear: fades")
	t.draw(out)
	near("tear fades by the camera's distance", t.colour.a, r.f(0x7c), at)
	var lines := out.items.filter(func(it: FxDraw.Item) -> bool: return it.verts.size() == LINE_VERTS)
	_lines_drawn("tear", lines, data, at)
	for it in out.items:
		if it.verts.size() == 3 * FxDraw.DISC_SIDES:
			_disc_drawn(it, out, data, at)
	return lines.size()


## The disc `it` is one of the frame's packets: its centre, its rim's vertices, their colours and its slot.
func _disc_drawn(it: FxDraw.Item, out: FxDraw, data: Dictionary, at: String) -> void:
	var viewproj := Marshalls.base64_to_raw(data.fx_camera.viewproj)
	var found := false
	for d: Dictionary in data.draws.discs:
		var same := int(d.alpha) == it.blend and absi(int(d.slot) - it.bucket) <= 1
		for i in FxDraw.DISC_SIDES:
			for k in 3:
				var v := 3 * i + k
				var p: Array = d.points[0 if k == 0 else i + k]
				var shown := _on_frame(it.verts[v] + out.camera.basis.x * it.extra[4 * v] + out.camera.basis.y * it.extra[4 * v + 1], viewproj)
				same = same and (Vector2(p[0], p[1]) - shown).length() < DISC_EPS
				for c in 4:
					same = same and absf(it.colours[4 * v + c] * (255.0 if c < 3 else 128.0) - float(p[2][c])) <= 1.01
		found = found or same
	check(found, "tear's disc is a packet of the frame", at)
	discs_drawn += 1


## Each line of `items` with its ends on the GS's coordinates is one of the frame's packets.
func _lines_drawn(kind: String, items: Array, data: Dictionary, at: String) -> void:
	var viewproj := Marshalls.base64_to_raw(data.fx_camera.viewproj)
	for it: FxDraw.Item in items:
		var ends := [_on_frame(it.verts[0], viewproj), _on_frame(it.verts[1], viewproj)]
		if ends.any(_off_frame):
			_count("%s: a line off the frame" % kind)
			continue
		var found := false
		for l: Dictionary in data.draws.lines:
			var same := int(l.alpha) == it.blend
			for k in 2:
				var e: Array = l.ends[k]
				same = same and absi(int(l.slot) - it.bucket) <= 1 and (Vector2(e[0], e[1]) - ends[k]).length() < LINE_EPS
				for c in 4:
					var port := it.colours[4 * k + c] * (255.0 if c < 3 else 128.0)
					same = same and absf(port - float(e[2][c])) <= 1.01
			found = found or same
		check(found, "%s's line is a packet of the frame" % kind, "%s: %s" % [at, ends])


## Both sprites of every spark, the white one and the coloured one, are packets of the frame.
func _star_sprites(r: Read, out: FxDraw, data: Dictionary, at: String) -> void:
	var t := FxStar.new(r.v(0xd0), int(r.f(0xf0)), r.f(0xf4), r.colour(0xe0))
	for i in t.sparks.size():
		var s := t.sparks[i]
		var o := i * VERTEX
		s.pos = vec(r.data[0], o)
		s.life = r.data[0].decode_float(o + 0x1c)
		s.colour = colour_of(r.data[0], o + 0x20)
		s.size = r.data[0].decode_float(o + 0x30)
		s.turn = r.data[0].decode_float(o + 0x34)
	t.draw(out)
	var viewproj := Marshalls.base64_to_raw(data.fx_camera.viewproj)
	var every := FxDraw.new()
	every.begin(out.camera, 1e3)                                                           # so wide a view loses no corner
	t.draw(every)
	var shown := 0
	for it in every.items:
		var corners := []
		for k: int in [0, 1, 2, 5]:
			corners.append(_on_frame(it.verts[k] + out.camera.basis.x * it.extra[4 * k] + out.camera.basis.y * it.extra[4 * k + 1], viewproj))
		if corners.any(_off_frame):
			_count("star: a sprite off the frame")
			continue
		shown += 1
		var why := "no packet"
		for p: Dictionary in data.draws.sprites:
			if _sheet_of(p.texture) != it.sheet or int(p.alpha) != it.blend or absi(int(p.slot) - it.bucket) > 1:
				continue
			var v := Marshalls.base64_to_raw(p.verts)
			var off := 0.0
			for k in 4:
				off = maxf(off, (Vector2(v.decode_u32(0x30 * k + 0x20), v.decode_u32(0x30 * k + 0x24)) / 16.0 - FRAME_OFF - corners[k]).length())
			var tone := 0.0
			for c in 4:
				var port := minf(it.colours[c], FxDraw.COLOUR_MAX) * 128.0
				if c == 3 and it.extra[3] != 0.0:                                          # the shader's near fade
					port *= minf(it.w * it.extra[2] / GsDepth.NEAR_FADE, 1.0)
				tone = maxf(tone, absf(port - v.decode_u32(0x10 + 4 * c)))
			if off < 1.0:
				why = "" if off < SPRITE_EPS and tone <= 1.01 else "%.2f pixels, %.2f of the colour off" % [off, tone]
				if why == "":
					break
		check(why == "", "star's sprite is a packet of the frame", "%s: sheet %d %s: %s" % [at, it.sheet, corners, why])
	check(out.items.size() == shown, "star draws the sprites on the frame alone", "%s: %d, %d on it" % [at, out.items.size(), shown])


## Has the frame's point no GS coordinate?  The game leaves a sprite with such a corner and cuts such a line.
static func _off_frame(p: Vector2) -> bool:
	var g := p + FRAME_OFF
	return minf(g.x, g.y) < 0.0 or maxf(g.x, g.y) >= GS_SPAN


static func _on_frame(p: Vector3, viewproj: PackedByteArray) -> Vector2:
	var h := [0.0, 0.0, 0.0, 0.0]
	for c in 4:
		h[c] = p.x * viewproj.decode_float(4 * c) + p.y * viewproj.decode_float(16 + 4 * c) + p.z * viewproj.decode_float(32 + 4 * c) \
				+ viewproj.decode_float(48 + 4 * c)
	return Vector2(h[0], h[1]) / h[3] - FRAME_OFF
