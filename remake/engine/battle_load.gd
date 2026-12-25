class_name BattleLoad
extends RefCounted
## The battle load (docs/03 2.4.1 "The battle load"): a game's battle starts in the memory profile 2 (FUN_001a8b10(2)), where
## scene 8's load step (FUN_001a7e30's case 2, `_scene`) holds the battle phase at 0 every frame and a counter DAT_00419d04 runs
## from the first frame both fighters are ready, while the loading task (FUN_001eb210: class 0x4c4d68, init FUN_001eb2f0, step
## FUN_001eb310, exit FUN_001eb750, `_task`) counts its own frames.  The load ends at the first frame the task's state word
## DAT_0042a5f4 is 0 or 3 or more: the profile goes back to 1 and the battle goes on in phase 6 (RoundFlow.battle_start; phase 1
## for an attract bout).  The counter's frames: 0 the set-up, 8 the system sound 0x1c, 0x47 entry 1 of the player's opponent's own
## bank (FUN_0027d1b0(0, f, 1): the computer's fighter, or with DAT_00419d12 set the incumbent's opponent), 0x5b both fighters'
## eyelids shut (FUN_001d4168(f, 0)); the sounds need a player's bout without the result lock (DAT_00419d1c = 0, DAT_00419d4c = 0)
## outside the modes 7 / 10 / 0xf / 0x10 / 0x13, a versus with a boss and Legend's DAT_0041a7f0 [C code; the captures
## load_standard1.json / load_attract1.json: the scene step runs before the task in a frame, the task's first step in the frame
## the load starts, the counter starts 20 / 31 frames in and reaches 0x47 and 0x5b, the state word 2 at the task's step 165, 3
## at 171 (state 2 waits for the camera table's slot 8, `_stage_ready`), phase 6 / 1 at the load's frame 172].
## The port loads its files before the bout: the fighters are ready at the load's frame 0, so the counter is the task's frame.  The
## stage loader (sc3_stage_load_task [B03 0x1e9850], `_loader`) waits in its state 3 (DAT_00419c9c, the stage's files in) for the
## task's state word to leave 1, then goes to 5 and reads the stage's cameras into the camera table's slot 8 (FUN_00223e18 [B03]:
## an olk read whose task sets the slot's +0x8c); the read takes CAMERA_READ frames in the game [C: three captures], so the task's
## state word 3 comes at its step 171 and the battle goes on at frame 172, as in the game.
## The screen: the task's creation loads the VS picture (`picture`, FUN_001ebb38: a2 slot 0x35 / 0x47 / 0x48 into the pool
## DAT_0041b1e4), its state 0's first step starts the sprite sub-task 0x4c4d70 (FUN_001eb768: sprite 0x2a of that pool at (320, 224),
## the whole 640 x 448 frame), which lives as long as the task (`showing`); state 1 draws NOW LOADING (FUN_00192280(608, 400, 0),
## text 0x600014c) in some modes only (`loading_text`).  [C code]
## The VS set-up (`_vs_setup`, the counter's frame 0 of FUN_001a7e30 [B03 0x1a7e70]): the fighters' battle counters (FUN_001aa890,
## `battle_counts`), the wind root's scale +0x54 at 0.2 (`wind`, FUN_0012f658(0.2, 0, 128): the wind, not a light), the VS draw
## mode DAT_00391a8c = 1 (`posed`: the render tags each model's draw so the picture fills only the pixels no fighter covers, the
## draw list FUN_001050e8 [L: the tags' use]), the director's mode 4 with sub-camera 5 alone (FUN_00227728 type 1, FUN_00227068),
## an AttentionCamera on VS_TARGET at VS_DISTANCE with its angles 0 (the host's camera), the light table of a2/0003 (FUN_001ea6a8(1)
## -> FUN_0022b770, the host's lights), and per fighter in the battle: drawn as `shown` (FUN_001e1c28), the stand of the table
## VS_PLACES (`vs_place`, FUN_001a7b58), the values 7 = 0 and 8 = 3, the fighter reset (FUN_001e3d88: its counters, then
## FUN_001d6918, which writes 7 / 8 back to 1; the VS clips then write 0 / 2, vs_load1.json), the common KH11 (a5/0000
## chunk 0, mapped by the host at COMMON_KH11_AT: `map_common`) with a5/0000's clip pack in bank 2 and the motions 0 / -1, which in
## scene 8 under the profile 2 pick each fighter's VS pose from the common pack.  While the fighters are not ready the counter's
## -1 frames keep both at the table's stand or the waiting stand.  The task's state word 3 lifts both to y LIFT (outside mode
## 0x13, out of the camera's view); the end brings the stage's light table back (FUN_0022b770 on the stage's chunk 2), the wind to
## 1 and the draw mode to 0; phase 6's frame 0 gives each fighter its own KH11 back (RoundFlow.match_reset, FUN_001e1ed8).
## [C code; C capture vs_load1.json (Standard, Zasalamel id 36 vs Raphael id 21): the stands, the clips 0x1402 / 0x13e7, the wind
## word, sub-camera 5 alone, the lift at the state word 3, the own KH11 and the round-1 places at phase 6]
## The screen's fades (ScreenFade on RoundFlow.screen, the arcade's; docs/05 3.3): FUN_001a7cc8's (`_cc8`) and the set-up's from
## the colour in 60 frames.  The tasks of the modes 0x1a / 0x1b run in the viewer (LegendLoad, LoadHelp).  The counter's frame 0
## stops each present side's sounds (FUN_0027c7e0(side, 2, 0) [B03]), which the port needs not: each bout is a new viewer scene.
## Not modelled [C code, B03]: FUN_0012ac70, which makes the bout's camera task, and the flag DAT_00398f51 (BoutCameras runs that
## order in every bout, docs/05 3.2 "The frame's order"), and 0x398f5c; at the end the sound driver's
## mode (FUN_0027d8b0) and the bus 1's FX send (FUN_002799a8: the stage's reverb depth), the port having no FX model.  The end starts the stage's loops' bus 11 ramp (FUN_0027c690, SoundBus.loops_start; live:
## their word from 0 at phase 6's frame 0, sound_state1.json); the set-up puts slider 4 (the loops' bus) at 0 in one frame
## (FUN_00278b90(0, 4, 1)).
## The music (Bgm, docs/05 5.1 "The battle's BGM"): the set-up sets the BGM's level to 0, the counter's frame 0 (or the first frame
## the fighters are hidden) starts the jingle at 0.63 in a player's bout (FUN_001a7cc8, `_music`), the end the stage's track
## (FUN_0027cec8 on the stage word DAT_00419c88) before phase 6.  [C code]

