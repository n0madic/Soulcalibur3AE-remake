class_name KoReplay
extends RefCounted
## The K.O. replay (battle phase 4, docs/06 2 "The K.O. replay", B03 addresses): the battle records every frame of a round in a
## ring and, after a K.O., a perfect or a ring out, plays the end of it back slowed under its own camera.
##
## * FUN_001b1c48 `decide`: who records: a player's battle (kind DAT_0041971c 0) in the modes 2, 3, 0xd and 0x19, mode 1 unless a
##   fighter is Inferno, Abyss or Night Terror (FUN_0022c100) or the attract's Standard demo flag DAT_0041a1f0 is set, mode 8 but
##   in phase 3; so of the arcade's games the Standard battles but the bosses' and every versus battle.
## * FUN_001b1e50 `start` (phase 1's frame 1): the ring emptied, the state DAT_00419748 (MotionVM.G_REPLAY) 1.
## * FUN_001b1ef8 `record` (scene 8's update after the phase step, while the clock runs and the state is 1): a frame of each side's
##   motion ids (channels 0 / 1, +0xa / +0x412), its state word (the battle set-up word FUN_001b1d70 reads back: +0x3b80, the stun
##   level, +0x3a6c, the flags 0x16 / 0x32, value 4), the commands of the frame that sc3_cmd_exec mirrors (MIRRORED) and the
##   pose: FUN_001c99b0 packs the matrix array's 87 world matrices (slots 1 ..) at 28 bytes each.
## * FUN_001b2198 `stop` (phase 3's frame 90): the frame of now recorded once more in place of the next one, the state 2.
## * FUN_001b2250 `find` (phase 3's end with the round result 1 .. 3): the length (the frames recorded less 1, at most the ring
##   less 1), the start that many frames before the last, then FUN_001b23b8: the state 3, the fighters' reset FUN_001e38a0
##   (FighterMotion.round_init), the flag 0x32 off.
## * FUN_001b2540 `play_step` (phase 4 each frame): frame i = int(index) and i + 1 give each side its motion ids (FUN_001b2478:
##   sc3_motion_start, a no-op under the freeze but for the running channel +0x4254), its state word, its matrices interpolated by
##   index's fraction (FUN_001c9d90: positions and scales linear, rotations by quaternion slerp) into the current array
##   (FUN_001df400) and its points +0x4420 (slot 1) / +0x4450 and +0x3d70 (slot 2); entering a new i runs the commands of frame
##   i + 1 again through sc3_cmd_exec (FUN_00218ea8); a fighter whose slot-2 point lies within 0.75 m of the camera (x, z) is
##   hidden (FUN_001e1c20); the speed eases toward 0.8 a frame, 0.5 while the winner holds G (by 0.2 a frame) and the
##   replay ends 2 frames before its length.
##   After the matrices (FUN_001b2540's order): the hit detection FUN_001b8d58 on them with no layer 6 / 7 rules and
##   FUN_001bec48 per fighter (the surface and words of the ground under the root for the sounds), both `on_restored`; then
##   frame i + 1's stream; then FUN_001b2518: the weapon object's +0x6a = 0x10 while value 4 is 2, else 0.
## * The stream (the byte ring 0x442f48 beside the frames: writer FUN_00218d48, player FUN_00218ed0; docs/06 2 "The replay's
##   event stream") holds typed records in the order the battle wrote them, each frame's taken by `record`: 0 the mirrored
##   commands (`mirror`), 1 the hit sparks (FUN_00219048, HitSparks.replay), 2 command 2000's sound state (FUN_00283fd8:
##   +0x3a68 >= 2, the opponent's flag 0x1c, +0x3b6c and +0x3b68 nibbles), 3 a voice line's pick (FUN_00284158: sub-bank
##   nibble, entry byte, pitch x 1000; played back into `voices`, which FUN_0027b6d8 plays under the freeze), 4 the flag 0x33
##   and value 9 (& 0x3f) of commands 2008 / 2018 .. 2021 (FUN_00284290), 5 the floor dust (FUN_00284370: the slot's bit 0
##   only, so the replay kicks it at slot 0 / 1 [quirk], and the surface), 6 a wall crack (FUN_00284460: the group, 1.0 x
##   1000, the sound's byte), 7 a wall break (FUN_00284518: the group, the point x 1023 as s16).  Types 2 / 3 / 4 play back
##   here, 1 / 5 / 6 / 7 go to `on_event` (the host's sparks, dust and walls).
## The ring holds min(region / 0x1320, 480) frames (FUN_001b1cf8) [L: the region's size was not read: 480]; the game's command
## stream is a byte ring after the frames, whose overwritten frames `find` leaves out [L: never reached here, the port's events
## have no byte limit].  The port records the 31 slots it keeps of the 87 (WorldStep.SLOTS) as floats (the game's s16 rows and
## scales are 1/8192 steps) and the host's own pose (`host_frame` / `host_sink`, the viewer's skeletons).  The host says the scripts'
## voice lines after the battle step, the game inside it: their records go before the commands that asked for them (`voice`), into the
## frame just recorded or, with the clock stopped, the next one's stream (`late_event`), and the playback hands the host each line's
## own pick (`said`).  Not ported: the commands whose effect start (FUN_00204450 / FUN_002044a8) refuses them (not
## mirrored), FUN_001be3a8's ramps of bus 24, on which nothing plays (its light zones run: Bout._replay_restored).

