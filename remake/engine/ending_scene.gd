class_name EndingScene
extends RefCounted
## The Standard ending: battle phase 0x19 plays the a3 scene 0x4b (Abyss, "the new last boss dies") or 0x4c (Night Terror, "last
## boss 2 dies"), docs/03 2.4.1 "The ending".  [C code: sc3_eventctrl_task_update FUN_0028db38, the event control's init
## FUN_0028e648, its update FUN_0028efb8, the fighters' prepare FUN_0028f590, the after task FUN_0028f9a0, the script's start
## FUN_0028e488, the end FUN_0028f1f8; C capture `ending_standard1.json`, tools/ending_capture.py]
##
## What the scene is: the a3 file (tools/sc3_gltf.ending_gltf -> `select/ending_NNNN.glb`: `extras.sc3_event` {script, cameras,
## frames} on the root, the MOTION chunk's clips beside the fighter's own) holds a script (chunk 0, an "EVt" file: the code at the
## offset of its header word +4), a MOTION pack (chunk 1: the clips 0x3000 .. of bank 3, FUN_001e2ed8(f, 3, chunk 1) on both
## fighters) and 16 camera tracks (chunks 2 .. 17, the event block's list +0x34).  The scene's script runs on fighter 0 (the VM's
## global registers) once per frame, restarted from its start: its waits are the event clock's window queries (0xfa1 / 0xfa3,
## `MotionQuery.EVENT`: script time t fires in the frame the clock passes 5 t).  Its commands: 4006 the screen fade, 4008 a side's
## draw flags (the draw flags +0x2334 .. +0x233c of FUN_001e1c20: the human / the computer side), 4013 the event byte +0xc (query
## 4002), 4014 the event camera track, 4017 the end flag +0xf.  The shipped scripts (a3/0075 and 0076, equal in code): at 0 both
## sides shown and camera track 0, at 390 the computer's side hidden, at 500 a 120-frame fade to black, at 740 the end.
## The fighters stand at the origin facing 0 and start the motion 0x1000 (FUN_001e6058(f, 0)): its scripts route by the scene id
## (query 4004 = 0x4b: Zasalamel's pack 0656 CALL_SCRIPT 0x104a -> NEXT_MOTION 0x1161 -> CALL_SCRIPT 0x104b -> 0x1162 the computer's
## / 0x1163 the human's, the clips 0x3002 / 0x3003 of bank 3), so the fighters' own packs decide what they play.
## Timeline in phase frames (`RoundFlow.ending_step`): frame 0 the music out and the bus slider; frame 1 the init (the tasks
## are created and the first update runs in the same pass: the scene's frame k is the phase's frame k + 1); an ended scene or
## the human side's Start (frame 2 on) ends the phase: the music fades out in 2 frames and the staff roll follows (0x2f, 30).
##
## The same controller plays the console's martial-arts demos (演武, a3/0160 and 0161, `select/exhibition_NNNN.glb`), which no
## arcade path loads (formats/a3-scene-package.md 3.3 "The martial-arts demos"): the viewer's `--exhibition` runs 0xa1 (Kilik vs
## Xianghua: the fighters' own packs route on query 4006, their ids 12 / 13) from phase 0x19's frame 0.  Their scripts add 4042
## (BGM 45 at the level 0.7) and 5003, which their argument count makes a no-op.  `--exhibition=0xa0` (リザードマン演武) runs
## two Lizardman-type fighters on one spot: Lizardman's pack 0631 routes fighter id 56 to scripts without sounds, effect lights or
## dust and every other id to those with them, both on the same clips, and the script shows side 1 to frame 536, then side 0,
## side 1's weapon still drawn (4008's third argument).  The console's scene viewer has a record of both scenes (its a2/0530, chunk
## 1; no cell of the viewer shows them): 0xa0 with Lizardman on side 1 and id 56 on side 0, stage 12 [C data + code].  Id 56 is
## Lizardman after his tail came off [C console files + capture]: his body has a stump, his weapon file the severed tail as a third
## part on buki_3, which the clips throw from the hip to the floor.  The arcade's DVD lacks both files: they come from the console's
## disc (CONSOLE_SIDE, `make console-assets`), and without them the port draws him in Lizardman's second costume (EXHIBITION_SIDES).