const G_PROFILE := MotionVM.G_MODE        # DAT_00419d02 (s16): 2 while a battle loads, 1 when it runs
const G_COUNTER := 0x419d04               # DAT_00419d04: the load step's counter, -1 until both fighters are ready
const G_TASK := 0x42a5f4                  # DAT_0042a5f4: the loading task's state, 1 from its init, 2 / 3 at its end, 0 after
const G_TASK_KIND := 0x42a5f8             # DAT_0042a5f8: its kind (FUN_001eb1f0), -1 without a task
const PROFILE_RUN := 1
const PROFILE_LOAD := 2
const KIND_NONE := -1                     # FUN_001a8b10(2)'s kind: none in mode 0xf, 1 with a boss, 2 in the modes 10 / 0x10 /
const KIND_PLAIN := 0                     # 0x13, else 0 (the modes 0x1a / 0x1b start their own tasks first)
const KIND_BOSS := 1
const KIND_EVENT := 2
const EVENT_MODES := [10, 0x10, 0x13]
const EXHIBITION_MODE := 0x13             # the console's attract exhibition (a3 0xa1, FUN_0019c2f0)
const MODE_NO_TASK := 0xf
const QUIET_MODES := [7, 10, 0xf, 0x10, 0x13]   # neither shown nor voiced (bVar9 = bVar2 = false)
const STREAM_MODES := [0x1b, 1]          # the task's stream wait with DAT_0041a7f0 set: Legend, Standard (GameFlow.MODE_*)
# DAT_0041a7f0 (KoReplay.G_DEMO, u8): Legend's stream case here [open: its meaning]; the bosses: KoReplay.BOSSES.
const STREAM_UNTIL := 0x13e               # ... while the counter is at most this
const STREAM := 0x17c                     # FUN_001a7cc8: the stream of that case (bgm.afs 380) at the level STREAM_LEVEL, ...
const STREAM_LEVEL := 0.559999943         # (FUN_0027cfe0 then sets 1.0)
const JINGLE_LEVEL := 0.629999936         # ... else the jingle Bgm.JINGLE at this level
const SOUND_AT := 8                       # the counter's frames
const VOICE_AT := 0x47
const EYES_AT := 0x5b
const SYSTEM_SOUND := 0x1c                # FUN_0027ca38(0x1c, 0)
const VOICE_ENTRY := 1                    # FUN_0027d1b0(0, f, 1)
const F_LOADED := 0x2340                  # fighter: in the battle (FighterMotion sets it)
const SPRITE_STEPS := 0x28                # task state 0: steps 0 .. 40 (step 0 starts the sprite)
const READY_AT := 0xf6                    # task state 1: two counts a step, the check once the count + 1 reaches 246 (step 163)
const DONE := 3                           # the task's state word that ends the load
const G_STAGE_LOAD := 0x419c9c             # DAT_00419c9c [B03 0x41969c]: the stage loader's state (sc3_stage_load_task)
const STAGE_WAITING := 3                   # its files in, waiting for the loading task's state word to leave 1 (FUN_001ead18)
const STAGE_IN := 5                        # the stage in (FUN_001ea5d0 [B03 0x1ea0e8]: state 5 and DAT_00419cbc)
const CAMERA_READ := 5                     # frames from state 5 to the slot 8 flag (the cameras' olk read) [C: three captures]
const PICTURE := 0x35                     # FUN_001ebb38(-1): the VS picture's a2 slot (a2/0053) ...
const PICTURE_BATTLES := {9: 0x47, 8: 0x48}   # ... mode 1's battles 9 / 8 (DAT_00419d20): a2/0071, a2/0072
const PICTURE_LEGEND := 0x47              # ... mode 0x1b with DAT_0041a7f0 set (FUN_00300088 not 0)
const TEXT_MODES := [7, 10, 0x10, 0x13]   # FUN_001eb310 state 1: NOW LOADING in these modes, ...
const QUICK_MODES := [10, 0x13]           # the remake's quick load (`quick`): the demonstration and the exhibition
const TEXT_PROFILE := 4                   # ... else with the profile DAT_00419d02 at 4, ...
const TEXT_MODE_IF := 0x14                # ... in mode 0x14 when DAT_00419d24 is not 1; never with DAT_0041ad74 set
const G_TEXT_IF := 0x419d24
const G_TEXT_OFF := 0x41ad74
## The VS set-up's stands (FUN_001a7b58: the table DAT_00422390 [B03 0x421d90], FUN_001e3818 with it): per row (the fighter's id
## +0x2322 less 1, an id above VS_HIGH less 0x11; +0x2320 = VS_ROW_ID takes that id's row) the two sides' (x, y, z, facing); the
## rows of the ids the game has no stand for are zero.  [C image]
const VS_PLACES := [
		[Vector4(-0.479999989, 2.06999993, -0.25, 0.0599999987), Vector4(0.329999983, 2.06999993, -0.25, -0.0199999996)],
		[Vector4(-0.409999996, 2.11999989, -0.299999982, 0.0699999928), Vector4(0.409999996, 2.11999989, -0.299999982, 0.0)],
		[Vector4(-0.379999995, 2.05999994, -0.299999982, 0.0599999987), Vector4(0.419999987, 2.05999994, -0.309999973, 0.0)],
		[Vector4(-0.409999996, 2.0999999, -0.379999995, 0.0599999987), Vector4(0.469999999, 2.0999999, -0.379999995, -0.00999999978)],
		[Vector4(-0.379999995, 2.0999999, -0.309999973, 0.0599999987), Vector4(0.439999998, 2.0999999, -0.309999973, -0.0299999993)],
		[Vector4(-0.459999979, 2.0999999, -0.429999977, 0.0199999996), Vector4(0.419999987, 2.0999999, -0.429999977, -0.049999997)],
		[Vector4(-0.429999977, 2.0999999, -0.409999996, 0.0599999987), Vector4(0.379999995, 2.0999999, -0.409999996, -0.00999999978)],
		[Vector4(-0.5, 2.04999995, -0.75999999, 0.0599999987), Vector4(0.539999962, 2.04999995, -0.75999999, -0.0199999996)],
		[Vector4(-0.479999989, 2.0999999, -0.469999999, 0.139999986), Vector4(0.479999989, 2.0999999, -0.469999999, 0.0699999928)],
		[Vector4.ZERO, Vector4.ZERO],
		[Vector4(-0.429999977, 2.0999999, -0.379999995, 0.0599999987), Vector4(0.429999977, 2.0999999, -0.379999995, -0.0199999996)],
		[Vector4(-0.389999986, 2.07999992, -0.419999987, 0.0599999987), Vector4(0.479999989, 2.07999992, -0.419999987, 0.0)],
		[Vector4(-0.379999995, 2.0999999, -0.279999971, 0.199999988), Vector4(0.449999988, 2.0999999, -0.279999971, 0.129999995)],
		[Vector4(-0.459999979, 2.0999999, -0.75, 0.379999995), Vector4(0.73999995, 2.0999999, -0.75, 0.309999973)],
		[Vector4(-0.469999999, 2.04999995, -0.389999986, 0.0599999987), Vector4(0.409999996, 2.04999995, -0.389999986, -0.00999999978)],
		[Vector4.ZERO, Vector4.ZERO],
		[Vector4(-0.359999985, 2.02999997, -0.399999976, 0.0599999987), Vector4(0.419999987, 2.04999995, -0.399999976, 0.00999999978)],
		[Vector4(-0.5, 2.11999989, -0.599999964, 0.0), Vector4(0.5, 2.11999989, -0.599999964, -0.0699999928)],
		[Vector4.ZERO, Vector4.ZERO],
		[Vector4(-0.429999977, 2.1099999, -0.419999987, 0.0299999993), Vector4(0.429999977, 2.1099999, -0.419999987, -0.0199999996)],
		[Vector4(-0.389999986, 2.06999993, -0.279999971, 0.049999997), Vector4(0.389999986, 2.06999993, -0.279999971, -0.0199999996)],
		[Vector4(-0.369999975, 2.04999995, -0.179999992, 0.0), Vector4(0.369999975, 2.04999995, -0.179999992, -0.0699999928)],
		[Vector4(-0.359999985, 2.02999997, -0.129999995, 0.0399999991), Vector4(0.359999985, 2.02999997, -0.129999995, -0.0299999993)],
		[Vector4.ZERO, Vector4.ZERO], [Vector4.ZERO, Vector4.ZERO],
		[Vector4(-0.48999998, 2.02999997, -0.279999971, 0.0899999961), Vector4(0.349999994, 2.02999997, -0.279999971, 0.0199999996)],
		[Vector4.ZERO, Vector4.ZERO], [Vector4.ZERO, Vector4.ZERO], [Vector4.ZERO, Vector4.ZERO],
		[Vector4(-0.599999964, 2.06999993, -0.539999962, 0.119999997), Vector4(0.389999986, 2.06999993, -0.539999962, 0.049999997)],
		[Vector4.ZERO, Vector4.ZERO], [Vector4.ZERO, Vector4.ZERO], [Vector4.ZERO, Vector4.ZERO],
		[Vector4(-0.409999996, 2.06999993, -0.279999971, 0.0399999991), Vector4(0.409999996, 2.06999993, -0.279999971, -0.0299999993)],
		[Vector4(-0.389999986, 2.0999999, -0.209999993, 0.0299999993), Vector4(0.389999986, 2.0999999, -0.209999993, -0.0399999991)],
		[Vector4(-0.479999989, 2.1099999, -0.50999999, 0.00999999978), Vector4(0.429999977, 2.14999986, -0.50999999, -0.0599999987)],
		[Vector4(-0.459999979, 2.06999993, -0.549999952, 0.0699999928), Vector4(0.459999979, 2.06999993, -0.549999952, 0.0)],
		[Vector4(-0.389999986, 2.08999991, -0.50999999, 0.049999997), Vector4(0.529999971, 2.08999991, -0.50999999, -0.0199999996)],
		[Vector4.ZERO, Vector4.ZERO], [Vector4.ZERO, Vector4.ZERO], [Vector4.ZERO, Vector4.ZERO], [Vector4.ZERO, Vector4.ZERO],
		[Vector4.ZERO, Vector4.ZERO], [Vector4.ZERO, Vector4.ZERO], [Vector4.ZERO, Vector4.ZERO], [Vector4.ZERO, Vector4.ZERO],
		[Vector4.ZERO, Vector4.ZERO],
		[Vector4(-0.429999977, 2.11999989, -0.349999994, 0.0899999961), Vector4(0.409999996, 2.11999989, -0.349999994, 0.0199999996)]]
