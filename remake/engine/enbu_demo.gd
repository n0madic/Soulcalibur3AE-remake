class_name EnbuDemo
extends RefCounted
## The demonstration (演武, game mode 10; docs/03 2.3 "The demonstration on the console"): one fighter alone plays its kata, the motion script of
## the small KH11 file after its pack (Roster.demo_slot: sc3_motion_slot's s4 + 1 in mode 10), on the stage of its MODE DATA
## record, under the first camera track of that file (director mode 0x11), for the record's length; then the NAMCO logo.  The
## arcade's code holds every part of it but never reaches it (B03: the starter 0x19f278 has no caller and the battle start sends
## mode 10 to phase 6); the console's (SLUS_212.16) attract plays it as its step 2 (GameFlow.console_attract).  The port follows
## the console's battle start (FUN_001a4bb0: mode 10 to battle phase 0x14 directly, no stage intro, no round) and the phase's
## handler, the same code in both builds (console FUN_001a86a8 = B03 FUN_001ab3d0).  [C code; C capture console_enbu_2.json]
##
## The MODE DATA records (`record`): a2/0534 (the console's a2/0531, the same 1600 bytes), 40 bytes per fighter id that the
## game reads at `*0x41ac1c` [B03] + 40 id: +0 the length in frames at 60 Hz (divided by the frame step DAT_00398f70), +4 the stage
## (-1 the fighter's home stage), +8 the BGM (-2 the stage's track, -1 a fade-out, else a bgm.afs file), +0xc 1 where the
## fighter has a demonstration, +0x10 / +0x14 / +0x18 mode 10's place x, z and facing (turns), +0x1c .. +0x24 mode 0x10's
## (FUN_001d47e0).  The arcade's pool stays zero (its filler copies a console mission's chunk); the port reads the file.

const PHASE := 0x14
const MODE := 10                           # DAT_0041971e
const KIND := 5                            # DAT_0041971c: the console's kind 4 (FUN_001afa00(4, 1, 10, ..)); B03 numbers it 5
const NEXT_SCENE := 0xd                    # sc3_scene_goto(0xd, 0) at the phase's end: the NAMCO logo
const FADE_FRAMES := 0x78                  # FUN_001a5d38(1, 1, 1, 1, 0x78): to white over the last 120 frames
const FRAME_STEP := 1.0                    # DAT_00398f70 (1.0 at 59.94 Hz): the record's length / this
const RECORD_SIZE := 40
const RECORDS := 40
const DEMO_ID_ALIAS := 0x38                # FUN_001d4540: id 0x38 reads 0xe's record
const DEMO_ID_ALIAS_OF := 0xe
## Lizardman's demonstration is the one whose last swing cuts his tail off, and the console shows it with the fighter id 0x38, not 0xe: its
## theatre's demonstrations replace him (FUN_001a86a8 [console]: `if (next == 0xe) next = 0x38`) [C code].  His files are the console
## disc's, by the costume and colour number k: the costumes 0, 1 without the tail and the same two in the select's EDIT COLOR 1 / 2,
## 8 and 9, and the weapon WEAPON with the severed one, of which the kata's script leaves the k's on (command 4050) [C capture:
## console_enbu_tail1.json, the attract's table patched to 0x38; the theatre itself, console_theatre2_ref.json].  Without them
## (`make console-assets`, ViewerCatalog.CONSOLE_FILES) the demonstration is Lizardman's own, tail and all.
const LIZARD_BODIES := {0: "console_fighter_0672.glb", 1: "console_fighter_0673.glb", 8: "console_fighter_0680.glb",
	9: "console_fighter_0681.glb"}
const LIZARD_WEAPON := "console_weapon_1268.glb"
const DATA := "res://assets/data/mode_data.bin"   # a2/0534 raw (tools/viewer_assets.py --mode-data, make import)
## The console's attract table of step 2 (SLUS 0x4eeaf8; B03 holds it too, 0x421a98): index 0 plays the exhibition a3 0xa1
## (Kilik vs Xianghua), 1 .. 3 the demonstrations of Zasalamel, Tira and Setsuka (FUN_0019c510).
const ATTRACT_FIGHTERS := [0x0c, 0x24, 0x23, 0x22]
## The demonstrated fighter's weapon: FUN_0019c510's set-up FUN_001afa00(4, 1, 10, F, k, 1, 0, 0) passes P1's weapon word 1
## (DAT_005fccf4, max(w, -1); the exhibition's -1 is the costume's), whatever the costume [C code]; the load then loads WEAP file
## 1: the console's +0x2156 / +0x2158 (the arcade's weapon words +0x235a / +0x235c) and +0x216a (+0x236e, the last WEAP-file
## index) read 1 in every demonstration of console_enbu_2.json, 0 in the exhibitions, the request +0x2168 1 against -1 [C
## capture; the console's words from +0x2150 lie 4 bytes before the arcade's: L]; its window shots show Zasalamel's second
## weapon in his first costume.
const WEAPON := 1
## Olcadan, whom the attract never shows, has none: the console's theatre gives a next fighter 0x25 the weapon word -1 (FUN_001a86a8
## [console]: `if (next == 0x25) w = 0xffff`), +0x2156 / +0x2158 read -1 and 0 all through his kata and its shots show him
## empty-handed [C code + capture console_theatre3.json]; regression: he sat with WEAP 577, a box with an owl painted on it.
const UNARMED := -1
const UNARMED_WORDS := [UNARMED, 0]        # his +0x235a / +0x235c