const PHASE := 0x19
const EVENT_WORD_PHASES := [0x16, 0x17]    # `event_words`
const SCENE_ABYSS := 0x4b                  # DAT_0041a0a0 for the final opponent Abyss (and any but Night Terror)
const SCENE_NIGHT_TERROR := 0x4c
const MAGIC := 0x74564587                  # the script file's id word ("\x87EVt")
const FILE_AT := 0x1e00000                 # the script chunk in the VM memory (no game object lives there)
const CAMERAS_AT := 0x1e10000              # the camera tracks, CAMERA_STRIDE apart
const CAMERA_STRIDE := 0x8000
const FRAME_STEP := 1.0                    # DAT_00398f70: the frame's time step (1 at 60 Hz), `cut_window`
const CAMERAS := 16
const MOTION := 0x1000                     # FUN_001e6058(f, 0): the scene's motion
const FLAG_SCENE := 8                      # sc3_set_flag(f, 8, 1, 3)
const FLAG_INPUT := 0x1e                   # sc3_set_flag(player 1, 0x1e, 1, 4): FUN_0028e488
const STEP := MotionQuery.EVENT_TICK       # +0xd: (int)(frame time x 300 + 0.5) = 5 at 60 Hz
const BANK := 3
const ASSET := "res://assets/ending_%04d.glb"   # tools/convert.py `ending` jobs (select/ending_NNNN.glb), copied by make import
const SCENE_DEMO_LIZARDMAN := 0xa0         # a3/0160 リザードマン演武: fighter id 56 (side 0) and Lizardman (side 1), pack 0631
const SCENE_DEMO_VERSUS := 0xa1            # a3/0161 対戦演武: Kilik vs Xianghua
const EXHIBITION_ASSET := "res://assets/exhibition_%04d.glb"   # tools/convert.py EXHIBITION_SCENES (select/exhibition_NNNN.glb)
const LIZARDMAN := 14
const DEMO_LIZARD_ID := 0x38               # the fighter id 0xa0's silent routing asks for (B03 info 0x427678: the aliases +0xa / +0xc
                                           # 14, age / height / weight Lizardman's, its own CHAR id +0xe 56 with no roster row)