const VS_ROW_ID := 0x25
const VS_HIGH := 0x30
const VS_WAIT_X := 0.469999999            # not ready: x -/+ this (P1 facing 0, P2 -0), z 0, the speeds and push zeroed, ...
const VS_WAIT_Y := 2.14999986             # ... y this for a drawn fighter (+0x2334), ...
const VS_WAIT_HIDDEN_Y := 12.1499996      # ... else this
const VS_WAIT_P2_FACING := 0x80000000     # DAT_004c1c04 [B03]: -0.0
const VS_VALUES := [[7, 0], [8, 3]]       # sc3_set_value(f, 7, 0, 4) and (f, 8, 3, 4); the fighter reset right after writes 1 / 1
const VS_VALUE_MODE := 4
const VS_WIND := 0.199999988              # the wind root's +0x54 (DAT_0042a7f0) while the load poses, ...
const RUN_WIND := 1.0                     # ... and from its end
const UNWRITTEN := -1.0                   # `wind` before the load writes the root's scale
const VS_TARGET := Vector3(0.0, 2.26999998, 0.0)   # sub-camera 5: its target (vtable +0x8c), pitch / yaw / roll 0, ...
const VS_DISTANCE := 1.42999995           # ... and distance (FUN_00133aa0)
const VS_VIEW := 5
const VS_LIGHTS := 1                      # FUN_001ea6a8(1): chunk 1 of DAT_00429e30 [B03], a2/0003 (convert.py 'screens')
const LIFT := 20.0                        # FUN_001eb310 state 2: both fighters' +0x4424 with the state word 3, ...
const LIFT_MODE := 0x13                   # ... outside this mode
const COMMON_KH11_AT := 0x01a00000        # the common KH11 (a5/0000 chunk 0) as the host maps it (`map_common`)
const F_BATTLES := 0x39a8                 # FUN_001aa808: the battles a side loaded (its +0x22c6 = 0), ...
const F_BATTLES_NO_HUMAN := 0x39ac        # ... and those with DAT_00419d12 set
const F_CPU := 0x22c6
const COUNT_ALL_MODE := 0xf               # mode 0xf counts every side, the modes 0x15 / 0x16 none
const COUNT_NONE := [0x15, 0x16]

