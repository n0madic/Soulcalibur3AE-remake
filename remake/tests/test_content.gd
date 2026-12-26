extends SceneTree
## Smoke run of the content (docs/08-remake-plan.md phase 4): every fighter and arena of the viewer assets goes through a bout.
##
##   godot --headless --path remake --script res://tests/test_content.gd            # a few fighters and arenas
##   SC3_CONTENT=1 godot --headless --path remake --script res://tests/test_content.gd   # all of them (about 40 minutes)
##
## SC3_CONTENT_ONLY=fighters (or stages, weapons, ai: the computer players, or coverage: the commands / queries alone) runs one part, SC3_CONTENT_AI_TICKS=N sets the ticks of an AI bout, SC3_CONTENT_TICKS=N sets the ticks of a fighter bout (default 900) and
## SC3_CONTENT_VARIANT_TICKS=N those of the other costumes and colours (default 240, as P1 only) and
## SC3_CONTENT_STAGE_TICKS=N those of an arena (default 300), SC3_CONTENT_STAGE=<part of a file name> runs the matching arenas only, SC3_CONTENT_WEAPON_TICKS=N those of a weapon (default 180) in the full run.
##
## Each arena also goes through a render check (the glb has meshes with materials and the stage's systems bind and step with a camera
## on the ring) and a camera check (the GameCamera follows the bout: finite, the fighters in view); the a4 camera tracks of all 65
## arenas are checked frame by frame in test_throw_camera.gd (SC3_A4_DIR).
##
## Each fighter plays as P1 and as P2 against Mitsurugi on pads from a fixed random sequence (every few ticks a stance, a walk,
## a button, a throw or a guard), each arena hosts two Mitsurugis from the stage's start placement on its collision table, and each weapon of each fighter
## (the group's eight WEAP packages: the costume's two and the six alternatives of the SELECT WEAPON step) is carried by its
## fighter for a short bout, with its bones, springs and hit shapes checked.  A run
## fails on a fighter object that leaves the numbers (NaN, a position or life out of range), a fighter that never leaves its idle,
## and on every port gap the motion-script VM logs (MotionVM.unknown) that ALLOWED does not list: the gaps are the ones docs/08
## 5.1 names (the battle rules, the aura, ...), a new key is a command, query or native the fighter's scripts reach and the port lacks.
## The AI part loads every command file of the viewer assets through the set-up chain (its section pointers inside the file) and
## plays each fighter computer against computer, as P1 in the bout's default mode and as P2 in the Standard mode (whose moods
## switch the event tables), the brains' levels cycling; it fails on an AI gap (`Ai.unknown`: an unported call, ERROR COMMAND, a
## command loop without end), on a word touched outside the bout's memory and on a fighter that leaves the numbers or never acts.
## Needs the viewer assets (make import).