const OFF := 0                            # DAT_00419748 (MotionVM.G_REPLAY): idle
const RECORDING := 1
const STOPPED := 2
const PLAYING := 3
const FRAMES := 480                       # FUN_001b1cf8's cap of the ring (0x1e0 frames)
const RECORD_MODES := [2, 3, 0xd, 0x19]   # FUN_001b1c48: always
const MODE_STANDARD := 1                  # unless a boss fights (FUN_0022c100) or the demo flag is set
const MODE_8 := 8                         # but in phase 3
const BOSSES := [0x13, 0x26, 0x27]        # FUN_0022c100 on +0x2320: Inferno, Abyss, Night Terror
const G_KIND := 0x419d1c                  # DAT_0041971c [A10 0x419d1c]: the battle kind (0 a player's battle)
const G_DEMO := 0x41a7f0                  # DAT_0041a1f0 [A10 0x41a7f0] (u8): the attract's Standard demo (FUN_0019f0e0)
const SPEED := 0.799999952                # 0x3f4ccccc
const SPEED_SLOW := 0.5
const SPEED_RATE := 0.199999988           # 0x3e4ccccc
const BUTTON_G := 8                       # the winner's decoded buttons (+0x22e8): G slows it
const NEAR := 0.75                        # a fighter this close to the camera (x, z) is not drawn
const END_MARGIN := 2.0                   # the replay stops 2 frames before its length
const CHANNEL_IDS := [0xa, 0x412]         # the channels' motion ids (channel 0 at +8, 1 at +0x410)
const STATE_WORD := 0x3b80
const STATE_LEVEL := 0x3a6c
const F_SIDE := 0x22c0
const SLOT_POINT := 1                     # +0x4420 = slot 1's origin
const SLOT_BODY := 2                      # +0x4450 / +0x3d70 = slot 2's origin
const F_POINT := 0x4420
const F_BODY := 0x4450
const F_FOLLOW := 0x3d70
## The command ids sc3_cmd_exec (B03 0x18d0e0) mirrors into the stream while recording: the voices and fighter sounds 0, the
## camera 15 .. 17, the breath 49, 53, 59, 65 .. 69, the screen effects 1000 .. 1032, the sounds 2000 .. 2028 but 2002, 2003
## and 2006, 3001, 4000, the bone emitters 5000 .. 5002, 5008, 5010, 5012, 5015, 5017, 5019 .. 5022 and the particles 6000 ..
## 6019, 6022, 6025 .. 6030.
static var MIRRORED := _mirrored()
## The stream's record types (FUN_00218ed0's switch).
const EV_COMMAND := 0                     # [0, side, args]
const EV_SPARKS := 1                      # [1, kind, side, contact, value]
const EV_SOUND_STATE := 2                 # [2, side, hit class >= 2, the opponent's flag 0x1c, its +0x3b6c, its +0x3b68]
const EV_VOICE := 3                       # [3, side, sub-bank, entry, pitch x 1000]
const EV_FLAGS := 4                       # [4, side, flag 0x33, value 9 & 0x3f]
const EV_DUST := 5                        # [5, side, slot & 1, surface]
const EV_CRACK := 6                       # [6, group, value x 1000, the sound's byte]
const EV_BREAK := 7                       # [7, group, Vector3i: the point x 1023]
const SOUND_STATE_IDS := [2000]           # sc3_cmd_exec's case 2000 writes type 2 [C disasm 0x18cb5c]
const VOICE_COMMAND := 2001
const FLAG_IDS := [2008, 2018, 2019, 2020, 2021]   # its FUN_00280108 cases write type 4 [C disasm 0x1781a8]
const CRACK_SCALE := 0.0009999999         # FUN_002844b0: s16 x 0.001
const POINT_SCALE := 0.0009775171         # FUN_00284598: s16 / 1023
const WEAPON_OBJECT := 0x22d4
const WEAPON_HELD := 0x10                 # FUN_001b2518: the weapon object's +0x6a while value 4 is 2