## The martial-arts demos' sides, P1 / P2: [the fighter id the scene's routing (query 4006) reads, the id and variant k of the
## model the side is drawn with, its weapon index w (-1: the costume's)].  0xa0's as the console's scene viewer has them (its record
## 26: the human, scene side 0, id 56, the other 14, both in variant 0) [C data + code, docs/formats/a3-scene-package.md 3.3], the
## sounding set's sounds one part late in the data, also on the console.  Id 56's model here is the port's stand-in for the files
## the arcade's DVD lacks (CONSOLE_SIDE): Lizardman in his second costume, tail and all, with the first costume's weapon, side 1's,
## so that the two weapons drawn after the swap are one.
const EXHIBITION_SIDES := {
	SCENE_DEMO_LIZARDMAN: [[DEMO_LIZARD_ID, LIZARDMAN, 1, 0], [LIZARDMAN, LIZARDMAN, 0, -1]],
	SCENE_DEMO_VERSUS: [[12, 12, 0, -1], [13, 13, 0, -1]],
}
## The files of side 0 from the console's disc, its CHAR slot 672 (Lizardman without his tail) and WEAP slot 1267 (his axe, his
## shield and the tail), the console roster's row of the id 56 [C data] (tools/console_assets.py; ViewerCatalog.CONSOLE_FILES).
const CONSOLE_SIDE := {SCENE_DEMO_LIZARDMAN: ["console_fighter_0672.glb", "console_weapon_1267.glb"]}
## Their stages, layout 0: 0xa0's of the scene viewer's record 26, 0xa1's an immediate of the attract's FUN_0019c2f0(1) (the scene
## viewer's record 27 has 22) [C data + code, the console's].
const EXHIBITION_STAGES := {SCENE_DEMO_LIZARDMAN: 12, SCENE_DEMO_VERSUS: 15}
## The weight word of the severed tail in the colours of the costume and colour number k: script 0 of the pack 0632, Lizardman's
## demonstration, clears the words 1 .. 4 and sets this one [C data + C capture, console_enbu_tail1.json: k 0 and 1].
const TAIL_WORDS := {0: 1, 1: 2, 8: 3, 9: 4}
const EVENT_BGM_VOLUME := 0.7              # 4042: FUN_0027d4f0(0x3f333333) [B03] after the track's start
const ARGC_EVENT_BGM := 2                  # the command interpreter's argument counts (the id included) of 4042 ...
const ARGC_5003 := 3                       # ... and 5003 (FUN_002e97b8, the 演武 scripts pass 4: skipped)
const SCENE_ID := 0x41a6a0                 # DAT_0041a0a0 [A10 address]: the scene slot, -1 none
const SCENE_ID2 := 0x41a6a2                # DAT_0041a0a2: cleared by the controller's frame 1
const FADE_BLACK := 0
const FADE_WHITE := 1
# the event block (MotionQuery.EVENT, A10 0x41a890) and its fields
const E_CLOCK := 0
const E_PREV := 4
const E_TIME := 8                          # float: the camera's time (4014 resets it), +1 a frame
const E_PHASE := 0xc                       # byte: 4013 / query 4002
const E_STEP := 0xd
const E_END := 0xf                         # byte: 4017
const E_FLAG := 0x12                       # byte: 4032 / query 4008
const E_RUNNING := 0x10                    # s16: 1 while the script runs this frame
const E_CAMERA := 0x14                     # 4014 this frame
const E_FIGHTER := MotionQuery.EVENT_FIGHTER   # the fighter the script's fighter 0 stands for
const E_SIDES := 0x20                      # s16 per side: bit 0 the side plays the scene
const E_TRACKS := 0x34                     # the camera tracks' pointers

var round: RoundFlow
var vm: MotionVM
var m: EeMem
var scene := SCENE_ABYSS
var frames := PackedInt32Array()           # bank 3's clip lengths (the pack's table)
var code := 0                              # the script's code address
var camera_track := -1                     # the event camera track the script chose (the host plays it), -1 none yet
var camera_frame := 0.0                    # the track's frame: 4014 resets it, each frame after the script adds 1 (FUN_00224940)
var camera_changed := false                # 4014 ran this frame (the host sets the camera up again)
var started := false
var step_count := 0                        # the updates run: the scene's frame
var skipped := false                       # the human side's Start ended the scene
var _slot := 0                             # the event camera's slot object (camera_step)
var fades: Array = []                      # [colour, frames] of each 4006 that started a fade (the host's screen)


## `ex`: the ending glb root's extras.sc3_event {script, cameras, frames} (base64 chunks).
func _init(r: RoundFlow, scene_id: int, ex: Dictionary) -> void:
	round = r
	vm = r.vm
	m = r.m
	scene = scene_id
	frames = PackedInt32Array(ex.get("frames", []))
	var file := Marshalls.base64_to_raw(str(ex.get("script", "")))
	if file.size() >= 0x48 and file.decode_u32(0) == MAGIC:
		m.add(FILE_AT, file)
		code = FILE_AT + file.decode_u32(4)
	var cams: Array = ex.get("cameras", [])
	for k in mini(cams.size(), CAMERAS):
		var raw := Marshalls.base64_to_raw(str(cams[k]))
		if not raw.is_empty():
			m.add(CAMERAS_AT + CAMERA_STRIDE * k, raw)


## The scene's glb of `scene_id` (0x4b / 0x4c, the demos 0xa0 / 0xa1): {event: extras.sc3_event, extras: the root's extras
## (sc3_clip_yaw, sc3_clip_slots, sc3_clip_parents), lib: the MOTION chunk's clips (bank 3)}; empty without the file.
static func assets(scene_id: int) -> Dictionary:
	var path := asset_path(scene_id)
	if not ResourceLoader.exists(path):
		return {}
	var root := (load(path) as PackedScene).instantiate()
	var ex := {}
	for c in [root] + root.find_children("*", "", true, false):
		if c.has_meta("extras"):
			ex = c.get_meta("extras")
			break
	var ap := root.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var lib: AnimationLibrary = ap.get_animation_library(&"") if ap != null else null
	root.free()
	return {"event": ex.get("sc3_event", {}), "extras": ex, "lib": lib}