const ASSETS := "res://assets"
const FULL_TICKS := 900
const FULL_STAGE_TICKS := 300
const VARIANT_TICKS := 240                  # the other costumes and colours: as P1 only, a short bout
const WEAPON_TICKS := 180                   # one weapon of a fighter, as P1 only
const QUICK_TICKS := 180
const STAGE_TICKS := 240
const PAD_CHANGE := 7                       # ticks a pad stays
const LIFE_MAX := 240.0
const LIFE_MIN := -0.001                    # a K.O. leaves the game's -1e-8 x +0x3a04 (HitReact.life_update)
const CAMERA_NEAR := 2.5                    # the GameCamera's distance range (bout_camera.gd reset: 3 .. 250)
const CAMERA_FAR := 260.0
const FOV_MIN := 10.0
const FOV_MAX := 100.0
const CAMERA_SETTLE := 30                   # ticks the camera needs to ease onto the fighters after its snap
const FALLEN_Y := -10.0                     # a fighter this far under the floor has left the arena (a ring-out, or no floor at its start)
const CAMERA_LOST := 120                    # ticks in a row a fighter may stay out of its view (a launched one, the camera easing after it)
const RENDER_TICKS := 30                    # steps of the arena's systems in the render check
const CAMERA_AT := 0x1f00000                # the GameCamera's object in the bout's memory (BoutCameras.BOUT_CAM_AT)
const ARENA_SIZE_MAX := 1.0e6               # an arena's extent beyond this is a broken export (0102's sea is 19 km wide)
const REACH := 200.0                        # a position farther than this from the origin is lost
## Fighters and arenas of the default run: Ivy's chained sword, Voldo's mechanisms, Hwang (a pack without a small file), 0102 and
## 0000 (the viewer's stages), 0216 (water).
const QUICK_FIGHTERS := ["fighter_0062.glb", "fighter_0032.glb", "fighter_0056.glb"]
const QUICK_STAGES := ["stage_0102.glb", "stage_0000.glb", "stage_0216.glb"]
## Fighters of the default run with their alternative weapons: Ivy (the nine-joint chain), Voldo (mechanisms), Raphael (skinned blade).
const QUICK_WEAPONS := ["fighter_0062.glb", "fighter_0032.glb", "fighter_0116.glb"]
const QUICK_WEAPON_INDICES := [3, 6]
## Port gaps docs/08 5.1 lists (the battle rules' paths, FUN_001e8b30, the stun aura, ...): logged by MotionVM.log_unknown, not errors.
const ALLOWED: PackedStringArray = []
## Commands / queries the scripts use that the VM does not handle yet (docs/08 5.1); the coverage check lists them as "kind id (key)".
## Regression: query 0xfa1 (the event clock window, MotionQuery._event_window) was the last one.
const COVERAGE_GAPS: PackedStringArray = []
## Commands of the scripts that go to the host (MotionCmd's `on_effect`) and that nothing takes, with the reason (docs
## formats/motion-commands.md 3 and 5).
const NO_EFFECT := {
	62: "a subtitle: the text drawing is empty in the arcade",
	1021: "the picture output's motion blur, which no bout of the arcade reaches",
	1022: "the picture output's motion blur, which no bout of the arcade reaches",
	1030: "a word of command 5002's task, and no script calls 5002",
	2025: "a subtitle, as 62",
	5023: "a scene the arcade never plays",
}
## Arenas where a fighter standing idle from the standard start points (FightStart.place on the stage's record, the floor from the
## game's start probe FUN_001c2980 on the collision table, FightStart.start_floor) falls at once, all of stages outside the arcade's
## stage grid (not in the grid, the random stage table or a home stage): no floor polygon under P2's point (0474, stage 27), two
## levels (0488 / 0495, stage 28: P2 starts on a platform 11.2 m up and P1 has no floor), or a table that does not reach the start
## points (0592, stage 35: column -1: in the game too the fighters fall there and fight on at the lower bound y = -40, [C capture
## light_lightning0592.json, a bout forced onto it]; the others [L]: an event script places them).  The check keeps the list exact.  Regression: with the highest polygon over the point as the
## start floor, stage 14 (0250 / 0257) and stage 26 (0442 .. 0463) started the fighters on a polygon 14 m up and they dropped; the game's
## probe takes the cell's first floor (y 0.004, captured on 0250).
const DROP_AT_START := ["stage_0474.glb", "stage_0488.glb", "stage_0495.glb", "stage_0592.glb"]
const EARLY_TICKS := 60                     # idle ticks from the start: a fighter that drops FALL_DROP below its start in them has no floor
const FALL_DROP := 3.0
const AI_TICKS := 2400                     # ticks of one AI bout in the full run (each fighter: as P1 and as P2)
const AI_QUICK_TICKS := 600
const AI_LEVELS := [6, 4, 2, 0]            # both brains' levels, cycled every AI_LEVEL_TICKS (a round's start sets the mode's)
const AI_LEVEL_TICKS := 300
const AI_STANDARD_MODE := 1                # the P2 bout's game mode: the Standard mode's moods run (docs/06 9.2)
const AI_ACTIONS_MIN := 3                  # actions each brain must start in a bout of AI_QUICK_TICKS or more
# The words past section 0 a shipped command file jumps to, by its resource id (docs/07 1.7): Yun-seong's GOTO and Li Long's five
# IFs without their offsets.
const AI_PAST_RECORD := {0x1a: [68301], 0x1e: [76922, 77234, 77270, 77580, 77664]}
const OP_IF := 0x50002
const CMD_DIR := "res://assets/ai"
const MITSURUGI := ["fighter_0008.glb", "motions_0608.glb"]
const FIGHT_STAGE := "stage_0102.glb"           # the fighters' bouts stand on its collision table (the viewer's stage)

var failures := 0
var gaps_of := {}                          # `_shipped_gaps` by resource id
var holder: Node3D
var harness: BoutHarness
var unknown_total := {}                     # key -> [count, first fighter or stage that logged it]


func _initialize() -> void:
	for p in MITSURUGI + ["motions_0000.glb"]:
		if not ResourceLoader.exists("%s/%s" % [ASSETS, p]):
			print("content test skipped (no %s; run make import)" % p)
			quit(0)
			return
	holder = Node3D.new()
	root.add_child(holder)
	harness = BoutHarness.new(holder)
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _run() -> void:
	var full := OS.get_environment("SC3_CONTENT") == "1"
	var only := OS.get_environment("SC3_CONTENT_ONLY")
	if only in ["", "coverage"]:
		_coverage()
	if only in ["", "fighters"]:
		await _fighters(full)
	if only in ["", "stages"]:
		await _stages(full)
	if only in ["", "weapons"]:
		await _weapons(full)
	if only in ["", "ai"]:
		await _ai(full)
	for k in unknown_total.keys():
		var u: Array = unknown_total[k]
		print("not ported: %s x%d (first in %s)%s" % [k, u[0], u[1], "" if ALLOWED.has(k) else "   <-- NOT LISTED"])
		check(ALLOWED.has(k), "a port gap that is not listed: %s (first in %s)" % [k, u[1]])
	print("FAILED (%d)" % failures if failures else "OK")
	quit(1 if failures else 0)