var round: RoundFlow
var vm: MotionVM
var m: EeMem
var state := 0                            # the task's +0x54
var count := 0                            # the task's +0x58
var task_alive := false
## The remake's choice (not the game's): the loads of QUICK_MODES, whose screen is the VS picture with NOW LOADING alone (no
## fighter shown, no name, no sound), skip the task's floor (state 0's 41 steps, state 1's count to READY_AT: 163 steps whatever
## is in) and draw no picture, so the demonstration or the exhibition fades in from black as soon as the stage is in (the slot 8
## read).  The console's mode-10 load runs 140 .. 166 frames, the counter to 137 / 159 / 161 for Setsuka / Tira / Zasalamel on
## every run (C capture console_enbu_2.json): its files read behind that screen (L: the length follows the fighter); the port has
## its files in before the bout, so the arcade task's floor would show nothing loading.  `quick_screens` false (`--now-loading`) keeps the game's screen and its 173 frames.
static var quick_screens := true
var quick := false
var camera_wait := -1                     # frames left of the slot 8 read, -1 before it starts
var jingle_pending := true                # DAT_005237b8: the jingle not started yet
var posed := false                        # DAT_00391a8c: the VS draw mode, from the set-up to the end (the host's camera, lights,
                                          # picture behind the fighters)
var wind := UNWRITTEN                     # the wind root's scale +0x54 the load leaves (the host's StageWind.scale);
                                          # UNWRITTEN before its VS set-up: the root keeps the scale the scene before left
var vs := VsTexts.new()                    # the VS screen's texts (FUN_0019fd40: the scene step's call before the dim's wait)


## FUN_001a8b10(2): the profile 2 with its counter at -1, the world stopped, phase 0, the HUD off, both fighters hidden and the
## loading task of the battle's kind, the BGM's level 0 (FUN_0027daa8(0)), slider 4 to 0 (FUN_00278b90(0, 4, 1): the stage's
## loops silent until phase 6's slider 4), the reverb's (FUN_0027a038).  Not ported: the effect and sound resets (FUN_00210690,
## FUN_0027c848), the mission / battle copies DAT_00419d22 / 0x419e48 / 0x419d20, the computer's sides of the modes
## 10 / 0x10.
func _init(r: RoundFlow) -> void:
	round = r
	vm = r.vm
	m = r.m
	round.bgm.set_volume(0.0)
	round.bgm.buses.set_slider(0.0, 4, 1, round.bgm.locked())
	round.bgm.buses.set_reverb()
	if not m.has(MotionVM.g(G_STAGE_LOAD), 4):
		m.alloc(MotionVM.g(G_STAGE_LOAD), 4)
	m.w32(MotionVM.g(G_STAGE_LOAD), STAGE_WAITING)     # the port's stage files are in before the bout
	if not m.has(MotionVM.g(G_TASK), 8):              # the boot's state: no task
		m.alloc(MotionVM.g(G_TASK), 8)
		m.w32(MotionVM.g(G_TASK_KIND), KIND_NONE)
	m.w16(MotionVM.g(G_PROFILE), PROFILE_LOAD)
	m.w32(MotionVM.g(G_COUNTER), -1)
	round.world_stop()                                  # FUN_001ddbb0: no world step until phase 7 (the VS stands hold)
	round.set_phase(0)
	m.w16(MotionVM.g(RoundFlow.G_HUD), 0)
	round.gate(true)                                    # scene 8's init (FUN_0019e550 [B03])
	for f in round.fighters:
		round.show(f, false)
	quick = quick_screens and vm.gs16(HitReact.G_MODE_ID) in QUICK_MODES
	var kind := task_kind()
	if kind != KIND_NONE:
		_task_create(kind)