var vm: MotionVM
var m: EeMem
var fighters := PackedInt32Array([MotionVM.P1, MotionVM.P2])
var ring: Array = []                      # FRAMES frames: {words: [PackedInt32Array] x 2, events: Array, poses: [..] x 2, host: [..] x 2}
var head := 0                             # DAT_00419834: the slot the next frame goes to (after `stop`: the last frame)
var count := 0                            # DAT_00419830: the frames recorded
var pending: Array = []                   # the mirrored commands since the last frame: [side, PackedInt32Array]
var length := 0                           # DAT_0041a114: the frames to play
var index := 0.0                          # DAT_0041a108: the frame played (its fraction interpolates)
var played := 0.0                         # DAT_0041a104: the frames played
var speed := SPEED                        # DAT_0041a10c
var last := -1                            # DAT_0041a110: the frame whose commands ran last
var fresh := false                        # a frame was recorded since the host's last `host_frame`
var _last_slot := -1                      # the ring slot `record` filled last
var _taken := false                       # the last `record` made a frame: the host's late records belong to it
var host_sink := Callable()               # (side, a, b, t): the host's pose between two recorded ones
var on_reset := Callable()                # (fighter) -> void: FUN_001e3d88 [B03 0x1e38a0], RoundFlow.fighter_reset
var on_restored := Callable()             # () -> void: FUN_001b8d58 and FUN_001bec48 on the restored matrices (the bout)
var on_event := Callable()                # (record) -> void: the stream's types 1, 5, 6, 7 played back (the host)
static var voices: Array = [[-1, -1, 1.0], [-1, -1, 1.0]]   # 0x464860 / 868 / 870 a side: the last voice line's sub-bank, entry,
                                          # pitch, written while recording and by type 3, never reset; before the first line the
                                          # game's hold 0, 0, 0.0 (the image's), an entry at pitch 0: nothing to hear, so -1 here
var said: Array = [[], []]                # a side: the picks of this playback step's voice commands, as `voices` was at each


func _init(machine: MotionVM) -> void:
	vm = machine
	m = machine.m
	ring.resize(FRAMES)


static func _mirrored() -> Dictionary:
	var ids := [0, 15, 16, 17, 49, 53, 59, 2000, 2001, 2004, 2005, 3001, 4000, 5008, 5010, 5012, 5015, 5017, 6022]
	for r in [[65, 69], [1000, 1032], [2007, 2013], [2018, 2028], [5000, 5002], [5019, 5022], [6000, 6019], [6025, 6030]]:
		for i in range(r[0], r[1] + 1):
			ids.append(i)
	var d := {}
	for i in ids:
		d[i] = true
	return d


func state() -> int:
	return vm.gs16(MotionVM.G_REPLAY)


func _set_state(s: int) -> void:
	m.w16(MotionVM.g(MotionVM.G_REPLAY), s)