## The glb of `scene_id`: the ending's, or for a martial-arts demo the exhibition's.
static func asset_path(scene_id: int) -> String:
	return (EXHIBITION_ASSET if scene_id == SCENE_DEMO_LIZARDMAN or scene_id == SCENE_DEMO_VERSUS else ASSET) % scene_id


## The files a martial-arts demo `scene_id` plays with in `dir`: {fighter, p2} the glb files of its sides' models
## (EXHIBITION_SIDES), {weapon, p2_weapon} their weapons' ("" the costume's), {stage} the scene's (EXHIBITION_STAGES); {} for a
## scene without known fighters, "" for a missing file.  Side 0 takes the console's own files (CONSOLE_SIDE) when `dir` has them.
static func exhibition_files(scene_id: int, dir := "res://assets") -> Dictionary:
	var sides: Array = EXHIBITION_SIDES.get(scene_id, [])
	if sides.is_empty():
		return {}
	var sm := SelectModel.new(dir)
	var weapon := func(side: Array) -> String: return WeaponAttach.path_of(side[1], side[3], dir) if side[3] >= 0 else ""
	var out := {"fighter": sm.fighter_path(sides[0][1], sides[0][2]), "p2": sm.fighter_path(sides[1][1], sides[1][2]),
		"weapon": weapon.call(sides[0]), "p2_weapon": weapon.call(sides[1]), "stage": sm.stage_path(Vector2i(EXHIBITION_STAGES[scene_id], 0))}
	var own: Array = CONSOLE_SIDE.get(scene_id, []).map(func(f: String) -> String: return "%s/%s" % [dir, f])
	if not own.is_empty() and own.all(func(p: String) -> bool: return ResourceLoader.exists(p)):
		out.fighter = own[0]
		out.weapon = own[1]
	return out


## The fighter id side `i` of the scene runs its routing with: a stand-in's (EXHIBITION_SIDES: drawn with another id's model) when
## the side's fighter `own` is that model's, else `own` (a fighter the command line picked keeps its own).
func routing_id(i: int, own: int) -> int:
	var sides: Array = EXHIBITION_SIDES.get(scene, [])
	return sides[i][0] if i < sides.size() and own == sides[i][1] else own


## The scene of a Standard run's final opponent (FUN_001a7e10: Night Terror 0x27 -> a3 0x4c, else 0x4b).
static func scene_of(final_id: int) -> int:
	return SCENE_NIGHT_TERROR if final_id == StandardRun.NIGHT_TERROR else SCENE_ABYSS


## Whether the running scene's pose step reads the event block's side words (FighterMotion.eval_flags): the battle phases 0x16 /
## 0x17 do [C code, B03 FUN_001df440].  The console plays the martial-arts demos in 0x16 [C capture], the port in PHASE.
static func event_words(m: EeMem) -> bool:
	return m.s32(MotionVM.g(RoundFlow.G_PHASE)) in EVENT_WORD_PHASES or EXHIBITION_SIDES.has(m.s16(MotionVM.g(SCENE_ID)))


func _ev(off := 0) -> int:
	return MotionVM.g(MotionQuery.EVENT) + off


## The controller's frame 0 (sc3_eventctrl_task_update, DAT_0041972c == 0): the bus 4 slider to 0.9 in a frame
## (FUN_002785d8(0.9, 4, 1)) and the music stopped (FUN_0027d4d0).  The load it waits for (FUN_001ead18) is instant here.
func frame0() -> void:
	round.bgm.buses.set_slider(0.9, RoundFlow.SLIDER_LOOPS, 1, round.bgm.locked())
	round.bgm.stop()