## Every command and query the packages' scripts use (docs/data/mscript_usage.csv, `tools/kh11_cmds.py`) reaches a handler: none ends
## in the VM's default branch (logged "command N" / "query 0xN").  Called on a fresh bout with the first example arguments of each
## row; the ones handed to the host (`on_effect`) go to `_taken`.
func _coverage() -> void:
	var path := ProjectSettings.globalize_path("res://").path_join("../docs/data/mscript_usage.csv")
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		print("command coverage skipped (no %s)" % path)
		return
	var head := f.get_csv_line()
	var col := {}
	for i in head.size():
		col[head[i]] = i
	var t := harness.bout(MITSURUGI, MITSURUGI, 1.8)
	var bout: Bout = t[0]
	for k in 5:
		BoutHarness.tick(t, 0, 0)
	var vm := bout.vm
	var p1 := MotionVM.P1
	var tried := 0
	var gaps := []
	var dropped := []
	var idle := {}
	while not f.eof_reached():
		var r := f.get_csv_line()
		if r.size() < head.size() or not r[col["kind"]] in ["cmd", "query"]:
			continue
		var id := int(r[col["id"]])
		if r[col["kind"]] == "cmd" and (id >= 1000 and not id in MotionCmd.RUN_ABOVE_999 or id in MotionCmd.HOOKED):
			tried += 1
			if NO_EFFECT.has(id):
				idle[id] = true
			elif not _taken(id, str(r[col["example_args"]])):
				dropped.append(id)
			continue
		var n := int(str(r[col["argc_set"]]).split("/")[0])
		var a := PackedInt32Array([id])
		var given: PackedStringArray = str(r[col["example_args"]]).split(" ; ")[0].split(",")
		for i in n:
			a.append(int(given[i]) if i < given.size() and given[i].strip_edges().is_valid_int() else 0)
		a.resize(16)
		vm.unknown.clear()
		vm._set_context(p1, MotionVM.ch(p1, 0))
		vm.call_native(p1, 3 if r[col["kind"]] == "cmd" else 1, 1 + n, a)
		tried += 1
		for key in vm.unknown.keys():
			if key == "command %d" % id or key.begins_with("query 0x%x" % id):
				gaps.append("%s %d (%s)" % [r[col["kind"]], id, key])
	print("command coverage: %d commands and queries tried, %d without a handler" % [tried, gaps.size()])
	for g in gaps:
		print("   no handler: ", g)
	check(gaps.size() <= COVERAGE_GAPS.size() and gaps.all(func(g): return COVERAGE_GAPS.has(g)), "commands / queries of the scripts without a handler: %s" % [gaps])
	check(dropped.is_empty(), "commands of the scripts that nothing takes: %s" % [dropped])
	check(idle.size() == NO_EFFECT.size(), "NO_EFFECT lists used commands alone (%s of %s)" % [idle.keys(), NO_EFFECT.keys()])
	BoutHarness.free_bout(t)


## Whether the host has a reader for command `id`: one that lists it, else the effect systems on one of its example calls (their
## `command` says whether the call is theirs).  Regression: 1001, 1003, 1005, 1016, 1017 and 1026 reached none, and nothing said so.
func _taken(id: int, examples: String) -> bool:
	if id in [BoutViewer.BREATH_COMMAND, ThrowCamera.COMMAND, BoutSound.VOICE_LINE, BoutSound.VOICE_SEQ, BoutSound.SE_STOP_LOOP,
			BoutSound.SCABBARD, FootSteps.SCRIPT_DUST] or BodyImpact.COMMANDS.has(id) or CameraShake.IDS.has(id) \
			or id in BoutSound.SE_COMMANDS or id in EffectLights.COMMANDS or id in HitSparks.SCRIPT_COMMANDS:
		return true
	for ex in examples.split(" ; "):
		var a := PackedInt32Array([id])
		for w in ex.split(",", false):
			a.append(int(w))
		var fx := FighterFx.new({})
		fx.fighter_id = 1
		fx.resource_id = 1
		var cf := CommandFx.new()
		cf.ground = func(_x: float, _z: float) -> Vector2: return Vector2.ZERO
		var still := func(_slot: int) -> Transform3D: return Transform3D.IDENTITY
		fx.command(PackedInt32Array([1010, 9, 1]))           # 1016 and 1018 stand at the follow point
		if fx.command(a, Vector3(0.0, 30.0, 0.0), true) or cf.command(a, CommandFx.Source.new(fx, still, still)):
			return true
	return false


func _env_ticks(name: String, default: int) -> int:
	var v := OS.get_environment(name)
	return int(v) if v.is_valid_int() else default


func _fighters(full: bool) -> void:
	var floor_table := BoutHarness.stage_table(FIGHT_STAGE)
	check(not floor_table.is_empty(), "%s: a collision table for the fighters' floor" % FIGHT_STAGE)
	var paths := ViewerCatalog.list(ASSETS, "fighter_")
	for p in paths:
		var file: String = p.get_file()
		if not full and not QUICK_FIGHTERS.has(file):
			continue
		var mine := [file, ViewerCatalog.motions_of(p, ASSETS).get_file()]
		await _fighter_bouts(mine, ViewerCatalog.fighter_name(p), full, floor_table)
	await _olcadan(full, floor_table)