## FUN_001b1c48: whether this battle records a replay.
func decide() -> bool:
	if vm.gs8(G_KIND) != 0:
		return false
	var mode := vm.gs16(HitReact.G_MODE_ID)
	if mode in RECORD_MODES:
		return true
	if mode == MODE_STANDARD:
		for f in fighters:
			if m.s16(f + 0x2320) in BOSSES:
				return false
		return not m.has(MotionVM.g(G_DEMO), 1) or m.u8(MotionVM.g(G_DEMO)) == 0
	if mode == MODE_8:
		return vm.gs32(RoundFlow.G_PHASE) != 3
	return false


## FUN_001b1e50 (phase 1's frame 1): the recording starts when the battle records one, else the state 0.
func start() -> bool:
	if not decide():
		_set_state(OFF)
		return false
	_set_state(RECORDING)
	head = 0
	count = 0
	pending.clear()
	_last_slot = -1
	_taken = false
	fresh = false
	return true


## sc3_cmd_exec's mirror (FUN_00218e30 at its end): command `args` of fighter `f` into the frame being recorded, after the
## case's own record of 2000 (type 2) and of 2008 / 2018 .. 2021 (type 4), all of them mirrored ids.
func mirror(f: int, args: PackedInt32Array) -> void:
	if args.is_empty() or state() != RECORDING:
		return
	var id := EeMem.s16v(args[0])
	if id in SOUND_STATE_IDS:
		sound_state(f)
	elif id in FLAG_IDS:
		flags_state(f)
	event([EV_COMMAND, m.u8(f + F_SIDE) & 1, args])


## FUN_00218d48: a record of the stream while recording (the game writes it whatever the clock).
func event(rec: Array) -> void:
	if state() == RECORDING:
		pending.append(rec)


## A record the host makes after the battle step of its frame: into the frame that step recorded, else (the clock stopped) into the stream
## of the next one.
func late_event(rec: Array) -> void:
	if state() == RECORDING:
		_late().append(rec)


func _late() -> Array:
	return ring[_last_slot].events if _taken else pending


## FUN_00283fd8 (sc3_cmd_exec's 2000 while recording): fighter `f`'s hit class and its opponent's flag 0x1c, +0x3b6c, +0x3b68.
func sound_state(f: int) -> void:
	var o := m.u32(f + MotionVM.F_OPP)
	event([EV_SOUND_STATE, m.u8(f + F_SIDE) & 0xf, int(m.s32(f + HitSparks.F_HIT_CLASS) >= 2),
			m.u8(o + MotionVM.F_FLAGS + 0x1c) & 1, m.u8(o + 0x3b6c) & 0xf, m.u8(o + 0x3b68) & 0xf])


## FUN_00284290 (commands 2008 / 2018 .. 2021 while recording): fighter `f`'s flag 0x33 and value 9 in one byte.
func flags_state(f: int) -> void:
	event([EV_FLAGS, m.u8(f + F_SIDE) & 1, m.u8(f + MotionVM.F_FLAGS + 0x33) & 1,
			m.u16(f + MotionVM.F_VALUES + 2 * 9) & 0x3f])


## FUN_0027b6d8's pick while recording (the arrays 0x464860 .., then FUN_00284158): side `side`'s voice line, before the side's command
## 2001 number `nth` of the frame that asked for it (sc3_cmd_exec mirrors a command after its case), -1 for a line of no command.
func voice(side: int, sub: int, entry: int, pitch: float, nth := -1) -> void:
	if state() != RECORDING:
		return
	voices[side & 1] = [sub, entry, pitch]
	var rec := [EV_VOICE, side & 1, sub & 0xf, entry & 0xff, _s16(int(pitch * 1000.0))]
	var to := _late()
	var seen := -1
	for i in to.size():
		if _is_voice_command(to[i]) and int(to[i][1]) == side & 1:
			seen += 1
			if seen == nth:
				to.insert(i, rec)
				return
	to.append(rec)


static func _is_voice_command(e: Array) -> bool:
	return int(e[0]) == EV_COMMAND and EeMem.s16v((e[2] as PackedInt32Array)[0]) == VOICE_COMMAND


## FUN_00284460's record (the stage push's crack): the group, the value x 1000 and the sound's byte.
static func crack_record(group: int, value: float, byte: int) -> Array:
	return [EV_CRACK, group, _s16(int(value * 1000.0)), byte & 0xff]