## Frame 1: the controller's tasks are created (FUN_0028e590 / FUN_0028f950; DAT_0041a0a2 = 0; the event byte +0x13 = 1) and the
## event control's init runs (FUN_0028e648 with FUN_0028e330's set-up): the clock 0 and the previous -1, the time 0, the bytes
## cleared, the step byte, the camera tracks' list, the scene's slot as the event id (the motion scripts' query 4004), and for
## the scenes from 0x40 the fighters: bank 3 (the MOTION chunk), placed at the origin facing 0 (FUN_001e3188(0, 0, 0, f),
## FUN_001e3250(0, f)), the side words (bit 0, +8 words) set, motion 0x1000, flag 8.  The first update follows in the same pass.
func start() -> void:
	started = true
	m.w16(MotionVM.g(SCENE_ID), scene)
	m.w16(MotionVM.g(SCENE_ID2), 0)
	m.w32(_ev(E_CLOCK), 0)
	m.w32(_ev(E_PREV), -1)
	m.wf(_ev(E_TIME), 0.0)
	m.w8(_ev(E_PHASE), 0)
	m.w8(_ev(E_STEP), STEP)
	m.w8(_ev(E_END), 0)
	m.w16(_ev(E_RUNNING), 0)
	for k in CAMERAS:
		m.w32(_ev(E_TRACKS + 4 * k), CAMERAS_AT + CAMERA_STRIDE * k if m.has(CAMERAS_AT + CAMERA_STRIDE * k, 4) else 0)
	for i in 2:
		var f := round.fighters[i]
		m.w16(f + MotionVM.F_ID, routing_id(i, m.s16(f + MotionVM.F_ID)))
		round.vm.packs[FighterMotion.PACK_EVENT + FighterMotion.PACK_SIDE * i] = frames
		m.w32(f + MotionVM.F_PACKS + 4 * BANK, FighterMotion.PACK_EVENT + FighterMotion.PACK_SIDE * i)
		FighterMotion.put(m, f, Vector3.ZERO, 0.0)
		m.w16(_ev(E_SIDES + 2 * i), 1)
		m.w16(_ev(E_SIDES + 8 + 2 * i), 1)
		round.special_motion(f, MOTION)
		vm.set_flag(f, FLAG_SCENE, 1, 3)
		if scene == SCENE_DEMO_LIZARDMAN and m.s16(f + MotionVM.F_ID) == DEMO_LIZARD_ID:
			_one_tail(f)
	round.world_stop()                                  # FUN_001ddb90: the world's tasks end (the fighters overlap at the origin)
	update()


## The one tail of fighter `f`'s costume left on his weapon (TAIL_WORDS), by the same command 4050 the demonstration's script uses.
## The remake's own step: the scene never calls 4050 and leaves all four tails on, one over another, so that the last costumes'
## blue shows on the green fighter [C capture on an image patched to start it: no menu or attract of the console does].
func _one_tail(f: int) -> void:
	var own: int = TAIL_WORDS.get(m.s16(f + 0x232e), 0)
	for i: int in TAIL_WORDS.values():
		MotionCmd.weapon_weight(vm, f, i, int(i == own))


## The event control's update (FUN_0028efb8 with FUN_0028f590 and FUN_0028e488): the running flag off, then with the fighters
## ready (instant here) the human's input flag, the script's fighter and the script started again from its top with the running
## flag on (sc3_mscript_start(0, script)); the script's commands run through `command`.  Then the springs' resets
## (`spring_resets`), script or not.
func update() -> void:
	camera_changed = false
	m.w16(_ev(E_RUNNING), 0)
	if code != 0:
		vm.set_flag(round.fighters[0], FLAG_INPUT, 1, 4)
		m.w32(_ev(E_FIGHTER), round.fighters[0])
		vm.mscript_start(0, code)
		m.w16(_ev(E_RUNNING), 1)
		step_count += 1
	spring_resets()