## Olcadan, the random-fighter id, whose body has no pack of its own (ViewerCatalog.list leaves his files out): each variant file
## plays a battle load's pick (`_olcadan_files`: his pack and weapon 7) against Mitsurugi.
func _olcadan(full: bool, floor_table: PackedByteArray) -> void:
	var model := SelectModel.new(ASSETS)
	var variants := model.variants_of(Roster.RANDOM_ID)
	if variants.is_empty():
		print("Olcadan skipped (no fighter_0164 .. 0169; run make import)")
		return
	for kk in variants:
		var file := model.fighter_path(Roster.RANDOM_ID, kk).get_file()
		if not full and kk != variants[0]:
			continue
		var got := _olcadan_files(file)
		var mine: Array = got[1]
		check(not mine.has(""), "%s: Olcadan's side has the pick's pack and weapon 7 (%s)" % [file, mine])
		if mine.has(""):
			continue
		await _fighter_bouts(mine, "Olcadan (pick %s)" % Roster.name_of(got[0]), full, floor_table)


## A battle load's pick for Olcadan's body `file` (seeded by its name): [the picked fighter, [body, motions, weapon] files].
func _olcadan_files(file: String) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(file)
	var pick := Roster.load_picks([Roster.RANDOM_ID, 1], Roster.no_picks(), rng.randf)[0]
	return [pick, [file] + WeaponAttach.pick_files(pick, ASSETS).map(func(p: String) -> String: return p.get_file())]


## The bouts of fighter side `mine` ([fighter glb, motions glb(, weapon glb)]) against Mitsurugi: as P1 and as P2 for its first
## variant (costume 0, colour 0: the full run's long bout), as P1 only for the others.
func _fighter_bouts(mine: Array, who: String, full: bool, floor_table: PackedByteArray) -> void:
	var file: String = mine[0]
	var first := Roster.variant_of_slot(ViewerCatalog.slot_of(file, "fighter_")) == 0
	for side in 2 if first else 1:
		var a: Array = MITSURUGI if side else mine
		var b: Array = mine if side else MITSURUGI
		var t := harness.bout(a, b, 1.8)
		(t[0] as Bout).stage_table = floor_table                  # a floor: a launched fighter lands and gets up
		var ticks := QUICK_TICKS
		if full:
			ticks = _env_ticks("SC3_CONTENT_TICKS", FULL_TICKS) if first else _env_ticks("SC3_CONTENT_VARIANT_TICKS", VARIANT_TICKS)
		_play(t, ticks, "%s as P%d" % [who, side + 1], side, hash(file) + side)
		BoutHarness.free_bout(t)
		await process_frame


## Every weapon of the group of each fighter (first costume and colour), carried in a bout as P1 against Mitsurugi: the weapon's
## bones, hit shapes and springs resolve on the fighter's skeleton (the spring pass runs once), the numbers stay finite.
func _weapons(full: bool) -> void:
	var floor_table := BoutHarness.stage_table(FIGHT_STAGE)
	for p in ViewerCatalog.list(ASSETS, "fighter_"):
		var file: String = p.get_file()
		var slot := ViewerCatalog.slot_of(p, "fighter_")
		if Roster.variant_of_slot(slot) != 0 or (not full and not QUICK_WEAPONS.has(file)):
			continue
		var id := Roster.id_of(ViewerCatalog.block_of(slot))
		for j in Roster.WEAPONS:
			var wfile := "weapon_%04d.glb" % Roster.weapon_slot(id, j)
			if (not full and not QUICK_WEAPON_INDICES.has(j)) or not ResourceLoader.exists("%s/%s" % [ASSETS, wfile]):
				continue
			var t := harness.bout([file, ViewerCatalog.motions_of(p, ASSETS).get_file(), wfile], MITSURUGI, 1.8)
			(t[0] as Bout).stage_table = floor_table
			var who := "%s with weapon %d (%s)" % [ViewerCatalog.fighter_name(p), j, wfile]
			_weapon_checks(t[1], who)
			_play(t, _env_ticks("SC3_CONTENT_WEAPON_TICKS", WEAPON_TICKS) if full else QUICK_TICKS, who, 0, hash(wfile))
			BoutHarness.free_bout(t)
			await process_frame


## The computer players over the content (see the header): the command files' set-up, then each fighter's AI bouts.
func _ai(full: bool) -> void:
	if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(CMD_DIR)):
		print("AI content skipped (no %s; run make import)" % CMD_DIR)
		return
	_command_files()
	for id in AI_PAST_RECORD:
		var shipped := _shipped_gaps(id)
		print("command file 0x%x: the data's own gaps %s" % [id, shipped])
	var floor_table := BoutHarness.stage_table(FIGHT_STAGE)
	for p in ViewerCatalog.list(ASSETS, "fighter_"):
		var file: String = p.get_file()
		if Roster.variant_of_slot(ViewerCatalog.slot_of(p, "fighter_")) != 0 or (not full and not QUICK_FIGHTERS.has(file)):
			continue
		await _ai_bouts([file, ViewerCatalog.motions_of(p, ASSETS).get_file()], ViewerCatalog.fighter_name(p), full, floor_table)
	var model := SelectModel.new(ASSETS)
	var variants := model.variants_of(Roster.RANDOM_ID)
	for kk in (variants if full else variants.slice(0, 1)):
		var file := model.fighter_path(Roster.RANDOM_ID, kk).get_file()
		var got := _olcadan_files(file)
		if got[1].has(""):
			check(false, "%s: Olcadan's side has no pick's pack (%s)" % [file, got])
			continue
		await _ai_bouts(got[1], "Olcadan (pick %s)" % Roster.name_of(got[0]), full, floor_table)