## FUN_00284518's record (the stage push's break): the group and the point as s16 x 1023.
static func break_record(group: int, at: Vector3) -> Array:
	return [EV_BREAK, group, Vector3i(_s16(int(at.x * 1023.0)), _s16(int(at.y * 1023.0)), _s16(int(at.z * 1023.0)))]


static func _s16(v: int) -> int:
	v &= 0xffff
	return v - 0x10000 if v & 0x8000 else v


## FUN_001b1ef8: this frame into the ring while recording and the clock runs.
func record() -> bool:
	_taken = state() == RECORDING and vm.gs16(RoundFlow.G_PAUSED) == 0
	if not _taken:
		return false
	var fr := {words = [], events = pending, poses = [], host = []}
	pending = []
	for k in 2:
		var f := fighters[k]
		fr.words.append(PackedInt32Array([m.s16(f + CHANNEL_IDS[0]), m.s16(f + CHANNEL_IDS[1]), state_word(f)]))
		fr.poses.append(_slots(f))
		fr.host.append(PackedFloat32Array())
	ring[head] = fr
	_last_slot = head
	fresh = true
	head = (head + 1) % FRAMES
	count += 1
	return true


## The host's own pose of side `k` (the viewer's skeleton at the end of its frame) into the frame recorded last, once.
func host_frame(k: int, pose: PackedFloat32Array) -> void:
	if not fresh or _last_slot < 0:
		return
	(ring[_last_slot].host as Array)[k] = pose
	if k == 1:
		fresh = false


## FUN_001b2198 (phase 3's frame 90): the frame of now once more, the state 2 and the head back on it.
func stop() -> bool:
	if state() != RECORDING:
		return false
	record()
	_set_state(STOPPED)
	head = (head - 1 + FRAMES) % FRAMES
	count -= 1
	return true


## FUN_001b2250 (phase 3's end, the result 1 .. 3): the frames to play (0: none, phase 5 follows) and the playback's start
## FUN_001b23b8 when there are any.
func find() -> int:
	if not decide() or (state() != RECORDING and state() != STOPPED):
		return 0
	length = maxi(mini(FRAMES - 1, count - 1), 0)
	if length == 0:
		return 0
	speed = SPEED
	index = float((head - length + FRAMES) % FRAMES)
	last = -1
	played = 0.0
	_set_state(PLAYING)
	for f in fighters:                                  # FUN_001e38a0 on both
		if on_reset.is_valid():
			on_reset.call(f)
		else:
			FighterMotion.round_init(vm, f)
		vm.set_flag(f, 0x32, 0, 0xf)
	return length


## FUN_001b2540: one frame of the playback; false once it is over.  `slow`: the winner holds G; `eye`: the camera's eye.
func play_step(slow: bool, eye: Vector3) -> bool:
	if state() != PLAYING:
		return false
	var i := int(index)
	var a: Dictionary = ring[i]
	var b: Dictionary = ring[(i + 1) % FRAMES]
	var t := index - floorf(index)
	for k in 2:
		var f := fighters[k]
		var ids: PackedInt32Array = b.words[k]
		vm.motion_start(0.0, f, 0, ids[0], -1, -1, 0, 0)          # FUN_001b2478
		vm.motion_start(0.0, f, 1, ids[1], -1, -1, 0, 0)
		m.w32(f + MotionVM.F_CUR, MotionVM.ch(f, 0 if ids[1] == -1 else 1))
		restore_word(f, ids[2])                                    # FUN_001b1d70
	for k in 2:
		_write_slots(fighters[k], a.poses[k], b.poses[k], t)
		if host_sink.is_valid():
			host_sink.call(k, a.host[k], b.host[k], t)
	if on_restored.is_valid():                                     # FUN_001b8d58, FUN_001bec48 x 2
		on_restored.call()
	said = [[], []]
	if i != last:                                                  # FUN_00218ea8: frame i + 1's stream again
		for e: Array in b.events:
			play_event(e)
	last = i
	for f in fighters:                                             # FUN_001b2518
		var wo := m.u32(f + WEAPON_OBJECT)
		if wo != 0 and m.has(wo + 0x6a, 2):
			m.w16(wo + 0x6a, WEAPON_HELD if m.s16(f + MotionVM.F_VALUES + 2 * 4) == 2 else 0)
	for f in fighters:                                             # FUN_001e1c20 by the camera's distance
		var p := Vector2(m.f32(f + F_BODY), m.f32(f + F_BODY + 8))
		var on := p.distance_to(Vector2(eye.x, eye.z)) >= NEAR
		for o in [RoundFlow.F_SHOWN, RoundFlow.F_WEAPON_SHOWN, RoundFlow.F_SHOWN_3]:
			m.w32(f + o, int(on))
		vm.glare_switch[f] = WeaponGlare.immediate_on(vm, f)
	var goal := SPEED_SLOW if slow else SPEED
	speed = EeMem.f(speed + EeMem.f(EeMem.f(goal - speed) * SPEED_RATE))
	index = EeMem.f(index + speed)
	played = EeMem.f(played + speed)
	if index >= float(FRAMES):
		index = EeMem.f(index - float(FRAMES))
	return played < float(length) - END_MARGIN