const BGM_STAGE := -2
const BGM_FADE_OUT := -1
const BGM_LEVEL := 0.419999957             # 0x3ed70a3c: FUN_0027d4f0 after the record's track
const BGM_SLIDER := 0.599999964            # FUN_002785d8(0x3f199999, 4, 1): slider 4 in one frame
const BGM_FADE_FRAMES := 0x1e              # the record's -1: FUN_0027d5e8(-1, 0, 0x1e, 0)
## Phase 0x14's frame 0: the music toward 0.469 in 30 frames (FUN_0027d5e8(-1, 0x3ef020c3, 0x1e, 0)), the sliders (FUN_002785d8(0.9,
## 4, 0x1e), FUN_001a8ef0(1, 1, 1)) as RoundFlow._sliders takes them.
const START_LEVEL := 0.468999952
const START_FADE := 0x1e
const START_SLIDERS := [0.899999976, 0x1e, 1.0, 1.0, 1.0]
const G_DEMO_SIDE := 0x419d17               # DAT_00419717 [B03]: the demonstrated fighter's side (FUN_001d4758)
const G_DEMO_FIGHTER := 0x41a638            # DAT_0041a038 [B03]: its object (EnbuWind's fighter)

static var _data := PackedByteArray()
static var _data_path := ""

var round: RoundFlow
var vm: MotionVM
var m: EeMem
var fighter := 0                           # the demonstrated fighter (kind 5: side 0's object, 0x3dd380 [B03])
var rec := {}                              # its record (`record`)
var length := 0                            # DAT_00419730: the phase's frames
var camera_pending := false                # frame 0 set the director's mode 0x11 up: the host's ThrowCamera takes it (`camera_setup`)
var faded := false                         # the white fade started (length - FADE_FRAMES)
var over := false                          # the phase ended (scene 0xd): the host's flow goes on to the NAMCO logo


## The records' bytes at `path` (DATA), read once; empty without the file (`make import`).
static func data(path := DATA) -> PackedByteArray:
	if _data_path != path:
		_data_path = path
		_data = FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else PackedByteArray()
	return _data


## Whether the records are at hand.
static func available(path := DATA) -> bool:
	return data(path).size() >= RECORD_SIZE * RECORDS


## FUN_001d4540 (B03): fighter `id`'s record, id 0x38 taking 0xe's, record 0 for an id past the table or with length 0 (the game
## also takes record 0 when FUN_001e7040(id, 3, 1) refuses the id: every id passes it here [L]).  {length, stage, bgm, has, place:
## Vector3(x, 0, z), facing, place_16: [x, z, facing] of mode 0x10}; {} without the data.
static func record(id: int, bytes := PackedByteArray()) -> Dictionary:
	if bytes.is_empty():
		bytes = data()
	if bytes.size() < RECORD_SIZE * RECORDS:
		return {}
	if id == DEMO_ID_ALIAS:
		id = DEMO_ID_ALIAS_OF
	var at := id * RECORD_SIZE
	if id < 0 or id >= RECORDS or bytes.decode_s32(at) == 0:
		at = 0
	return {"length": bytes.decode_s32(at), "stage": bytes.decode_s32(at + 4), "bgm": bytes.decode_s32(at + 8),
		"has": bytes.decode_s32(at + 0xc), "place": Vector3(bytes.decode_float(at + 0x10), 0.0, bytes.decode_float(at + 0x14)),
		"facing": bytes.decode_float(at + 0x18),
		"place_16": [bytes.decode_float(at + 0x1c), bytes.decode_float(at + 0x20), bytes.decode_float(at + 0x24)]}