## FUN_001a8b10(2)'s kind of the loading task.
func task_kind() -> int:
	if boss():
		return KIND_BOSS
	var mode := vm.gs16(HitReact.G_MODE_ID)
	if mode in EVENT_MODES:
		return KIND_EVENT
	return KIND_NONE if mode == MODE_NO_TASK else KIND_PLAIN


## FUN_001eb1f0: the running task's kind DAT_0042a5f8, KIND_NONE where no load has mapped the word (a world in the profile 2
## without a BattleLoad, as a capture of the game's load, reads no task).
static func task_kind_now(mem: EeMem) -> int:
	var a := MotionVM.g(G_TASK_KIND)
	return mem.s32(a) if mem.has(a, 4) else KIND_NONE


## FUN_0022c5e8: a boss (Inferno, Abyss, Night Terror) on either side.
func boss() -> bool:
	for f in round.fighters:
		if m.s16(f + 0x2320) in KoReplay.BOSSES:
			return true
	return false


## One frame: the scene's load step, then the task (load_attract1.json: the task's state 3 stands a frame before the scene sees
## it), then the stage loader (load_attract1.json / load_standard1.json: its state 5 in the frame of the task's word 2).  True at
## the load's end, where the battle phase is already set (RoundFlow.step runs its frame 0 next).
func step() -> bool:
	var done := _scene()
	_task()
	_loader()
	return done


## sc3_stage_load_task's states 3 and 5 for the port's stage (its files in): state 3 waits for the loading task's state word to
## leave 1 (case 3: FUN_001ead18 below 2 and not 0 holds it; the stage's sound bank FUN_001e9768 is in), then state 5 and the
## cameras' read into slot 8 (FUN_00223da0 -> FUN_00223e18), whose flag comes CAMERA_READ frames on.  [C code; the frames: C
## three captures; the loader after the task in a frame: C load_attract1.json / load_standard1.json and the attract loads of
## 2026-12-11, its state 5 in the frame the task's word goes 2 (step 165), STG_MDL's first update counted in it; corrected
## 2026-12-11: earlier "before the task" (L), its state 5 at step 166]
func _loader() -> void:
	if vm.gs32(RoundFlow.G_RESULT_LOCK) != 0:          # outside the scenes 7 / 0x0b the result lock stops the loader
		return
	if vm.gs32(G_STAGE_LOAD) == STAGE_WAITING:
		var w := vm.gs32(G_TASK)
		if w >= 2 or w == 0:
			round.gate(false)                           # ... with the credit overlay's gate off (FUN_0019e560 [B03])
			m.w32(MotionVM.g(G_STAGE_LOAD), STAGE_IN)
			camera_wait = CAMERA_READ
	elif camera_wait > 0:
		camera_wait -= 1


## FUN_001a7e30's case 2.  bVar7 `loud` (a player's bout without the lock), bVar9 `shown` (the fighters shown, the eyelids),
## bVar2 `voiced` (the two sounds).  DAT_0041acd0 (the stage in) and the dim FUN_001a6088 hold the counter at -1 too; the port's
## stage is in, and the dim holds it in the arcade (RoundFlow.screen).
func _scene() -> bool:
	var c := vm.gs32(G_COUNTER) + 1
	m.w32(MotionVM.g(G_COUNTER), c)
	var mode := vm.gs16(HitReact.G_MODE_ID)
	var lock := vm.gs32(RoundFlow.G_RESULT_LOCK)
	var loud := vm.gs8(RoundFlow.G_SPECIAL) == 0 and lock == 0
	var shown := true
	var voiced := true
	if mode == GameFlow.MODE_STANDARD:
		shown = not boss()
	elif mode in QUIET_MODES or mode == GameFlow.MODE_VERSUS and vm.gs32(G_TASK_KIND) == KIND_BOSS:
		shown = false
		voiced = false
	elif mode == GameFlow.MODE_LEGEND and vm.gs8(KoReplay.G_DEMO) != 0:
		voiced = false
	round.set_phase(0)
	if not shown and jingle_pending:
		jingle_pending = false                          # FUN_001f20e0, FUN_001a7cc8(loud)
		_cc8(loud)
		_show(false)
	vs.frame(self)                                      # FUN_0019fd40: the title, the names, the logo; the eyes' targets
	if round.screen and round.screen.dimming:          # FUN_001a60c8: the load waits for the dim (the next battle's)
		m.w32(MotionVM.g(G_COUNTER), -1)
		return false
	if not _fighters_ready():
		m.w32(MotionVM.g(G_COUNTER), -1)
		for f in round.fighters:                        # FUN_001a7b58 on both, loaded or not
			vs_place(f)
		return false
	if shown:
		_show(true)
	match c:
		0:
			if jingle_pending:                          # the colour's fade and FUN_001a7cc8(loud) when still pending
				jingle_pending = false
				if round.screen:
					round.screen.vs_in()
				_cc8(loud)
			_vs_setup(shown)
		SOUND_AT:
			if loud and voiced:
				round.key_system(SYSTEM_SOUND)
		VOICE_AT:
			if loud and voiced:
				_voice()
		EYES_AT:
			if shown and round.on_eyelids.is_valid():
				for f in round.fighters:
					if m.s32(f + F_LOADED) != 0:
						round.on_eyelids.call(f)
	if lock != 0:
		return false
	var t := vm.gs32(G_TASK)
	if t > 0 and t < DONE:
		return false
	_end()
	return true