## Every command file through the loader's set-up chain: the sections the brain points to lie inside the file, as do the sixteen
## event tables (section 2 and section 5's fifteen).  The legacy file of char 37 (slot 296) loads too; no bout loads it, since
## Olcadan's resource id is the pick (docs/04 2.2.1).
func _command_files() -> void:
	var files := Array(DirAccess.get_files_at(CMD_DIR)).filter(func(n: String) -> bool: return n.ends_with(".bin"))
	files.sort()
	check(not files.is_empty(), "%s holds command files" % CMD_DIR)
	var t := harness.bout(MITSURUGI, MITSURUGI, 1.8)
	var bout: Bout = t[0]
	bout.enable_ai([false, false])
	var m := bout.m
	var f := MotionVM.P1
	var b := AiBrain.brain(0)
	for n in files:
		var data := FileAccess.get_file_as_bytes("%s/%s" % [CMD_DIR, n])
		bout.ai.brains.unknown.clear()
		bout.ai.brains.load(f, Ai.CMD_AT, data)
		var lo := Ai.CMD_AT
		var hi := lo + data.size()
		var inside := func(a: int) -> bool: return a >= lo and a < hi
		var at := [m.u32(b + AiBrain.B_SECT0), m.u32(b + AiBrain.B_COMMANDS), m.u32(b + AiBrain.B_SECT4),
				m.u32(b + AiBrain.B_EVENTS), m.u32(b + AiBrain.B_TACTICS)]
		check(at.all(inside), "%s: the section pointers lie in the file (%s)" % [n, at])
		var commands := m.s32(b + AiBrain.B_NCMD)
		check(commands > 0, "%s: %d commands" % [n, commands])
		var tables := []
		for k in 15:
			var c := bout.ai.brains.chunk(m.u32(b + AiBrain.B_TACTICS), k)
			if not inside.call(c):
				tables.append(k)
		check(tables.is_empty(), "%s: the event tables of the tactics lie in the file (not %s)" % [n, tables])
		check(bout.ai.brains.unknown.is_empty(), "%s: the set-up leaves no gap (%s)" % [n, bout.ai.brains.unknown])
	print("command files: %d set up" % files.size())
	BoutHarness.free_bout(t)


## The gaps the two brains' command files bring themselves (`_shipped_gaps`), Olcadan's by his pick's file.  By the resource id:
## the check went by the fighter's name until the text bank wrote it in capitals, and knew Yun-seong's file alone.
func _shipped_jumps(m: EeMem) -> Array:
	return _shipped_gaps(m.s16(MotionVM.P1 + AiBrain.F_RESOURCE)) + _shipped_gaps(m.s16(MotionVM.P2 + AiBrain.F_RESOURCE))


## The gaps of resource `id`'s command file, looked up in the file: each jump of AI_PAST_RECORD, whose offset is an INPUT token and
## its target the offset's pc + the token, past the section, and after an IF that does not jump the word behind that token, the
## INPUT's frame count, read as a token (docs/07 1.7).
func _shipped_gaps(id: int) -> Array:
	if gaps_of.has(id):
		return gaps_of[id]
	gaps_of[id] = []
	var path := Ai.CMD_PATH % (id * Ai.SLOTS_PER_ID)
	if not AI_PAST_RECORD.has(id) or not FileAccess.file_exists(path):
		return []
	var data := FileAccess.get_file_as_bytes(path)
	var at := data.decode_u32(4)                       # section 0 of the chunk file
	var n := (data.decode_u32(8) - at) / 4
	var word := func(pc: int) -> int: return data.decode_u32(at + 4 * pc)
	for w in AI_PAST_RECORD[id]:
		var from := range(n).filter(func(pc: int) -> bool: return word.call(pc) >> 16 == 1 and pc + word.call(pc) == w)
		check(w >= n and from.size() == 1, "file 0x%x: one jump to word %d of %d (from %s)" % [id, w, n, from])
		gaps_of[id].append(AiVm.PAST_RECORD % w)
		if from.size() == 1 and word.call(from[0] - 4) == OP_IF:
			gaps_of[id].append("ERROR COMMAND %08x" % word.call(from[0] + 1))
	return gaps_of[id]


## The fighter `mine` against Mitsurugi, both computers: as P1 in the bout's mode, as P2 in the Standard mode.
func _ai_bouts(mine: Array, who: String, full: bool, floor_table: PackedByteArray) -> void:
	var ticks := _env_ticks("SC3_CONTENT_AI_TICKS", AI_TICKS) if full else AI_QUICK_TICKS
	for side in 2:
		var a: Array = MITSURUGI if side else mine
		var b: Array = mine if side else MITSURUGI
		var t := harness.bout(a, b, 3.0)
		var bout: Bout = t[0]
		bout.stage_table = floor_table
		if side:
			bout.set_mode(AI_STANDARD_MODE, 0)
		EeMem.missing.clear()
		bout.enable_ai([false, false])
		_ai_play(t, ticks, "%s (AI) as P%d" % [who, side + 1], side)
		BoutHarness.free_bout(t)
		await process_frame