## FUN_00218ed0's switch for one record.
func play_event(e: Array) -> void:
	match int(e[0]):
		EV_COMMAND:
			var args: PackedInt32Array = e[2]
			if _is_voice_command(e):
				(said[int(e[1])] as Array).append(voices[int(e[1])])
			MotionCmd.exec(vm, fighters[int(e[1])], args.size(), args)
		EV_SOUND_STATE:                                            # FUN_002840a0
			var f := fighters[int(e[1]) & 1]
			var o := m.u32(f + MotionVM.F_OPP)
			m.w32(f + HitSparks.F_HIT_CLASS, 2 if int(e[2]) else 0)
			vm.set_flag(o, 0x1c, int(e[3]), 8)
			m.w32(o + 0x3b6c, int(e[4]))
			m.w32(o + 0x3b68, int(e[5]))
		EV_VOICE:                                                  # FUN_002841f8
			voices[int(e[1]) & 1] = [int(e[2]), int(e[3]), float(int(e[4])) / 1000.0]
		EV_FLAGS:                                                  # FUN_002842e8
			var f := fighters[int(e[1]) & 1]
			vm.set_flag(f, 0x33, int(e[2]), 0xf)
			vm.set_value(f, 9, int(e[3]), 0xf)
		_:
			if on_event.is_valid():
				on_event.call(e)


## FUN_002844b0's value and FUN_00284598's point of a type-6 / type-7 record.
static func crack_value(e: Array) -> float:
	return EeMem.f(float(int(e[2])) * CRACK_SCALE)


static func break_point(e: Array) -> Vector3:
	var p: Vector3i = e[2]
	return Vector3(EeMem.f(float(p.x) * POINT_SCALE), EeMem.f(float(p.y) * POINT_SCALE), EeMem.f(float(p.z) * POINT_SCALE))


## FUN_001b1d60: the replay idle (phase 4's end).
func finish() -> void:
	_set_state(OFF)


## The battle set-up word of fighter `f` as FUN_001b1ef8 packs it.
func state_word(f: int) -> int:
	var w := m.u16(f + STATE_WORD)
	var v := (w & 0x1f) | ((w & 0x8000) >> 10) | ((m.s32(f + STATE_LEVEL) & 0xf) << 9) \
			| (m.u8(f + MotionVM.F_FLAGS + 0x16) << 13) | ((m.u16(f + MotionVM.F_VALUES + 2 * 0x13) & 7) << 6) \
			| (m.u8(f + MotionVM.F_FLAGS + 0x32) << 14)
	if m.s16(f + MotionVM.F_VALUES + 2 * 4) == 2:
		v |= 0x8000
	return v


## FUN_001b1d70: the word back into fighter `f`.
func restore_word(f: int, w: int) -> void:
	m.w16(f + STATE_WORD, (w & 0x1f) | ((w & 0x20) << 10))
	vm.set_value(f, 0x13, (w >> 6) & 7, 0xf)
	m.w32(f + STATE_LEVEL, (w >> 9) & 0xf)
	vm.set_flag(f, 0x16, (w >> 13) & 1, 0xf)
	vm.set_flag(f, 0x32, (w >> 14) & 1, 0xf)
	vm.set_value(f, 4, 2 if w & 0x8000 else 0, 0xf)