## The counter's frame 0x47: entry 1 of the own bank of the computer's fighter, or with DAT_00419d12 set (two players or none) of
## the incumbent's opponent (DAT_00419dd4 + 0x22cc; without an incumbent the game would read address 0x22cc: no sound).
func _voice() -> void:
	var f := vm.gs32(MotionVM.G_COMPUTER)
	if vm.gs8(RoundFlow.G_NO_HUMAN) != 0:
		var inc := vm.gs32(MotionVM.G_INCUMBENT)
		f = m.s32(inc + MotionVM.F_OPP) if inc != 0 else 0
	var k := round.fighters.find(f)
	if k >= 0:
		round.own_sound = Vector2i(round.own_slot(k), VOICE_ENTRY)


## The load's end: the credit overlay's gate off (FUN_0019e520) in a player's bout, both fighters shown, phase 6 (DAT_00419d1c 0 or 5) or 1,
## the profile 1 with its counter at -1 (FUN_001a8b10(1)).  Game mode 10 (the demonstration, kind 5) goes to phase 0x14 at once
## without the stage's track, as the console's battle start FUN_001a4bb0 does (its kinds 0 / 4: mode 8 phase 1, mode 10 phase
## 0x14, mode 0x10 phase 0x15, mode 7 phase 0x1b, else phase 6 with FUN_002aba78 and FUN_001e8268); B03 dropped those branches
## (every kind 0 / 5 to phase 6), the arcade never storing the modes (docs/03 2.3) [C code, both builds].  The console's
## exhibition (game mode 0x13, kind 1: an a3 scene the host armed, EndingScene) is in its phase 0x16 (B03's 0x19) on the first
## frame after the load (C capture console_enbu_2.json), by kind 1's phase 1 and match reset (C code, SLUS FUN_001a4bb0).
func _end() -> void:
	var kind := vm.gs8(RoundFlow.G_SPECIAL)
	if kind == 0:
		round.gate(false)
	wind = RUN_WIND                                     # FUN_0022b770(the stage's chunk 2): the host's lights back
	posed = false
	for f in round.fighters:
		round.show(f, true)
	m.w16(MotionVM.g(G_PROFILE), PROFILE_RUN)
	m.w32(MotionVM.g(G_COUNTER), -1)
	round.loops_start()                                 # FUN_0027c690: the loop voices on, their bus 11 from 0 over 0x78 frames
	var mode := vm.gs16(HitReact.G_MODE_ID)
	if (kind == 0 or kind == 5) and mode == EnbuDemo.MODE:
		round.set_phase(EnbuDemo.PHASE)
	elif mode == EXHIBITION_MODE and round.ending != null:
		round.match_reset()                             # kind 1's (the console's FUN_001acb98 -> FUN_001aedd8: the round set-up,
		round.set_phase(EndingScene.PHASE)              # each side's FUN_001e1ed8, its own KH11 back from the VS set-up's table);
		# then the console's exhibition's phase 0x16 (its phase 1 in mode 0x13).  Regression: the common table's VS poses ran on
		# through the scene.
	elif kind == 0 or kind == 5:
		round.battle_start()
		round.bgm.play_stage(vm.gs32(Bout.G_STAGE_WORD))   # FUN_0027cec8(DAT_00419c88); FUN_001e97f0 clears
	else:
		round.set_phase(1)                              # the attract's bouts (load_attract1.json): FUN_001aeef8, the match
		round.match_reset()                             # reset, then phase 1


## FUN_001f1bf8 (the curtain opens) and FUN_001a7cc8(loud): its fade (ScreenFade.load_in, the arcade's screen) and its music.
func _cc8(loud: bool) -> void:
	if round.screen:
		round.screen.stop_curtain()
		round.screen.load_in(vm.gs32(G_TASK_KIND) != 0)
	_music(loud)


## FUN_001a7cc8(loud)'s music: in a player's bout the stream STREAM in the modes STREAM_MODES with DAT_0041a7f0 set, else the
## jingle, each after its level.
func _music(loud: bool) -> void:
	if not loud:
		return
	if vm.gs8(KoReplay.G_DEMO) != 0 and vm.gs16(HitReact.G_MODE_ID) in STREAM_MODES:
		round.bgm.set_volume(STREAM_LEVEL)
		round.bgm.play(STREAM)
	else:
		round.bgm.set_volume(JINGLE_LEVEL)
		round.bgm.jingle(Bgm.JINGLE)