## FUN_001d45f8 (B03): the stage of fighter `id`'s demonstration: its record's, -1 its home stage (Roster.home_stage).
static func stage_of(id: int, bytes := PackedByteArray()) -> int:
	var r := record(id, bytes)
	var s: int = r.get("stage", -1)
	return Roster.home_stage(id) if s < 0 else s


## The small KH11 pack of fighter `id`'s demonstration in `dir` (motions_NNNN.glb of Roster.demo_slot; a remapped boss's, Abyss's,
## its copy of the donor's kata on its model, ViewerCatalog.boss_pack: tools/convert.py DEMO_BOSSES), "" without the file.
static func pack_path(id: int, dir := "res://assets") -> String:
	var slot := Roster.demo_slot(id)
	if slot < 0:
		return ""
	var boss := ViewerCatalog.boss_pack(id, slot)
	var p := "%s/%s" % [dir, boss if boss != "" else "motions_%04d.glb" % slot]
	return p if ResourceLoader.exists(p) else ""


## The files of fighter `id`'s demonstration in costume `kk` (a missing variant, the console's 8 and 9 too, plays its costume):
## {fighter, motions (the small pack, `pack_path`), weapon (`weapon_of`'s; the costume's without its file), stage (`stage_of`, layout 0),
## k, w}; {} without the fighter, its pack or the records.  Olcadan, the random-fighter id, keeps his id in mode 10 (FUN_001a1568 [B03]: FUN_001d5fa8(f, +0x2320),
## no pick, no weapon 7): his body, his own kata (658 + 1) and no weapon [C code + capture].
## `sm`: a SelectModel of `dir` to use (`all_fighters` shares one), else a new one.
## Lizardman (0xe, or 0x38 itself) takes the console's files of 0x38 when `dir` has them (LIZARD_BODIES), {id: 0x38} then.
static func files(id: int, kk := 0, dir := "res://assets", sm: SelectModel = null) -> Dictionary:
	if id == DEMO_ID_ALIAS:
		id = DEMO_ID_ALIAS_OF
	if sm == null:
		sm = SelectModel.new(dir)
	var v := sm.variants_of(id)
	if v.is_empty() or not available():
		return {}
	var k_console := kk if ResourceLoader.exists("%s/%s" % [dir, LIZARD_BODIES.get(kk, "none")]) else Roster.costume_of(kk)
	if not v.has(kk):
		kk = Roster.costume_of(kk) if v.has(Roster.costume_of(kk)) else v[0]
	var out := sm.files_of(id, kk)
	out.w = weapon_of(id)                                # (files_of leaves the random id's to the battle load's pick)
	out.weapon = WeaponAttach.path_of(id, WEAPON, dir) if out.w == WEAPON else ""
	if out.weapon == "" and out.w == WEAPON:
		out.w = Roster.costume_of(kk)
		out.weapon = WeaponAttach.path_of(id, out.w, dir)
	out.motions = pack_path(id, dir)
	out.stage = sm.stage_path(Vector2i(stage_of(id), 0))
	if id == DEMO_ID_ALIAS_OF:
		var body := "%s/%s" % [dir, LIZARD_BODIES[k_console]]
		var tail := "%s/%s" % [dir, LIZARD_WEAPON]
		if ResourceLoader.exists(body) and ResourceLoader.exists(tail):
			out.merge({"id": DEMO_ID_ALIAS, "k": k_console, "w": WEAPON, "fighter": body, "weapon": tail}, true)
	return {} if out.motions == "" or out.stage == "" else out


## The demonstrations the attract's step 2 plays with `--console-attract=all` (game/arcade.gd, GameFlow.demo_fighters): the console's
## three first (ATTRACT_FIGHTERS after the exhibition), then every other fighter with a demonstration record (`has`, +0xc: 25 of the
## table's 40) in id order; only those whose files are in `dir` (`files`).  The console's attract plays the three alone (docs/03 2.3).
static func all_fighters(dir := "res://assets") -> Array:
	var out := []
	var bytes := data()
	var sm := SelectModel.new(dir)                       # one for every id (regression: a model per id, 0.1 s at the arcade's start)
	for id in ATTRACT_FIGHTERS.slice(1) + range(1, RECORDS):
		if not out.has(id) and int(record(id, bytes).get("has", 0)) == 1 and not files(id, 0, dir, sm).is_empty():
			out.append(id)
	return out


## The weapon index of fighter `id`'s demonstration: WEAPON, Olcadan's UNARMED.
static func weapon_of(id: int) -> int:
	return UNARMED if Roster.is_random(id) else WEAPON