func _ai_play(t: Array, ticks: int, who: String, side: int) -> void:
	var bout: Bout = t[0]
	var m := bout.m
	check(bout.ai.loaded[0] and bout.ai.loaded[1], "%s: both command files load" % who)
	var actions := [{}, {}]
	var tables := [{}, {}]
	var seen := {}
	var rounds := {}
	var level := -1
	var bad := ""
	for k in ticks:
		var want: int = AI_LEVELS[(k / AI_LEVEL_TICKS) % AI_LEVELS.size()]
		if bout.round.phase() == 2 and (want != level or m.s32(MotionVM.g(RoundFlow.G_PHASE_TIME)) == 0):
			level = want
			for s in 2:
				bout.ai.brains.set_level(AiBrain.brain(s), level)
				bout.ai.brains.set_level2(AiBrain.brain(s), level)
		BoutHarness.tick(t, 0, 0)
		bad = _numbers(t, k)
		for s in 2:
			var br := AiBrain.brain(s)
			if bout.round.phase() == 2:
				actions[s][m.s32(br + AiThink.B_ACTION)] = true
				tables[s][m.s32(br + AiBrain.B_TACTIC)] = true
		seen[(t[1 + side] as FighterRig).fm.motion(0) & 0xffff] = true
		rounds[bout.round.phase()] = true
		if bad != "":
			break
	check(bad == "", "%s: %s" % [who, bad])
	check(seen.size() >= 5, "%s: the fighter acted (%d motions)" % [who, seen.size()])
	for s in 2:
		check(actions[s].size() >= AI_ACTIONS_MIN, "%s: P%d's brain started actions (%s)" % [who, s + 1, actions[s].keys()])
	var gaps := bout.ai.unknown.keys().filter(func(g: String) -> bool: return not _shipped_jumps(m).has(g))
	check(gaps.is_empty(), "%s: AI gaps %s" % [who, bout.ai.unknown])
	check(EeMem.missing.is_empty(), "%s: words outside the bout's memory (pages %s)" % [who, EeMem.missing.keys()])
	_note_unknown(bout, who)
	print("%s: %d ticks, %d motions, actions %d / %d, tactic tables %s / %s, phases %s, life %.0f / %.0f" % [who, ticks, seen.size(),
			actions[0].size(), actions[1].size(), tables[0].keys(), tables[1].keys(), rounds.keys(),
			m.f32(MotionVM.P1 + RoundFlow.LIFE), m.f32(MotionVM.P2 + RoundFlow.LIFE)])


func _weapon_checks(rig: FighterRig, who: String) -> void:
	check(rig.extras.get("sc3_hit_shapes", "") != "", "%s: hit shapes" % who)
	check(rig.skeleton.find_bone("buki_1") >= 0, "%s: buki_1 is on the skeleton" % who)
	check(int(rig.extras.get("sc3_ik", {}).get("mode", 0)) > 0, "%s: a hand IK mode (the kind-1 bone count)" % who)
	if rig.setup_swing():
		check(rig.swing.springs.all(func(sp): return rig.swing_bones.has(sp.bone)), "%s: every spring bone resolves" % who)
		rig.swing_frame(Vector3.ZERO, func(_p): return 0.0, true)


func _stages(full: bool) -> void:
	for p in ViewerCatalog.list(ASSETS, "stage_"):
		var file: String = p.get_file()
		if not full and not QUICK_STAGES.has(file):
			continue
		if OS.get_environment("SC3_CONTENT_STAGE") != "" and not file.contains(OS.get_environment("SC3_CONTENT_STAGE")):
			continue
		var id := FightStart.stage_of_slot(ViewerCatalog.slot_of(p, "stage_"))
		var row := FightStart.start_row(id.x, id.y)
		if row < 0:
			print("%s: stage %d has no start record (the table has %d rows: a console-only arena); FightStart.place(-1) puts the fighters %.1f m either side of the origin" % [
					file, id.x, FightStart.STAGE_START.size(), FightStart.HALF])
		var st := (load(p) as PackedScene).instantiate()
		var sr: Node = st if st.name == "stage" else st.find_child("stage", true, false)
		var extras: Dictionary = sr.get_meta("extras", {}) if sr else {}
		var table := Marshalls.base64_to_raw(str(extras.get("sc3_collision_table", "")))
		var light_table := Marshalls.base64_to_raw(str(extras.get("sc3_lights", {}).get("table", "")))
		_render(file, st, sr, extras, id.x)
		st.free()
		check(not table.is_empty(), "%s: a collision table" % file)
		_lights(file, light_table)
		var pl: Array = FightStart.place(row)
		var floors := FightStart.table_floors(table)
		var at: Array = []
		for k in 2:
			var e: Dictionary = pl[k]
			var pos: Vector3 = e.pos
			pos.y = FightStart.start_floor(floors, pos)
			at.append([pos, FightStart.yaw(e.facing)])
		var t := harness.bout_at(MITSURUGI, MITSURUGI, at[0][0], at[0][1], at[1][0], at[1][1])
		(t[0] as Bout).stage_table = table
		var fell := _idle_fall(t)
		check(fell == DROP_AT_START.has(file), "%s: a fighter standing idle falls: %s (the list DROP_AT_START holds %s)" % [file, fell, DROP_AT_START.has(file)])
		_play(t, _env_ticks("SC3_CONTENT_STAGE_TICKS", FULL_STAGE_TICKS) if full else STAGE_TICKS,
				"%s (%s)" % [file, ViewerCatalog.stage_name(p)], 0, hash(file), true)
		BoutHarness.free_bout(t)
		await process_frame