## The counter's frame 0: the VS set-up (the header).  `shown`: bVar9, the fighters drawn.
func _vs_setup(shown: bool) -> void:
	battle_counts()
	wind = VS_WIND
	posed = true
	if round.screen:                                    # FUN_001a5cf8(-1, -1, -1, 2, 0x3c) after the director's mode 4
		round.screen.vs_in()
	for f in round.fighters:
		if m.s32(f + F_LOADED) == 0:
			continue
		round.show(f, shown)
		vs_place(f)
		for v in VS_VALUES:
			vm.set_value(f, v[0], v[1], VS_VALUE_MODE)
		round.fighter_reset(f)                          # FUN_001e3d88 [B03 0x1e38a0]
		var own := m.u32(f + MotionVM.F_KH11)
		if own != COMMON_KH11_AT:                       # the fighter's own table, which FUN_001e1ed8 brings back
			round.own_kh11[f] = own
		if m.has(COMMON_KH11_AT, 4):                    # FUN_001b4070(f, a5/0000 chunk 0); without the host's table the
			m.w32(f + MotionVM.F_KH11, COMMON_KH11_AT)  # fighter keeps its own [L: no VS pose then]
		m.w32(f + MotionVM.F_PACKS + 8, FighterMotion.PACK_COMMON)   # FUN_001e33c0(f, 2, a5/0000 chunk 1)
		vm.motion_start(0.0, f, 0, 0, -1, -1, 0, 1)
		vm.motion_start(0.0, f, 1, -1, -1, -1, 0, 1)


## FUN_001a7b58: fighter `f`'s stand.  Ready (sc3_fighter_ready(f, 1)): its side's (+0x22c0) row of VS_PLACES through
## FUN_001e3818; not ready: the waiting stand with the moved distance, the push, the speeds' z, +0x444c and the tracking words
## zeroed (+0x439c and the followed point stay).  [C code]
func vs_place(f: int) -> void:
	var side := m.s8(f + 0x22c0)
	if m.s32(f + RoundFlow.F_READY) != 1:
		var y := VS_WAIT_Y if m.s32(f + RoundFlow.F_SHOWN) != 0 else VS_WAIT_HIDDEN_Y
		var x := -VS_WAIT_X if side == 0 else VS_WAIT_X
		m.w32(f + MotionVM.F_FACING, 0 if side == 0 else VS_WAIT_P2_FACING)
		for o in [0x438c, 0x4458, 0x4428, 0x43d8, 0x43d0, 0x4394, 0x4390, 0x444c]:
			m.wf(f + o, 0.0)
		for o in [MotionVM.F_POS, 0x4450]:
			m.wf(f + o, x)
			m.wf(f + o + 4, y)
		for o in [0x4328, 0x432c, 0x4330, 0x4334]:
			m.w32(f + o, 0)
		return
	var id := VS_ROW_ID if m.s16(f + MotionVM.F_ID) == VS_ROW_ID else m.s16(f + MotionVM.F_RES_ID)
	var row := id - 0x11 if id > VS_HIGH else id - 1
	var p: Vector4 = VS_PLACES[row][side & 1] if row >= 0 and row < VS_PLACES.size() else Vector4.ZERO
	FighterMotion.put(m, f, Vector3(p.x, p.y, p.z), p.w)


## FUN_001aa890 [B03 0x1aa8d0]: FUN_001aa808 on both fighters, which counts the battle a side (+0x22c6 = 0; every side in mode
## 0xf, none in the modes 0x15 / 0x16) loads in F_BATTLES, and in F_BATTLES_NO_HUMAN with DAT_00419d12 set.  [C code]
func battle_counts() -> void:
	var mode := vm.gs16(HitReact.G_MODE_ID)
	for f in round.fighters:
		if mode == COUNT_ALL_MODE:
			m.w32(f + F_BATTLES, m.s32(f + F_BATTLES) + 1)
		elif mode not in COUNT_NONE and m.u8(f + F_CPU) == 0:
			m.w32(f + F_BATTLES, m.s32(f + F_BATTLES) + 1)
			if vm.gs8(RoundFlow.G_NO_HUMAN) != 0:
				m.w32(f + F_BATTLES_NO_HUMAN, m.s32(f + F_BATTLES_NO_HUMAN) + 1)


## The common KH11 (a5/0000 chunk 0: select_motions.glb extras.sc3_kh11.table, SelectView3D) at COMMON_KH11_AT in `mem`, once.
static func map_common(mem: EeMem, table: PackedByteArray) -> void:
	if not table.is_empty() and not mem.has(COMMON_KH11_AT, 4):
		mem.add(COMMON_KH11_AT, table)


## FUN_001e1c28(f, on) on the fighters in the battle.
func _show(on: bool) -> void:
	for f in round.fighters:
		if m.s32(f + F_LOADED) != 0:
			round.show(f, on)


## The fighters in the battle ready (sc3_fighter_ready(f, 1)), at least one of them in it.
func _fighters_ready() -> bool:
	var any := false
	for f in round.fighters:
		if m.s32(f + F_LOADED) == 0:
			continue
		any = true
		if m.s32(f + RoundFlow.F_READY) != 1:
			return false
	return any


## FUN_001ebb38(-1), from the task's creation FUN_001eb210: the a2 slot of the VS picture the load shows (mode 1: battle 9 a2/0071,
## battle 8 a2/0072; mode 0x1b with DAT_0041a7f0 set a2/0071; else a2/0053).  [C code]
func picture() -> int:
	var mode := vm.gs16(HitReact.G_MODE_ID)
	if mode == GameFlow.MODE_STANDARD:
		return PICTURE_BATTLES.get(vm.gs16(RoundFlow.G_BATTLE), PICTURE)
	if mode == GameFlow.MODE_LEGEND and vm.gs8(KoReplay.G_DEMO) != 0:
		return PICTURE_LEGEND
	return PICTURE


## The sprite sub-task 0x4c4d70 (the VS picture) runs: from the task's first step to its exit; never in a `quick` load.
func showing() -> bool:
	return task_alive and not quick