## FUN_0028efb8's loop over the scene's fighters (DAT_0041ad10, four slots; the port's two) [B03 0x28efb8]: a side whose word
## (+0x20 + 2 i) has bit 1 clear and bit 0 set (it plays the scene) gets the springs' reset request (FUN_001e8f60:
## FighterMotion.F_SPRING_RESET = 1) on a frame whose script set a camera track (+0x14) or whose time +8 falls in a cut of the
## event camera's track (`cut_window`), so the hair and cloth start at rest in each new shot.  A side word with bit 1 calls
## sc3_fighter_ready instead: no shipped command sets it, so it is only logged.  [C code]
func spring_resets() -> void:
	var t := m.f32(_ev(E_TIME))
	var cut := m.s32(_ev(E_CAMERA)) != 0 or cut_window(t)
	for i in round.fighters.size():
		var f: int = round.fighters[i]
		var w := m.u16(_ev(E_SIDES + 2 * i))
		if w & 2:
			vm.log_unknown("event side word 0x%x (sc3_fighter_ready)" % w)
		elif cut and w & 1:
			m.w32(f + FighterMotion.F_SPRING_RESET, 1)


## FUN_00224d18 [B03 0x224d18] (time t, sub-camera 3's slot object, null): the track at the slot's +0x74 (the event track,
## `track_address`: ThrowCamera.setup_event_track puts it there) holds a cut count u16 +0x48 and the cut frames u16 +0x4a ..;
## t is in a cut's window when cut + 1 - DAT_00398f70 < t <= cut + 1 (the frame after the cut, at the frame step 1).  The
## function also stores the two list pointers in the slot's +0x2c / +0x30.  [C code]
func cut_window(t: float) -> bool:
	var trk := track_address()
	if trk == 0 or not m.has(trk + 0x48, 2):
		return false
	if _slot != 0:
		m.w32(_slot + 0x2c, trk + 0x48)
		m.w32(_slot + 0x30, trk + 0x4a)
	for k in m.u16(trk + 0x48):
		var c := float(m.u16(trk + 0x4a + 2 * k) + 1)
		if c - FRAME_STEP < t and t <= c:
			return true
	return false


## The after task (FUN_0028f9a0, priority 0x15e), while the script ran this frame: the previous clock := the clock, the event
## camera's frame advanced when the script did not set a track this frame (FUN_00224940; a track set by 4014 has frame 0 now),
## the clock += the step byte, the time += 1.
func after() -> void:
	for f in round.fighters:                                         # the fighter's model task (FUN_001e1878, every frame, after the update):
		m.w32(f + RoundFlow.F_SHOWN_3, 1)                            # +0x233c = 1 in a battle scene of the modes 0, 1 and 5 up, whatever 4008 set [C code + capture]
	if m.s16(_ev(E_RUNNING)) != 1:
		return
	m.w32(_ev(E_PREV), m.s32(_ev(E_CLOCK)))
	if m.s32(_ev(E_CAMERA)) == 0 and camera_track >= 0:
		camera_frame += 1.0
		var total := m.s32(_slot + 0x294) if _slot != 0 else 0       # the track's frame total (ThrowCamera._segments): the last frame holds
		if total > 0 and camera_frame >= float(total):
			camera_frame = float(total - 1)
	m.w32(_ev(E_CAMERA), 0)
	m.w32(_ev(E_CLOCK), m.s32(_ev(E_CLOCK)) + m.u8(_ev(E_STEP)))
	m.wf(_ev(E_TIME), m.f32(_ev(E_TIME)) + 1.0)


## The scene's clock in frames (the capture's `ev` +0x10 / 5).
func clock() -> int:
	return m.s32(_ev(E_CLOCK)) / STEP


## The end flag (4017): the controller ends the scene (sc3_eventctrl_task_update from its frame 2: `+0xf`, or the human side's
## Start).
func ended() -> bool:
	return m.u8(_ev(E_END)) != 0


## The side `slot` of the scene's commands (4008): 0 the human's, 1 the computer's (DAT_00419d16 / DAT_00419d15 outside battle
## phase 0x17); below 4 anything else is the index itself.  A bout without a human side (DAT_00419d16 -1) counts side 0.
func side_fighter(slot: int) -> int:
	var h := vm.gs8(RoundFlow.G_HUMAN_SIDE)
	if h < 0:
		h = 0
	if slot == 0:
		return round.fighters[h]
	if slot == 1:
		return round.fighters[1 - h]
	return round.fighters[slot] if slot >= 0 and slot < round.fighters.size() else 0