## The current matrix array's slots 1 .. (the 87 world matrices FUN_001c99b0 packs, as far as the port keeps them).
func _slots(f: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var arr := m.u32(f + 0xb94)
	if arr == 0 or not m.has(arr, WorldStep.SLOT * WorldStep.SLOTS):
		return out
	for s in range(1, WorldStep.SLOTS):
		var a := arr + WorldStep.SLOT * s
		for r in 3:
			for c in 3:
				out.append(m.f32(a + 16 * r + 4 * c))
		for c in 3:
			out.append(m.f32(a + 0x30 + 4 * c))
	return out


static func _unpack(v: PackedFloat32Array, s: int) -> Transform3D:
	var o := 12 * s
	return Transform3D(Basis(Vector3(v[o], v[o + 1], v[o + 2]), Vector3(v[o + 3], v[o + 4], v[o + 5]),
			Vector3(v[o + 6], v[o + 7], v[o + 8])), Vector3(v[o + 9], v[o + 10], v[o + 11]))


## FUN_001df400 then FUN_001c9d90 on fighter `f`'s current array: the slots between `a` and `b` at `t`, and the points.
func _write_slots(f: int, a: PackedFloat32Array, b: PackedFloat32Array, t: float) -> void:
	if a.is_empty() or b.size() != a.size():
		return
	var arr := f + WorldStep.ARRAYS + WorldStep.ARRAY_STRIDE * m.s32(f + 0xb90)
	m.w32(f + 0xb98, m.u32(f + 0xb94))
	m.w32(f + 0xb94, arr)
	for s in range(1, a.size() / 12 + 1):
		var x := lerp_matrix(_unpack(a, s - 1), _unpack(b, s - 1), t)
		var at := arr + WorldStep.SLOT * s
		for r in 3:
			for c in 3:
				m.wf(at + 16 * r + 4 * c, x.basis[r][c])
		for c in 3:
			m.wf(at + 0x30 + 4 * c, x.origin[c])
		m.wf(at + 0x3c, 1.0)
	for c in 3:
		var p := m.f32(arr + WorldStep.SLOT * SLOT_POINT + 0x30 + 4 * c)
		var q := m.f32(arr + WorldStep.SLOT * SLOT_BODY + 0x30 + 4 * c)
		m.wf(f + F_POINT + 4 * c, p)
		m.wf(f + F_BODY + 4 * c, q)
		m.wf(f + F_FOLLOW + 4 * c, q)


## FUN_001c9d90's matrix between `a` (t 0) and `b` (t 1), rows as the engine's (Basis rows = matrix rows): the origin linear,
## the rows' lengths linear, the unit rows by quaternion slerp; a degenerate row (length below 1e-6) on either side lerps the
## rows themselves; at t 0 `a` alone.
static func lerp_matrix(a: Transform3D, b: Transform3D, t: float) -> Transform3D:
	if t <= 0.0:
		return a
	var sa := Vector3(a.basis.x.length(), a.basis.y.length(), a.basis.z.length())
	var sb := Vector3(b.basis.x.length(), b.basis.y.length(), b.basis.z.length())
	var o := a.origin.lerp(b.origin, t)
	if sa.x < 1e-6 or sa.y < 1e-6 or sa.z < 1e-6 or sb.x < 1e-6 or sb.y < 1e-6 or sb.z < 1e-6:
		return Transform3D(Basis(a.basis.x.lerp(b.basis.x, t), a.basis.y.lerp(b.basis.y, t), a.basis.z.lerp(b.basis.z, t)), o)
	var ra := Basis(a.basis.x / sa.x, a.basis.y / sa.y, a.basis.z / sa.z)   # the columns are the engine's rows
	var rb := Basis(b.basis.x / sb.x, b.basis.y / sb.y, b.basis.z / sb.z)
	var r := Basis(ra.get_rotation_quaternion().slerp(rb.get_rotation_quaternion(), t))
	var s := sa.lerp(sb, t)
	return Transform3D(Basis(r.x * s.x, r.y * s.y, r.z * s.z), o)