## The stage's lights (extras.sc3_lights): the table loads and the light update runs a second without a script error.
func _lights(file: String, raw: PackedByteArray) -> void:
	check(not raw.is_empty(), "%s: a light table" % file)
	if raw.is_empty():
		return
	var lights := StageLights.new()
	lights.load_table(raw)
	check(not lights.lights.is_empty(), "%s: the light table holds lights" % file)
	for k in 60:
		lights.step()


## EARLY_TICKS ticks of both fighters standing idle from the start placement: true when one drops FALL_DROP below its start (no floor
## under it).  The bout goes on from there.
func _idle_fall(t: Array) -> bool:
	var y0 := [(t[1] as FighterRig).fm.position().y, (t[2] as FighterRig).fm.position().y]
	var fell := false
	for k in EARLY_TICKS:
		BoutHarness.tick(t, 0, 0)
		for s in 2:
			if (t[1 + s] as FighterRig).fm.position().y < y0[s] - FALL_DROP:
				fell = true
	return fell


## The arena as the viewer draws it: the glb has meshes with materials in a finite extent, and the stage's systems (node animation,
## texture flip-books, vertex lighting, effect objects, wind, background, screen filter) bind to it and step RENDER_TICKS ticks with a
## camera on the ring, every mesh keeping a finite transform.  `st` is the instantiated glb (out of the tree), `sr` its stage root.
func _render(file: String, st: Node, sr: Node, extras: Dictionary, stage_id: int) -> void:
	holder.add_child(st)
	var surfaces := 0
	var unlit := 0
	var box := AABB()
	var first := true
	for n in st.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			surfaces += 1
			if mi.get_active_material(i) == null:
				unlit += 1
		var b := mi.global_transform * mi.mesh.get_aabb()
		box = b if first else box.merge(b)
		first = false
	check(surfaces > 0 and unlit == 0, "%s: %d surfaces, %d without a material" % [file, surfaces, unlit])
	check(not first and box.size.is_finite() and box.position.is_finite() and box.size.length() > 1.0 and box.size.length() < ARENA_SIZE_MAX,
			"%s: the extent is finite and sane (%s)" % [file, box])
	var cam := Camera3D.new()
	holder.add_child(cam)
	cam.position = Vector3(0, 3, 8)
	cam.look_at_from_position(cam.position, Vector3(0, 1, 0))
	var anim := StageAnim.new(extras.get("sc3_stage_anim", {}))
	anim.stage_id = stage_id
	anim.bind(sr)
	var tex := StageTex.new(extras.get("sc3_stage_tex", {}))
	tex.bind(sr)
	var shade := StageShade.new(extras.get("sc3_light", {}))
	shade.bind(sr)
	var fx := StageFx.new(extras.get("sc3_stage_fx", {}), stage_id)
	var host := Node3D.new()                              # the effect objects hang from it
	holder.add_child(host)
	fx.bind(host)
	fx.fighters = [Vector3(-0.9, 0, 0), Vector3(0.9, 0, 0)]
	var wind := StageWind.new(extras.get("sc3_wind", {}))
	var env := Environment.new()
	StageBackground.new(Marshalls.base64_to_raw(str(extras.get("sc3_lights", {}).get("table", "")))).bind(env)
	var glow := StageGlow.from_filters(extras.get("sc3_stage_filter", []))
	if glow:
		GammaFrame.add_before(cam, glow)
	var dt := 1.0 / 59.94
	var floor_at := func(_x: float, _z: float) -> float: return 0.0
	for k in RENDER_TICKS:
		wind.step(Vector3(0, 1, 0), 0)
		anim.step(dt, cam.global_transform, cam.get_frustum(), [Vector3(0, 1, 0)])
		anim.apply()
		tex.step(dt)
		shade.sync()
		fx.step(dt, cam, anim.scene_inverse(), wind, floor_at, Vector3.ZERO)
	var bad := 0
	for n in st.find_children("*", "Node3D", true, false):
		var xf := (n as Node3D).global_transform
		if not (xf.origin.is_finite() and xf.basis.x.is_finite() and xf.basis.y.is_finite() and xf.basis.z.is_finite()):
			bad += 1
	check(bad == 0, "%s: %d nodes with a non-finite transform after %d ticks of the stage's systems" % [file, bad, RENDER_TICKS])
	host.free()
	cam.free()
	holder.remove_child(st)


## The GameCamera's numbers after an update on the arena: the eye, target and field of view are finite and the distance and the field
## of view in the game's ranges.  "" when they hold.
func _camera_numbers(cam: BoutCamera, tick: int) -> String:
	var eye := cam.eye()
	var target := cam.target()
	var fov := cam.fov()
	if not (eye.is_finite() and target.is_finite() and is_finite(fov)):
		return "the camera left the numbers at tick %d: eye %s target %s fov %s" % [tick, eye, target, fov]
	var d := eye.distance_to(target)
	if d < CAMERA_NEAR or d > CAMERA_FAR or fov < FOV_MIN or fov > FOV_MAX:
		return "the camera left its ranges at tick %d: distance %.2f, fov %.1f" % [tick, d, fov]
	return ""