## FUN_001eb310's state 1: NOW LOADING (FUN_00192280(608.0, 400.0, 0), text 0x600014c, pulsing) this step.  [C code; the widths of
## DAT_00419d24 / DAT_0041ad74: L]
func loading_text() -> bool:
	if not task_alive or state != 1 or quick:
		return false
	var mode := vm.gs16(HitReact.G_MODE_ID)
	var on := vm.gs16(G_PROFILE) == TEXT_PROFILE
	if mode in TEXT_MODES:
		on = true
	elif mode == TEXT_MODE_IF:
		on = vm.gs32(G_TEXT_IF) != 1
	return on and vm.gs32(G_TEXT_OFF) == 0


## FUN_001eb210: the task (FUN_001eb200 = 0: none running), its init FUN_001eb2f0 (state word 1, state 0).
func _task_create(kind: int) -> void:
	if vm.gs32(G_TASK) != 0:
		return
	task_alive = true
	state = 0
	count = 0
	m.w32(MotionVM.g(G_TASK), 1)
	m.w32(MotionVM.g(G_TASK_KIND), kind)


## FUN_001eb310, one step (DAT_0041acd0, the stage in, is the port's).  State 0: 41 steps; state 1: two counts a step until the
## count + 1 reaches 246, then the readiness check each step (`_task_ready`); state 2: count 0 the flag DAT_0039955c (not
## ported), 1 the state word 2, 2 the state word 3 once the stage is ready (FUN_001ea5d0, FUN_00224458; the port's at once), held
## there by the result lock, 3 the task's end: the cross-fade of the load's picture into the bout (FUN_0014e368(60.0),
## CrossFade.LOAD_FRAMES; in the attract's bouts the same frame as phase 1's 30-frame one [C capture xfade_attract1.json]) and
## its exit FUN_001eb750.
func _task() -> void:
	if not task_alive:
		return
	var lock := vm.gs32(RoundFlow.G_RESULT_LOCK) != 0
	match state:
		0:
			if count == SPRITE_STEPS or quick:
				state = 1
				count = 1
				return
			count += 1                                  # count 0: the sprite sub-task (`showing`)
		1:
			var c := count + 1
			count = c + 1
			if (c >= READY_AT or quick) and _task_ready():
				state = 2
				count = 0
				round.xfade.older = true                # the copy at the end shows the stand before the lift (see CrossFade.older)
		2:
			match count:
				1:
					m.w32(MotionVM.g(G_TASK), 2)
				2:
					if lock or not _stage_ready():
						return
					m.w32(MotionVM.g(G_TASK), DONE)
					if vm.gs16(HitReact.G_MODE_ID) != LIFT_MODE:
						for f in round.fighters:
							m.wf(f + MotionVM.F_POS + 4, LIFT)
				3:
					round.xfade.start(CrossFade.LOAD_FRAMES)
					_task_exit()
					return
			count += 1


## State 1's check: the files in (DAT_00419c9c >= 3, both fighters' +0x5360 = 5: the port's at once), no result lock, and the
## stream wait: with DAT_0041a7f0 set in the modes 0x1b / 1 the stream must have ended or the counter passed 0x13e.
func _task_ready() -> bool:
	if vm.gs32(RoundFlow.G_RESULT_LOCK) != 0:
		return false
	var mode := vm.gs16(HitReact.G_MODE_ID)
	return vm.gs8(KoReplay.G_DEMO) == 0 or mode not in STREAM_MODES or not round.bgm.busy() or vm.gs32(G_COUNTER) > STREAM_UNTIL


## State 2's FUN_001ea5d0 (DAT_00419c9c = 5 and DAT_00419cbc) and FUN_00224458 [B03 0x223f70] (the camera table 0x443a70's slot
## 8, its word +0x8c: `_loader`'s read done); the modes 10 / 0x10 / 0x13 ask FUN_0028e958 instead (none of the port's bouts).
func _stage_ready() -> bool:
	return stage_in() and camera_wait == 0


## sc3_stage_load_task's case 3 has run (`_loader`): the stage's model task STG_MDL, the list's reset FUN_00144a58, the node
## records' tasks (FUN_00117318: the stage's effect and light tasks) and FUN_001e97a0 (its collision table and its light table,
## FUN_0022b770 on chunk 2, which ends the VS set-up's table while the VS draw mode runs on) [C code, B03 0x1e9850 / 0x1e97a0].
func stage_in() -> bool:
	return vm.gs32(G_STAGE_LOAD) == STAGE_IN


## STG_MDL's +0x69 (FUN_001e9640 [B03]: the stage model drawn, its 0x800 off): the stage in (FUN_001ea0e8 [B03]: state 5 and
## DAT_00419cbc, set in a bout) and the loading task's state word 0 or 3; profile 3, and profile 2 in game mode 0xf, draw none.
## From that frame the render context lists the model and its draw runs the transform stream [C code, B03 0x1e9640; C live
## 2026-12-11: word 3, +0x69 1, the model's entry and its animation records' first change at the task's step 171].
func stage_shown() -> bool:
	if not stage_in():
		return false
	var w := vm.gs32(G_TASK)
	var profile := vm.gs16(G_PROFILE)
	return (w == 0 or w == 3) and profile != 3 and not (profile == PROFILE_LOAD and vm.gs16(HitReact.G_MODE_ID) == 0xf)


## FUN_001eb750: no task (state word 0, kind -1).
func _task_exit() -> void:
	task_alive = false
	m.w32(MotionVM.g(G_TASK), 0)
	m.w32(MotionVM.g(G_TASK_KIND), KIND_NONE)