## The scene's commands (Bout.on_event): 4006 FADE_OUT(frames, colour, flag), 4008 (slot, on, [weapon=-1]): FUN_001e1c20's draw
## flags of the side (the weapon's -1: on), 4013 the event byte +0xc, 4014 the event camera track (+0x14 = 1, the time +8 = 0),
## 4017 the end flag, 4032 the byte +0x12, 4042 (id) the music: the event track `id` (Bgm.play_event, FUN_0027cb38 [B03]) at the
## level 0.7, 5003 with 3 arguments FUN_002e97b8 (not ported; the 演武 scripts' 4 make it a no-op).  Anything else the shipped
## scripts do not call is logged.
func command(id: int, args: PackedInt32Array) -> void:
	match id:
		4006:
			var colour := EeMem.s16v(args[2]) if args.size() > 2 else FADE_BLACK
			var n := EeMem.s16v(args[1]) if args.size() > 1 else 0
			if colour == FADE_BLACK or colour == FADE_WHITE:
				fades.append([colour, n])
				if round.screen != null:
					var c := float(colour)
					round.screen.start(c, c, c, ScreenFade.TO_COLOR, n)
		4008:
			if args.size() >= 3:
				var f := side_fighter(EeMem.s16v(args[1]))
				if f != 0:
					round.show(f, EeMem.s16v(args[2]) != 0, EeMem.s16v(args[3]) if args.size() > 3 else -1)
		4013:
			m.w8(_ev(E_PHASE), args[1] if args.size() > 1 else 0)
		4014:
			var t := EeMem.s16v(args[1]) if args.size() > 1 else 0
			if t >= 0 and t < CAMERAS:
				camera_track = t
				camera_frame = 0.0
				camera_changed = true
				m.w32(_ev(E_CAMERA), 1)
				m.wf(_ev(E_TIME), 0.0)
		4017:
			m.w8(_ev(E_END), 1)
		4032:
			m.w8(_ev(E_FLAG), 1)
		4042:
			if args.size() == ARGC_EVENT_BGM:
				round.bgm.play_event(EeMem.s16v(args[1]))
				round.bgm.set_volume(EVENT_BGM_VOLUME)
		5003:
			if args.size() == ARGC_5003:
				vm.log_unknown("event command 5003 (FUN_002e97b8)")
		_:
			vm.log_unknown("event command %d" % id)


## The scene's camera for the host (director mode 0xf with 4014: ThrowCamera.setup_event_track on the views at `root`, the
## GameCamera `game_cam` kept as the bout's): a track chosen sets it up on sub-camera 3 alone, then each frame the track plays at
## `camera_frame` (ThrowCamera.track_slot, motion_step) and the views blend (CameraBlend).  False before the first 4014.
func camera_step(tc: ThrowCamera, root: int, game_cam: int) -> bool:
	if camera_track < 0:
		return false
	if camera_changed or _slot == 0:
		ThrowCamera.setup_bout(m, root, game_cam)
		_slot = ThrowCamera.setup_event_track(m, root, track_address())
		m.w32(root + 0xf8 + 4 * ThrowCamera.MOTION_VIEW, 0)         # the track's camera takes the MotionCamera's memory
		for k in 8:
			tc.set_weight(k, 1.0 if k == ThrowCamera.ORBIT_VIEW else 0.0)
	m.wf(_slot + 4, camera_frame)
	tc.track_slot(_slot)
	tc.motion_step(root + 0x1400)
	CameraBlend.blend(m, root)
	return true


## The camera track's address in the VM memory for the host's ThrowCamera.setup_event_track.
func track_address() -> int:
	return CAMERAS_AT + CAMERA_STRIDE * camera_track if camera_track >= 0 else 0


## The end of the controller (sc3_eventctrl_task_update once +0xf is set or Start is pressed): the music fades out in 2 frames
## (FUN_0027d5e8(-1, 0, 2, 1)), the scene's slot is -1 again, the next scene is the staff roll (0x2f, 30 frames; GameFlow).
func finish() -> void:
	round.bgm.fade(-1.0, 0.0, 2, true)
	m.w16(MotionVM.g(SCENE_ID), -1)