## A fighter (its chest, 1 m over the root) lies farther off the camera's axis than its field of view.  The camera eases after the
## fighters, so a launched one may leave the picture for a while: _play fails only a fighter that stays out (CAMERA_LOST ticks).
func _out_of_view(cam: BoutCamera, points: Array) -> bool:
	var eye := cam.eye()
	var view := (cam.target() - eye).normalized()
	var limit := cos(deg_to_rad(cam.fov()))
	for pt in points:
		if view.dot((pt + Vector3(0, 1, 0) - eye).normalized()) < limit:
			return true
	return false


## `ticks` ticks of the bout `t` on random pads; checks the numbers every tick and notes the port gaps.  `side`: which fighter is
## the one under test (reported), `seed`: the pad sequence.
func _play(t: Array, ticks: int, who: String, side: int, seed: int, camera := false) -> void:
	var bout: Bout = t[0]
	var cam: BoutCamera = null
	if camera:
		bout.m.alloc(CAMERA_AT, 0x300)
		cam = BoutCamera.new(bout.m, CAMERA_AT)
		cam.reset()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var pads := [0, 0, 0, FighterMotion.PAD_FORWARD, FighterMotion.PAD_FORWARD, FighterMotion.PAD_BACK, FighterMotion.PAD_A,
			FighterMotion.PAD_B, FighterMotion.PAD_K, FighterMotion.PAD_G, FighterMotion.PAD_FORWARD | FighterMotion.PAD_A,
			FighterMotion.PAD_FORWARD | FighterMotion.PAD_B, FighterMotion.PAD_FORWARD | FighterMotion.PAD_K,
			FighterMotion.PAD_DOWN | FighterMotion.PAD_A, FighterMotion.PAD_DOWN | FighterMotion.PAD_K, FighterMotion.PAD_UP,
			FighterMotion.PAD_DOWN, FighterMotion.PAD_BACK | FighterMotion.PAD_G, FighterMotion.PAD_A | FighterMotion.PAD_B,
			FighterMotion.PAD_FORWARD | FighterMotion.PAD_A | FighterMotion.PAD_B]
	var p1 := 0
	var p2 := 0
	var seen := {}
	var bad := ""
	var lost := 0                                          # ticks in a row a fighter has been out of the camera's view
	for k in ticks:
		if k % PAD_CHANGE == 0:
			p1 = pads[rng.randi() % pads.size()]
			p2 = pads[rng.randi() % pads.size()]
		BoutHarness.tick(t, p1, p2)
		if cam != null and bad == "":
			cam.update()
			var pts := [(t[1] as FighterRig).fm.position(), (t[2] as FighterRig).fm.position()].filter(func(p: Vector3) -> bool: return p.y > FALLEN_Y)
			bad = _camera_numbers(cam, k)
			lost = lost + 1 if k >= CAMERA_SETTLE and pts.size() == 2 and _out_of_view(cam, pts) else 0   # a fallen fighter ends the round: the camera is not judged
			if lost > CAMERA_LOST:
				bad = "a fighter stayed out of the camera's view for %d ticks (tick %d): fighters %s, eye %s, target %s, fov %.0f" % [
						lost, k, pts, cam.eye(), cam.target(), cam.fov()]
		var numbers := _numbers(t, k)
		if numbers != "":
			bad = numbers
		seen[(t[1 + side] as FighterRig).fm.motion(0) & 0xffff] = true
		if bad != "":
			break
	check(bad == "", "%s: %s" % [who, bad])
	check(seen.size() >= (5 if ticks >= 600 else 2), "%s: the fighter acted (%d motions)" % [who, seen.size()])
	var hits := bout.hits.entries.size()
	_note_unknown(bout, who)
	print("%s: %d ticks, %d motions, %d hit-log entries, life %.0f / %.0f%s" % [who, ticks, seen.size(), hits,
			bout.m.f32(MotionVM.P1 + RoundFlow.LIFE), bout.m.f32(MotionVM.P2 + RoundFlow.LIFE),
			", gaps %s" % [bout.vm.unknown.keys()] if not bout.vm.unknown.is_empty() else ""])


## "" while both fighters' positions and lives are numbers in their ranges, else what left them at tick `k`.
func _numbers(t: Array, k: int) -> String:
	var bout: Bout = t[0]
	for s in 2:
		var pos: Vector3 = (t[1 + s] as FighterRig).fm.position()
		var life := bout.m.f32((MotionVM.P2 if s else MotionVM.P1) + RoundFlow.LIFE)
		if not (is_finite(pos.x) and is_finite(pos.y) and is_finite(pos.z) and pos.length() < REACH):
			return "P%d left the numbers at tick %d: position %s" % [s + 1, k, pos]
		if not (is_finite(life) and life >= LIFE_MIN and life <= LIFE_MAX):
			return "P%d left the numbers at tick %d: life %s" % [s + 1, k, life]
	return ""


## The bout's port gaps (MotionVM.unknown) into the run's totals.
func _note_unknown(bout: Bout, who: String) -> void:
	for key in bout.vm.unknown.keys():
		var u: Array = unknown_total.get(key, [0, who])
		u[0] += int(bout.vm.unknown[key])
		unknown_total[key] = u