## The fighter id a demonstration on the body `fighter_path` runs with: 0x38 on the console's bodies, else its own `id`.
static func id_on(id: int, fighter_path: String) -> int:
	return DEMO_ID_ALIAS if LIZARD_BODIES.values().has(fighter_path.get_file()) else id


## The phase's frames for `rec`: its length over the frame step (FUN_001d4758: (int)(length / DAT_00398f70)).
static func frames_of(r: Dictionary) -> int:
	return int(float(r.get("length", 0)) / FRAME_STEP)


func _init(r: RoundFlow, f: int) -> void:
	round = r
	vm = r.vm
	m = r.m
	fighter = f


## Phase 0x14 of battle kind 5 (FUN_001ab3d0 [B03] = console FUN_001a86a8), one frame at the phase's frame `t`.  Frame 0: the music
## and sliders (START_*), the intro flag DAT_00421a90 = 1 (FUN_0019e550), the world's start (FUN_001dd9d0: one fighter, so its
## one-sided step, WorldStep.push_and_follow_one), then FUN_001d4758: the side and object words, the record's music (`_music`,
## FUN_001d4660), the stage's loops keyed on again (FUN_0027c0d8: RoundFlow.loops_start), the length, and FUN_001d47e0's mode 10: the director's
## mode 0 then 0x11 on the fighter (the host's camera, `camera_pending`), its restart on its own KH11 (FUN_001e1ed0:
## RoundFlow.restart_fighter, motion 0: the kata's record 0) and its place from the record (FUN_001e3330); the track then takes
## the fighter's place and facing (FUN_00224660, the host's set-up after the place).  At length - FADE_FRAMES the picture fades
## to white over FADE_FRAMES; at the length the side's sounds stop (FUN_0027c7e0(side, 9, 0): the host's scene ends with the
## bout) and the scene goes to the NAMCO logo (`over`, RoundFlow.match_over).  Not ported [C code]: kind 0's button skip and fade-out (no kind 0 caller), the pad camera on
## sub-camera 5 (made, then weighted 0 by FUN_00226b80(1, views, 3); its target follows the fighter's root slot + 0.1 m by 0.2 a
## frame), the camera selector task FUN_00223be0 (sub-camera 3 / 5 / 7 by pad buttons, DAT_00443418 = 0: the track), the
## demonstration counter DAT_005231f2 + 2 id (FUN_001ab338), FUN_0027d8b0 (the sound driver's mode) and the render word
## +0x158 of PTR_DAT_0039b570.
func step(t: int) -> void:
	if over:
		return
	if t == 0:
		_start()
	var fade_at := length - FADE_FRAMES
	if t == fade_at and not faded:
		faded = true
		if round.screen:
			round.screen.start(1.0, 1.0, 1.0, ScreenFade.TO_COLOR, FADE_FRAMES)
	if t >= length:
		over = true


func _start() -> void:
	var bgm := round.bgm
	bgm.fade(-1.0, START_LEVEL, START_FADE, false)
	round._sliders(START_SLIDERS)
	round.gate(true)
	round.world_start()
	var id := m.s16(fighter + MotionVM.F_ID)
	if m.has(MotionVM.g(G_DEMO_SIDE), 1):
		m.w8(MotionVM.g(G_DEMO_SIDE), m.u8(fighter + 0x22c0))
	if m.has(MotionVM.g(G_DEMO_FIGHTER), 4):
		m.w32(MotionVM.g(G_DEMO_FIGHTER), fighter)
	rec = record(id)
	_music(id)
	round.loops_start()
	length = frames_of(rec)
	camera_pending = true
	round.restart_fighter(fighter)
	FighterMotion.put(m, fighter, rec.get("place", Vector3.ZERO), float(rec.get("facing", 0.0)))


## FUN_001d4660 (B03) outside mode 0x10: the record's BGM -2 plays the stage's track (FUN_0027c910 on FUN_001d45f8's stage), -1
## fades the music out over 30 frames, another plays that bgm.afs file; a track plays at BGM_LEVEL with slider 4 at
## BGM_SLIDER.
func _music(id: int) -> void:
	var bgm := round.bgm
	var b: int = rec.get("bgm", BGM_STAGE)
	if b == BGM_FADE_OUT:
		bgm.fade(-1.0, 0.0, BGM_FADE_FRAMES, false)
		return
	if b == BGM_STAGE:
		bgm.play_stage(stage_of(id))
	else:
		bgm.play(b)
	bgm.set_volume(BGM_LEVEL)
	bgm.buses.set_slider(BGM_SLIDER, RoundFlow.SLIDER_LOOPS, 1, bgm.locked())
