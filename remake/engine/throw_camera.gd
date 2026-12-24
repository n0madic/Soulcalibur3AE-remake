class_name ThrowCamera
extends RefCounted
## The director's throw camera (slot type 12, vtable 0x4b3830, FUN_0021e230; docs/05-rendering-audio-ui.md 3.2): both paths,
## the fader and the starts equal the game step by step on scripted bouts, so do the entrances' StareCamera and the modes 6, 8 and
## 0xb on a Standard run [C code + C captures, tests/test_camera_director.gd: SC3_THROW_CAPTURE, SC3_SCENES_CAPTURE].  Memory and
## addresses as in CameraDirector (A10 globals through SHIFT, the fighters at B03 P1 / P2).
##
## The slot object (`o`): +4 the frame (float), +0x10 active, +0x20 the sub-camera it plays on, +0x2c0 a hard cut in, +0x2c4 a
## hard cut out, +0x318 the path (0 the orbit FUN_0021e818, 1 the camera track FUN_0021e370, 0xffff done), +0x324 the phase
## (0 wait, 1 on, 2 fading out, 3 cut, 4 done), +0x328 the start frame, +0x304 the end frame, +0x338 the throwing fighter.
## The orbit (FUN_0021e818): +0x2cc the base yaw, +0x2d0 / +0x2dc the distance goal and rate, +0x2d4 / +0x2d8 the pitch and yaw
## speeds, +0x2e0 / +0x2ec the pitch range, +0x2f8 / +0x2fc / +0x300 pitch / yaw / distance, +0x314 a turn direction, +0x334 the
## flags; it aims sub-camera 3 at the GameCamera's target.  The track (FUN_0021e370): the director's slot 8 (type 1, the fader
## FUN_0021a690) holds the track tables +0xa8 / +0xac (formats 0 / 1) and the keys +0xb0; the slot's +0x84 picks the format,
## +0x31c / +0x320 the fade-in / fade-out frames, +0x50..+0x5c the opponent's place at the start, +0x44 its facing, +0x60 / +0x68
## its root travel since; FUN_00225fc8 writes the keys into the MotionCamera (vtable 0x4b3a08, update FUN_0022abd8).
## The same players run the director's track slots (types 3 / 13 / 14 / 16 / 17, `track_slot`): the stage intro (mode 1,
## type 3: the stage's a4 slot K + 1 camera track as format 0, looped) and the panorama (mode 0xd, type 13: slot K + 3).
## Director mode 3 (the round end's "great" cameras, `great_start` / `great_step`, slot type 2) lives here too, as it hands
## the view back through the fader.

const ORBIT_VIEW := 3
const FADER_SLOT := 8
const POINTERS := 0x1d70                  # the slot table's object pointers (FUN_00219eb0)
const ACTIVE := 0x4435a4                  # DAT_004435a4: a throw camera runs (1 / 2: P1's / P2's)
const ENABLED := 0x4435ac                 # DAT_004435ac: FUN_0021e230 runs the slot only while set
const FREEZE := 0x4435a8                  # DAT_004435a8: the track's frame stands still
const CUT_INDEX := 0x4435b0               # DAT_004435b0: the track's current segment
const XFADE_RECORD := 2                    # a format-0 track's record type whose cut cross-fades (FUN_00225388)
const MOTION_TYPE := 7                     # the MotionCamera's type id (+0x20, FUN_0022aa18)
const FADE_OVERRIDE := 0x445874           # DAT_00445874: 1 / 2 end the fade tasks at their target / at 0
const FRAME_COUNT := 0x399590             # DAT_00399590: the frame counter
const FLOOR_MODE := 0x419dec              # DAT_00419dec / df0: the MotionCamera eye's floor
const FLOOR_HEIGHT := 0x419df0
const F_HITSTOP := 0x22c5                 # FUN_001997d8: the pause or either fighter's hit-stop
const F_THROWING := 0x238c
const F_ROOT_TRAVEL := [0x4390, 0x4394]   # the opponent's root step (x, z) and its correction +0x4480 .. +0x4488
const F_ROOT_BACK := 0x4480
const NEAR_YAW := 0.0865                  # the orbit's yaw swing past its base
const JUMP := 1.8                         # keys farther apart than this cut instead of blending
const KEY_SCALE := 0.000999999931         # mm -> m
const THROW_SLOT := 3
const MOTION_VIEW := 2                    # the bout's MotionCamera ("ThrowMotion") the tracks play on
const COMMAND := 47                       # the motion scripts' command: sc3_camera_director(fighter, 5, frames, flags)
const PRESETS := [0x512c3022, 0x51310824, 0x54428502, 0x52210222, 0x58311024, 0x58311024, 0x64410222, 0x64240822]  # 0x4439d0
const FLAG_GROUPS := 0x443a34             # FUN_002268a0: the chosen flags by group
const GAME_MODE := 0x419d1e               # 0xb: no throw camera
const NO_THROW := 0x419d1c               # (u16; the game mode DAT_00419d1e follows)
const DIRECTOR_MODE := 0x445808
const F_LENGTH := 0x420                   # the fighter's motion length: the orbit's end frame (under 90: none)
const F_CAMERAS := 0x3ddc                 # the fighter's camera container (the track path's tables)
const PITCH_SPEED := {4: 9.99999975e-05, 8: 0.000999999931, 0x10: 0.00364999985}
const YAW_SPEED := {0x40: 0.000999999931, 0x80: 0.00199999986, 0x100: 0.00376499980}
const DIST_RATE := {0x1000000: 0.0, 0x2000000: 0.00199999986, 0x4000000: 0.00599999959, 0x8000000: 0.00999999978}
const PITCH_RANGE := [-0.0386499986, 0.0764999986]
const DIST_RANGE := [3.5, 10.7649994]
const GROUND_MODE := 1                    # FUN_0022acb0's floor query mode: skips ring-out, takes water (B03 0x22a8ec)

var d: CameraDirector
var xfade: CrossFade                       # the picture cross-fade a format-0 track's cut can start (RoundFlow.xfade), null none
var scene_inverse := Callable()            # () -> Transform3D: the stage's instance motion M^-1 as the frame before left it (the render
                                        # context's +0x414), which the tracks of a flagged segment play in; none: the world
var m: EeMem
var tasks: Array = []                     # FUN_0021a208's fade tasks {cam, start, to, frames, n}
var ground := Callable():                 # (x, z) -> the stage floor's height under the point (FUN_001c28d8 in GROUND_MODE), else 0;
	set(v):                                 # the same query (mode 1) as the cameras' base (BoutCamera.ground)
		ground = v
		d.ground = v


func _init(director: CameraDirector) -> void:
	d = director
	m = director.m


static func g(a10: int) -> int:
	return BoutCamera.g(a10)


static func f(x: float) -> float:
	return EeMem.f(x)


func _gs(a10: int) -> int:
	return m.s32(g(a10)) if m.has(g(a10), 4) else 0


func _g16(a10: int) -> int:
	return m.u16(g(a10)) if m.has(g(a10), 2) else 0


func _paused() -> bool:
	return d._paused()


func _held() -> bool:                     # FUN_001997d8
	return _paused() or m.u8(BoutCamera.P1 + F_HITSTOP) != 0 or m.u8(BoutCamera.P2 + F_HITSTOP) != 0


func _step_frames() -> float:
	return m.f32(g(BoutCamera.STEP)) if m.has(g(BoutCamera.STEP), 4) else 1.0


## FUN_00219eb0: the slot table's object k.
func slot_object(k: int) -> int:
	return m.u32(g(CameraDirector.SLOTS) + POINTERS + 4 * k)


## FUN_00136680 -> FUN_00136090: sub-camera k's weight (at most 1); the root's blend bookkeeping restarts.
func set_weight(k: int, w: float) -> void:
	if k < 0 or k >= 8:
		return
	var cam := d.view(k)
	if cam != 0:
		m.wf(cam + 0x8c, minf(w, 1.0))
	var root := m.u32(g(CameraDirector.VIEWS) + 0x10)
	if m.has(root + 0x2e8, 0x10):
		m.w32(root + 0x2f0, k)
		for o in [0x2f4, 0x2e8, 0x2ec]:
			m.w32(root + o, 0)


func weight(k: int) -> float:
	var cam := d.view(k)
	return m.f32(cam + 0x8c) if cam != 0 else 0.0


# ---- the fader (slot 8, type 1, FUN_0021a690) -------------------------------------------------------------------

## FUN_0021a2e8: cross-fade from sub-camera `from` to `to` over `frames` (an eased curve), starting at `to`'s weight.
func fade(to: int, from: int, frames: int) -> void:
	var o := slot_object(FADER_SLOT)
	var w := weight(to)
	m.w32(o + 0x60, from)
	m.w32(o + 0x70, to)
	m.w32(o + 0x80, maxi(frames, 1))
	m.wf(o + 0x6c, w)
	m.w32(o + 0x7c, 2)
	m.w32(o, 0)
	m.wf(o + 0x68, f(1.0 - w))


## FUN_0021a520 / FUN_0021a590: the eased share of `to` (1 - (cos(n / 2 frames turns) / 2 + 1/2)).
func _fade_in(o: int) -> void:
	if _paused():
		return
	var frames := m.s32(o + 0x80)
	if frames < 2:
		m.wf(o + 0x5c, 0.0)
		m.wf(o + 0x64, 1.0)
		return
	var n := m.s32(o)
	var c := 1.0
	if n < frames:
		c = f(1.0 - f(f(BoutCamera.sin_t(f(f(float(n) / float(frames + frames)) + 0.25)) * 0.5) + 0.5))
	var w := f(m.f32(o + 0x6c) + f(m.f32(o + 0x68) * c))
	m.wf(o + 0x64, w)
	m.wf(o + 0x5c, f(1.0 - w))


## FUN_0021a690: one frame of the fader.
func fader_step() -> void:
	var o := slot_object(FADER_SLOT)
	if o == 0:
		return
	if _gs(0x419d28) == 2 and _type(0) == 0 and _type(1) == 6:   # the GameCamera and a stare camera share the weight
		var w := []
		for k in 8:
			w.append(weight(k))
		if w[0] + w[1] + w[2] + w[3] + w[4] + w[5] + w[6] + w[7] > 1.0:
			set_weight(0, 1.0 - (w[1] + w[2] + w[3] + w[4] + w[5] + w[6] + w[7]))
	if _paused():
		return
	var mode := m.s32(o + 0x7c)
	var to := m.s32(o + 0x70)
	match mode:
		0, 1:
			m.w32(o, 0)
		2, 3:
			if m.s32(o) == 0:
				var sum := 0.0
				for k in 8:
					var w := weight(k)
					m.wf(o + 0x1c + 4 * k, w)
					sum = f(sum + w)
				m.wf(o + 0x18, sum)
			_fade_in(o)
			set_weight(to, m.f32(o + 0x64))
			for k in 8:
				if k != to:
					set_weight(k, f(m.f32(o + 0x5c) * EeMem.div(m.f32(o + 0x1c + 4 * k), m.f32(o + 0x18))))   # 0 / 0 is the largest float
			m.w32(o, m.s32(o) + 1)
			if m.s32(o + 0x80) <= m.s32(o):
				if to == 0 and mode == 3:
					var gc := d.view(0)
					m.w32(gc + 0x230, 0)                   # FUN_00228fe8
					m.w32(gc + 0x228, 0)
				else:
					set_weight(to, 1.0)
					for k in 8:
						if k != to:
							set_weight(k, 0.0)
				m.w32(o + 0x7c, 0)
				m.w32(o, 0)
		4:
			_fade_in(o)
			set_weight(to, m.f32(o + 0x64))
			set_weight(m.s32(o + 0x60), m.f32(o + 0x5c))
			if not _paused():
				m.w32(o, m.s32(o) + 1)
			if m.s32(o) >= m.s32(o + 0x80):
				set_weight(to, 1.0)
				set_weight(m.s32(o + 0x60), 0.0)
				m.w32(o + 0x7c, 1)
	var act := _gs(ACTIVE)
	if act == 1 and m.u8(BoutCamera.P1 + F_THROWING) == 0 or act == 2 and m.u8(BoutCamera.P2 + F_THROWING) == 0:
		m.w32(g(ACTIVE), 0)


## FUN_00136790(views) [B03]: the type id (+0x20) of the heaviest sub-camera (FUN_00136208: the first of the 8 views with the
## largest weight +0x8c above 0, else view 0); -1 without one.
func heaviest_type() -> int:
	var best := 0.0
	var k := 0
	for i in 8:
		var cam := d.view(i)
		var w := m.f32(cam + 0x8c) if cam != 0 else 0.0
		if best < w:
			best = w
			k = i
	return _type(k)


## FUN_00227958: sub-camera k's type id (+0x20), -1 without one.
func _type(k: int) -> int:
	var cam := d.view(k)
	return m.s32(cam + 0x20) if cam != 0 else -1


## FUN_0021a208: a linear fade task of sub-camera `cam` to `to` over `frames` (when its weight differs).
func fade_task(to: float, cam: int, frames: int) -> void:
	var w := weight(cam)
	if w == to:
		return
	m.w32(slot_object(FADER_SLOT) + 0x7c, 1)
	tasks.append({cam = cam, start = w, to = to, frames = frames, n = 0})


## FUN_0021a0d8: one frame of every fade task.
func tasks_step() -> void:
	if _paused():
		return
	var keep := []
	for t in tasks:
		set_weight(t.cam, f(t.start + f(f(f(t.to - t.start) / float(t.frames)) * float(t.n))))
		var override := _gs(FADE_OVERRIDE)
		if override != 0:
			set_weight(t.cam, t.to if override == 1 else 0.0)
			continue
		if t.n < t.frames:
			t.n += 1
			keep.append(t)
	tasks = keep


# ---- the bout's slots and the start (director modes 4 / 5) ---------------------------------------------------------

## sc3_camera_director mode 4 (the bout's cameras), as the viewer needs it: the views' root at `root` (0x320 bytes) with the
## GameCamera `game_cam` as sub-camera 0 (weight 1), a MotionCamera ("ThrowMotion") at `root` + 0x1400 as sub-camera 2 and
## an AttentionCamera at `root` + 0x1000 as sub-camera 3 (+0x68 0.55, +100 = 2), the slot table with slot 3 a throw slot
## (type 12, idle: +0x10 = 0) and slot 8 the fader (type 1).  The game's mode 4 leaves sub-camera 0's weight as it is (FUN_00220778
## case 4 makes only the sub-cameras 2 and 3, each at weight 0) [C code; C capture `intro_standard1.json`: 0.9993 from phase 1's
## fade into phase 2]: `keep_game` does so (phase 2's frame 0 after the round intro); the viewer's own set-ups give it 1.
static func setup_bout(mem: EeMem, root: int, game_cam: int, keep_game := false) -> void:
	var table := g(CameraDirector.SLOTS)
	CameraShake.ready(mem)
	for r in [[table, 0x1d94], [g(0x4435a0), 0x20], [g(0x445870), 0x10], [g(0x443a30), 0x30],
			[root, 0x320], [root + 0x1000, 0x300], [root + 0x1400, 0x300]]:
		if not mem.has(r[0], r[1]):
			mem.alloc(r[0], r[1])
	mem.w32(g(CameraDirector.VIEWS) + 0x10, root)
	mem.w32(root + 0xf8, game_cam)
	if not keep_game:
		mem.wf(game_cam + 0x8c, 1.0)
	var cam := root + 0x1000
	mem.w32(root + 0xf8 + 4 * THROW_SLOT, cam)
	CameraDirector.fresh_camera(mem, cam)
	mem.wf(cam + 0x8c, 0.0)
	mem.wf(cam + 0x68, CameraDirector.EYE_FLOOR)
	mem.w32(cam + 100, 2)
	var motion := root + 0x1400
	mem.w32(root + 0xf8 + 4 * MOTION_VIEW, motion)
	motion_init(mem, motion)
	mem.wf(motion + 0x8c, 0.0)                        # FUN_00227230's type 7 stores its f12 as the weight: 0 in mode 4 [C code]
	mem.w32(motion + 100, 3)                          # FUN_00134050, +0x68 0.3
	for k in [THROW_SLOT, FADER_SLOT]:
		var o: int = table + CameraDirector.SLOT_STRIDE * k + CameraDirector.SLOT_OBJ
		mem.w32(table + POINTERS + 4 * k, o)
	mem.w32(table + 4 * THROW_SLOT, 12)
	if not mem.has(g(DIRECTOR_MODE), 4):
		mem.alloc(g(DIRECTOR_MODE), 4)
	mem.w32(g(DIRECTOR_MODE), 4)


## FUN_0021aad8 (director mode 5, the command 47): arm the throw slot for `fighter` with the flags (args 1..2: hi << 16 | lo)
## and the start delay (arg 3, at most 15 frames).  Returns false when the game would not (game mode 0xb, DAT_00419d1c).
func start(fighter: int, flags: int, frames: int) -> bool:
	var event_mode := _g16(GAME_MODE) == 0xb
	if m.has(g(DIRECTOR_MODE), 4):                     # case 5's mode word, armed or not: in the attract 4 while slot 3 keeps
		m.w32(g(DIRECTOR_MODE), 0x12 if event_mode else 4)   # the showcase [C capture camera_director2.json, phase 2 frame 403]
	if _g16(NO_THROW) != 0 or event_mode:
		return false
	var o := slot_object(THROW_SLOT)
	m.w32(o + 0x10, 1)
	m.w32(slot_object(FADER_SLOT) + 0xa4, 1)
	m.w32(o + 0x334, flags)
	m.w32(o + 0x338, fighter)
	_arm(o)
	m.w32(o, 0)
	m.w32(g(ACTIVE), m.u8(fighter + BoutCamera.F_SIDE) + 1)
	m.w32(o + 0x328, mini(frames, 0xf))                # FUN_0021aa88
	return true


## The command 47's arguments (the ids' halfwords after the command) -> [flags, frames] (A10 0x175cc8).
static func command_args(args: PackedInt32Array) -> Array:
	var n := args.size() - 1
	var hi_lo := ((args[1] & 0xffff) << 16) | (args[2] & 0xffff) if n >= 2 else 0
	match n:
		1:
			return [EeMem.s16v(args[1]), 0xf]
		2:
			return [hi_lo, 0xf]
		3:
			return [hi_lo, EeMem.s16v(args[3])]
	return [0, 0xf]


## FUN_0021d470: the orbit or (flags 0x8001, or 0x8003 three times in four) the camera track.
func _arm(o: int) -> void:
	if _g16(NO_THROW) != 0 or _gs(DIRECTOR_MODE) == 0x12:
		return
	m.w32(g(ENABLED), 1)
	m.w32(o + 0x10, 1)
	var flags := m.u32(o + 0x334)
	var track := false
	if flags & 0x8003 == 0x8003:
		track = f(float(d.rand_libc.call()) * 100.0) < 75.0
	elif flags & 0xffff == 0x8001:
		track = true
	if track:
		_arm_track(o)
		m.w32(o + 0x318, 1)
	else:
		_arm_orbit(o)
		m.w32(o + 0x318, 0)


## sc3_container_chunk on the camera sets (`u32 n; u32 off[n + 1]`): item k [L: the spec 0x4cf3d8 adds nothing].
func _item(c: int, k: int) -> int:
	return c + m.u32(c + 4 + 4 * k)


## FUN_0021d530: the throw's track from the fighter's camera sets +0x3ddc (KH11 chunk 2): the throw number (the flags' high
## half +0x336) picks a choice row of item 1 (0x28 bytes: +0x18 the count, +0x20 the track numbers); a random one whose
## record (item 0, 0x7c bytes) allows the side the GameCamera keeps the thrower on (+0x34 / +0x36; +0x28 the mirror) plays
## its keys (item 2 + n, format 2) on sub-camera 2 with the record's fade frames +0x38 / +0x3a and cut list +0x3c / +0x3e.
func _arm_track(o: int) -> void:
	var fi := m.u32(o + 0x338)
	var c := m.u32(fi + F_CAMERAS) if fi != 0 else 0
	if c == 0:
		m.w32(o + 0x324, 4)
		return
	var left := m.u32(d.view(0) + 0x2e8)
	m.w32(o + 0x28, 0)
	var entry := m.u16(o + 0x336)
	m.w32(o + 0x330, entry)
	var records := _item(c, 0)
	var choices := _item(c, 1)
	m.w32(o + 0x18, records)
	m.w32(o + 0x1c, choices)
	if entry <= m.u16(choices + 2):
		m.w32(o + 0x78, 3)
		m.w32(o + 0x20, 2)
		m.w32(o + 0x84, 2)
		m.w32(o + 0x24, 0)
		var count := m.u16(choices + entry * 0x28 + 0x18)
		var ok := false
		var track := 0xff
		var rec := 0
		for tries in 100:
			if count == 0:
				break
			var r: int = d.rand_int.call(count)
			m.w32(o + 0x32c, r)
			track = m.u16(choices + (entry * 0x14 + r) * 2 + 0x20)
			rec = records + track * 0x7c
			var s3 := m.s16(rec + 0x34)
			var s4 := m.s16(rec + 0x36)
			if left == fi:
				if s3 == 0:
					m.w32(o + 0x28, 0)
					ok = true
				elif s3 == 1 and s4 == 1:
					m.w32(o + 0x28, 1)
					ok = true
			elif s3 == 0:
				if s4 == 1:
					m.w32(o + 0x28, 1)
					ok = true
			elif s3 == 1:
				m.w32(o + 0x28, 0)
				ok = true
			if ok:
				break
		if track != 0xff and ok:
			var fader := slot_object(FADER_SLOT)
			var keys := _item(c, track + 2)
			m.w32(fader + 0xa8, 0)
			m.w32(fader + 0xb0, keys)
			m.wf(o + 0x31c, float(m.u16(rec + 0x38)))
			m.wf(o + 0x320, float(m.u16(rec + 0x3a)))
			m.wf(o + 4, 0.0)
			m.w32(o, 0)
			m.w32(o + 0x28c, keys)
			m.w32(o + 0x30, rec + 0x3e)
			m.w32(o + 0x2c, rec + 0x3c)
			m.w32(o + 0x324, 0)
			m.wf(o + 0x304, float(m.u16(keys + 4)))
			return
	m.w32(o + 0x324, 4)


## The random choice of one flag in a group (the bits in order; `gaps` the draws that set nothing, as in the game).
func _pick(o: int, bits: Array) -> void:
	var r: int = d.rand_int.call(bits.size())
	if bits[r] != 0:
		m.w32(o + 0x334, m.u32(o + 0x334) | bits[r])


## FUN_0021d7d0: the orbit's start from the GameCamera (pitch, yaw, distance, target) and the flags: bit 0 picks one of
## the presets 0x4439d0 among the bits 1..8; else every empty group draws one of its flags.
func _arm_orbit(o: int) -> void:
	for k in [0x308, 0x30c, 0x310]:
		m.w32(o + k, 0)
	var cam := d.view(ORBIT_VIEW)
	m.w32(cam + 100, 3)                                 # FUN_00134040, then FUN_00134050
	m.wf(cam + 0x68, 0.5)
	var gc := d.view(0)
	var left := m.u32(gc + 0x2e8)
	var p := m.f32(gc + 0x40)
	var y := m.f32(gc + 0x44)
	var dist := m.f32(gc + 0x60)
	var fi := m.u32(o + 0x338)
	if fi != 0:
		m.w32(o + 0x314, 0 if left == fi else 1)
	var flags := m.u32(o + 0x334)
	var none := flags == 0
	m.wf(o + 0x2fc, y)
	m.wf(o + 0x2c8, p)
	m.wf(o + 0x2cc, y)
	m.wf(o + 0x2d0, dist)
	m.wf(o + 0x2f8, 0.0)
	m.wf(o + 0x300, 0.0)
	if flags & 1:
		var pick := []
		for k in 8:
			if flags & (2 << k):
				pick.append(k)
		var i: int = pick[int(d.rand_int.call(pick.size()))] if not pick.is_empty() else 0
		m.w32(o + 0x334, PRESETS[i])
	else:
		if flags & 0x1e == 0:
			_pick(o, [2, 4, 8, 0x10])
		if m.u32(o + 0x334) & 0x1e0 == 0:
			_pick(o, [0x20, 0x40, 0x80, 0x100])
		if m.u32(o + 0x334) & 0xe00 == 0:
			_pick(o, [0x200, 0x400, 0x800])
		if m.u32(o + 0x334) & 0xe000 == 0 and m.u32(o + 0x334) & 0x20 == 0:
			_pick(o, [0x2000, 0x4000, 0x8000])
		if m.u32(o + 0x334) & 0x70000 == 0:
			_pick(o, [0x10000, 0x20000, 0x40000])
		if m.u32(o + 0x334) & 0x180000 == 0 and m.u32(o + 0x334) & 2 == 0:
			_pick(o, [0x80000, 0])                    # the game tests the draw against 2: 1 sets nothing
		if m.u32(o + 0x334) & 0xe00000 == 0:
			_pick(o, [0x200000, 0x400000])
		if m.u32(o + 0x334) & 0xf000000 == 0:
			_pick(o, [0x1000000, 0x2000000, 0x4000000, 0x8000000])
		if m.u32(o + 0x334) & 0x30000000 == 0:
			_pick(o, [0x10000000, 0x20000000])
		if m.u32(o + 0x334) & 0xc0000000 == 0:
			_pick(o, [0x40000000, 0x80000000])
	flags = m.u32(o + 0x334)
	if none and flags & 0xc00000 and flags & 0x90000:
		flags = (flags & 0xfff6ffff) | 0x20000
		m.w32(o + 0x334, flags)
	if m.has(g(FLAG_GROUPS), 0x2c):                      # FUN_002268a0
		for kv in [[0x443a38, 0xc0000000], [0x443a3c, 0x1e], [0x443a40, 0x1e0], [0x443a58, 0xe00], [0x443a4c, 0xe000],
				[0x443a54, 0x70000], [0x443a48, 0x180000], [0x443a5c, 0xe00000], [0x443a44, 0xf000000], [0x443a34, 0x30000000]]:
			m.w32(g(kv[0]), flags & kv[1])
	m.wf(o + 0x2f8, p)
	m.wf(o + 0x2d4, 0.0)
	m.wf(o + 0x2d8, 0.0)
	m.wf(o + 0x300, dist)
	m.wf(o + 0x2dc, 0.0)
	if flags & 0x10000000:
		m.w32(o + 0x2c0, 0)
	if flags & 0x20000000:
		m.w32(o + 0x2c0, 1)
	if flags & 0x40000000:
		m.w32(o + 0x2c4, 0)
	if flags & 0x80000000:
		m.w32(o + 0x2c4, 1)
	for b in PITCH_SPEED:
		if flags & b:
			m.wf(o + 0x2d4, PITCH_SPEED[b])
	for b in YAW_SPEED:
		if flags & b:
			m.wf(o + 0x2d8, YAW_SPEED[b])
	if flags & 0x200:
		m.wf(o + 0x2fc, f(m.f32(o + 0x2fc) - NEAR_YAW) if left == fi else f(m.f32(o + 0x2fc) + NEAR_YAW))
	if flags & 0x800:
		var same := m.u8(left + BoutCamera.F_SIDE) == m.u8(fi + BoutCamera.F_SIDE)
		m.wf(o + 0x2fc, f(m.f32(o + 0x2fc) + NEAR_YAW) if same else f(m.f32(o + 0x2fc) - NEAR_YAW))
	if flags & 0x10000:
		m.wf(o + 0x2f8, f(p - 0.0299999993))
	if flags & 0x40000:
		m.wf(o + 0x2f8, f(p + 0.0799999982))
	if flags & 0x200000:
		m.wf(o + 0x300, dist)
	if flags & 0x400000:
		m.wf(o + 0x300, f(dist + 2.0))
	if flags & 0x800000:
		m.wf(o + 0x300, 10.0)
	for b in DIST_RATE:
		if flags & b:
			m.wf(o + 0x2dc, DIST_RATE[b])
	m.wf(o + 0x300, maxf(minf(m.f32(o + 0x300), DIST_RANGE[1]), DIST_RANGE[0]))
	m.wf(o + 0x2ec, PITCH_RANGE[1])
	m.wf(o + 0x2e0, PITCH_RANGE[0])
	m.wf(o + 0x2f8, minf(maxf(m.f32(o + 0x2f8), PITCH_RANGE[0]), PITCH_RANGE[1]))
	m.wf(cam + 0x40, m.f32(o + 0x2f8))
	m.wf(cam + 0x44, m.f32(o + 0x2fc))
	m.wf(cam + 0x60, m.f32(o + 0x300))
	for i in 3:
		m.wf(cam + 0x50 + 4 * i, m.f32(gc + 0x50 + 4 * i))
	var length := m.f32(fi + F_LENGTH) if fi != 0 else 0.0
	m.wf(o + 4, 0.0)
	m.wf(o + 0x304, length)
	m.w32(o + 0x324, 4 if length < 90.0 else 0)


# ---- the director's track slots (types 3 / 13: FUN_0021ac88 / FUN_0021ad48) -----------------------------------------

const INTRO_TYPE := 3
const PANORAMA_TYPE := 13
const READY := 0x8c                       # the fader's +0x8c: the track file is loaded (FUN_002244a8 / FUN_002247c8)


## The stage intro (FUN_00224300 loads the stage's a4 slot K + 1 to `file`, FUN_00224188 sets it up; director mode 1) or,
## with `panorama`, the panorama (FUN_00224628: slot K + 3, director mode 0xd): sub-camera 3 a MotionCamera alone with weight
## 1 (FUN_00227068), slot 3 of type 3 (FUN_0021aba0) / 13 (FUN_0021acf8) playing the file as format 0 (the block table at
## `file`, the keys from `file` + 0x48) on it, looped.  Returns the slot object.
static func setup_track(mem: EeMem, root: int, file: int, panorama := false) -> int:
	var table := g(CameraDirector.SLOTS)
	CameraShake.ready(mem)
	for r in [[table, 0x1d94], [g(0x4435a0), 0x20], [g(0x445870), 0x10], [root, 0x320],
			[root + 0x1400, 0x300]]:
		if not mem.has(r[0], r[1]):
			mem.alloc(r[0], r[1])
	mem.w32(g(CameraDirector.VIEWS) + 0x10, root)
	var cam := root + 0x1400
	motion_init(mem, cam)
	mem.w32(root + 0xf8 + 4 * ORBIT_VIEW, cam)
	mem.wf(cam + 0x8c, 1.0)
	for k in [THROW_SLOT, FADER_SLOT]:
		mem.w32(table + POINTERS + 4 * k, table + CameraDirector.SLOT_STRIDE * k + CameraDirector.SLOT_OBJ)
	var o: int = table + CameraDirector.SLOT_STRIDE * THROW_SLOT + CameraDirector.SLOT_OBJ
	var fader: int = table + CameraDirector.SLOT_STRIDE * FADER_SLOT + CameraDirector.SLOT_OBJ
	mem.w32(table + 4 * THROW_SLOT, PANORAMA_TYPE if panorama else INTRO_TYPE)
	for k in range(0, 0x88, 4):
		mem.w32(o + k, 0)
	mem.w32(o + 0x20, ORBIT_VIEW)
	mem.w32(o + 0x78, 1 if panorama else 0)
	mem.w32(o + 0x84, 0)
	mem.w32(o + 0x24, 1)
	mem.w32(o + 0x10, 1)
	if panorama:
		mem.w32(o + 0x2a0, file + 0x48)
		mem.w32(o + 0x70, file)
	mem.w32(fader + 0xa8, file)
	mem.w32(fader + 0xb0, file + 0x48)
	mem.w32(fader + READY, 1)
	mem.w32(fader + 0x10, 1)                           # FUN_0021e318
	mem.w32(g(FREEZE), 0)
	return o


## The other track slots: type 14 (FUN_0021ae08, mode 0xe, format 2 once: FUN_0021adb8), 17 (FUN_0021aec8, mode 0xf: no
## frame advance of its own) wait for the fader's +0x94 / +0x9c; type 16 (FUN_0021afe0, mode 0x11) plays at once and keeps
## its placement +0x40 .. +0x58 (only +0x60 / +0x68 cleared).  Which loader fills their tables is not traced [L].
const TRACK_READY := {3: 0x8c, 13: 0x8c, 14: 0x94, 17: 0x9c}


## Director modes 0x12 / 0x13 (the bout's variants of mode 4; ported from the code only [L]).  Both free the GameCameras
## (FUN_00228fe8), arm slot 3's throw slot idle on a fresh AttentionCamera 3 (+0x68 0.55, +100 = 2) and put the
## "ThrowMotion" MotionCamera on sub-camera 2 (+100 = 3, +0x68 0.3).  0x12 (mode 5 in game mode 0xb) also freezes the
## GameCamera's current view into an AttentionCamera on sub-camera 7 (rates 1, the smoothed angles, distance and target as
## both goal and smoothed values) without moving any weight; 0x13 clears slot 5 and gives sub-camera 5 alone the view of
## the point (-0.6, 1.2, 0) with level angles.  `extra` holds the place of sub-cameras 5 / 7 (0x400 bytes each).
func bout_variant(mode: int, extra: int) -> void:
	var table := g(CameraDirector.SLOTS)
	var root := m.u32(g(CameraDirector.VIEWS) + 0x10)
	var gc := d.view(0)
	var snap := {}
	for o in [0x120, 0x124, 0x128, 0x110, 0x100, 0x104, 0x108]:
		snap[o] = m.f32(gc + o)
	m.w32(root + 0xf8 + 4 * MOTION_VIEW, 0)              # FUN_00227930(.., 2)
	if mode == 0x13:
		for k in [5, THROW_SLOT]:
			m.w32(table + POINTERS + 4 * k, 0)
			m.w32(table + 4 * k, 0)
	for k in [0, 1]:
		var c := d.view(k)
		if c != 0:
			m.w32(c + 0x230, 0)
			m.w32(c + 0x228, 0)
	for k in [5, 7] if mode == 0x12 else [5]:
		var at: int = extra + 0x400 * (0 if k == 5 else 1)
		if not m.has(at, 0x300):
			m.alloc(at, 0x400)
		m.w32(root + 0xf8 + 4 * k, at)
	for k in [5, ORBIT_VIEW] if mode == 0x12 else [ORBIT_VIEW]:
		var c := d.view(k)
		var w := m.f32(c + 0x8c)
		CameraDirector.fresh_camera(m, c)
		m.wf(c + 0x8c, w)
		m.w32(c + 0x148, 0)
		m.wf(c + 0x68, CameraDirector.EYE_FLOOR)
		m.w32(c + 100, 2)
	var o3: int = table + CameraDirector.SLOT_STRIDE * THROW_SLOT + CameraDirector.SLOT_OBJ
	m.w32(table + POINTERS + 4 * THROW_SLOT, o3)
	m.w32(table + 4 * THROW_SLOT, 12)
	m.w32(o3 + 0x10, 0)
	var motion := root + 0x1400
	m.w32(root + 0xf8 + 4 * MOTION_VIEW, motion)
	motion_init(m, motion)
	m.w32(motion + 100, 3)
	if mode == 0x12:
		var c7 := d.view(7)
		CameraDirector.fresh_camera(m, c7)
		m.wf(c7 + 0x8c, 0.0)
		m.w32(c7 + 0x148, 0)
		for i in 3:
			m.wf(c7 + 0x120 + 4 * i, snap[0x120 + 4 * i])
			m.wf(c7 + 0x40 + 4 * i, snap[0x120 + 4 * i])
			m.wf(c7 + 0x100 + 4 * i, snap[0x100 + 4 * i])
			m.wf(c7 + 0x50 + 4 * i, snap[0x100 + 4 * i])
		m.wf(c7 + 0x110, snap[0x110])
		m.wf(c7 + 0x60, snap[0x110])
	else:
		var c5 := d.view(5)
		CameraDirector.fresh_camera(m, c5)
		for kv in [[0x50, -0.600000024], [0x54, 1.20000005], [0x58, 0.0], [0x40, 0.0], [0x44, 0.0], [0x48, 0.0]]:
			m.wf(c5 + kv[0], kv[1])
		for k in 8:
			set_weight(k, 1.0 if k == 5 else 0.0)
		m.w32(slot_object(FADER_SLOT) + 0x7c, 1)


# ---- director mode 0x10: the FreeCamera (camera type 2, vtable 0x4b17c0) -----------------------------------------------

const FREE_TYPE := 2
const FREE_VIEW := 6
const FREE_ORBIT := 0x80                  # pad button: fly instead of orbiting


## FUN_001349a8: the FreeCamera's start (speed +0x1c0 0.01, range 0.5 .. 250, target (0, 1.5, 0), 10 m, eye (0, 1, 5), rates 1);
## its pad block (+0x1cc: u32 buttons, f32 sticks +0x10 / +0x14 / +0x18 / +0x1c) is attached by the caller.
func free_init(cam: int, pad: int) -> void:
	CameraDirector.fresh_camera(m, cam)
	m.w32(cam + 0x20, FREE_TYPE)
	for kv in [[0x1c0, 0.00999999978], [0x54, 1.5], [0x60, 10.0], [0x14, 1.0], [0x18, 5.0], [0x170, 0.0], [0x174, 1.0]]:
		m.wf(cam + kv[0], kv[1])
	m.w32(cam + 0x148, 1)
	m.w32(cam + 0x1c8, 0)
	m.w32(cam + 0x1cc, pad)


## FUN_00134b68 (only while the debug control runs: FUN_001354b8's two flags), then FUN_00132f88.  Orbit mode (button 0x80
## off): the zoom speed +0x1c4 grows with the right stick's y squared (0.4, at most 1.024 a frame) or buttons 0x100 / 0x200
## (0.006), else decays by 1/4; the left stick (squared x 0.06) or buttons 0x400 / 0x800 (yaw 0.0035) and 0x1000 / 0x2000
## (pitch 0.002) turn it; the eye moves along the view by the zoom speed and the target sits 5 m ahead.  Fly mode: the left
## stick or the buttons 0x400 / 0x800 / 0x1000 / 0x2000 move the eye across / up at the speed +0x1c0 (growing 0.005 a frame
## to 0.05, 0.25 with button 4, decaying by 1/4 when released or changed).
func free_step(cam: int) -> void:
	var pad := m.u32(cam + 0x1cc)
	if pad != 0:
		_free_control(cam, pad)
	_motion_base(cam)


func _free_control(cam: int, pad: int) -> void:
	var step := _step_frames()
	var b := m.u32(pad)
	var ax := m.f32(pad + 0x18)
	var ay := m.f32(pad + 0x1c)
	var bx := m.f32(pad + 0x10)
	var by := m.f32(pad + 0x14)
	var turn := ax != 0.0 or ay != 0.0
	var move := bx != 0.0 or by != 0.0
	if b & FREE_ORBIT == 0:
		var v := m.f32(cam + 0x1c4)
		var cap := f(step * 1.02399993)
		if move and by != 0.0:
			var k := f(f(absf(by) * 0.399999976) * step)
			v = minf(maxf(f(v + f(k * k)), 0.0), cap) if by < 0.0 else minf(maxf(f(v - f(k * k)), -cap), 0.0)
		elif move or b & 0x300 == 0:
			v = f(v * 0.25)
		elif b & 0x200 == 0:
			v = minf(maxf(f(v - 0.00599999959), -cap), 0.0)
		else:
			v = minf(maxf(f(v + 0.00599999959), 0.0), cap)
		m.wf(cam + 0x1c4, v)
		if turn:
			if ay != 0.0:
				var k := f(f(absf(ay) * 0.0599999987) * step)
				m.wf(cam + 0x40, f(m.f32(cam + 0x40) + (f(k * k) if ay > 0.0 else -f(k * k))))
			if ax != 0.0:
				var k := f(f(absf(ax) * 0.0599999987) * step)
				m.wf(cam + 0x44, f(m.f32(cam + 0x44) + (-f(k * k) if ax > 0.0 else f(k * k))))
		else:
			for kv in [[0x400, 0x44, -0.00349999988], [0x800, 0x44, 0.00349999988], [0x2000, 0x40, -0.00199999986],
					[0x1000, 0x40, 0.00199999986]]:
				if b & kv[0]:
					m.wf(cam + kv[1], f(m.f32(cam + kv[1]) + f(step * kv[2])))
		m.wf(cam + 0x44, BoutCamera.frac(m.f32(cam + 0x44)))
		var dir := _view_dir(cam)
		for i in 3:
			m.wf(cam + 0x10 + 4 * i, f(m.f32(cam + 0x10 + 4 * i) + f(dir[i] * v)))
		for i in 3:
			var t := f(m.f32(cam + 0x10 + 4 * i) + f(dir[i] * f(v + 5.0)))
			m.wf(cam + 0x50 + 4 * i, t)
			m.wf(cam + 0x100 + 4 * i, t)
	else:
		var d2 := Vector3.ZERO
		if turn:
			if ax != 0.0:
				var k := f(ax * step)
				d2 += _across(cam) * (-f(k * k) if ax > 0.0 else f(k * k))
			if ay != 0.0:
				var k := f(ay * step)
				d2 += Vector3.UP * (-f(k * k) if ay > 0.0 else f(k * k))
		else:
			var spd := m.f32(cam + 0x1c0)
			if b & 0x3c00 == 0 or b & 0x3c00 != m.u32(cam + 0x1c8) & 0x3c00:
				spd = f(spd * 0.25)
			else:
				spd = minf(f(spd + f(step * 0.00499999989)), f(step * (0.25 if b & 4 else 0.049999997)))
			m.wf(cam + 0x1c0, spd)
			if b & 0x400:
				d2 -= _across(cam) * spd
			if b & 0x800:
				d2 += _across(cam) * spd
			if b & 0x2000:
				d2 += Vector3.UP * spd
			if b & 0x1000:
				d2 -= Vector3.UP * spd
		for i in 3:                                     # vtable +0x74 (FUN_00133bc0): the eye moves
			m.wf(cam + 0x10 + 4 * i, f(m.f32(cam + 0x10 + 4 * i) + d2[i]))
	m.w32(cam + 0x1c8, b)


## The view direction of yaw / pitch (the base's eye formula: the eye sits at target - d x this).
func _view_dir(cam: int) -> Vector3:
	var p := m.f32(cam + 0x40)
	var y := m.f32(cam + 0x44)
	var cp := BoutCamera.sin_t(f(p + 0.75))
	return -Vector3(BoutCamera.sin_t(y) * cp, BoutCamera.sin_t(f(p + 0.5)), BoutCamera.sin_t(f(y + 0.25)) * cp)


## The camera's across axis (level, a quarter turn from the view).
func _across(cam: int) -> Vector3:
	var y := m.f32(cam + 0x44)
	return Vector3(BoutCamera.sin_t(f(y + 0.25)), 0.0, -BoutCamera.sin_t(y))


## Director mode 0x10 (a screen): the GameCameras and sub-camera 4 dropped, an AttentionCamera on sub-camera 5 looking at
## (0, 1.5, 0) from 5 m, a MotionCamera on sub-camera 3 and the FreeCamera alone on sub-camera 6 (FUN_00226f70), driven by
## the pad block `pad`.  `extra` holds sub-cameras 5 / 6 (0x400 bytes each).
func free_screen(extra: int, pad: int) -> int:
	var root := m.u32(g(CameraDirector.VIEWS) + 0x10)
	for k in [0, 1, 4]:
		m.w32(root + 0xf8 + 4 * k, 0)
	for k in [5, FREE_VIEW]:
		var at: int = extra + 0x400 * (k - 5)
		if not m.has(at, 0x300):
			m.alloc(at, 0x400)
		m.w32(root + 0xf8 + 4 * k, at)
	var c5 := d.view(5)
	CameraDirector.fresh_camera(m, c5)
	for kv in [[0x50, 0.0], [0x54, 1.5], [0x58, 0.0], [0x40, 0.0], [0x44, 0.0], [0x48, 0.0], [0x60, 5.0]]:
		m.wf(c5 + kv[0], kv[1])
	motion_init(m, root + 0x1400)
	m.w32(root + 0xf8 + 4 * ORBIT_VIEW, root + 0x1400)
	var free := d.view(FREE_VIEW)
	free_init(free, pad)
	for k in 8:
		set_weight(k, 1.0 if k == FREE_VIEW else 0.0)
	return free


## Director mode 0xf + the motion command 4014 (A10 0x1891f8: FUN_00224a48 + FUN_00224ad8): sub-camera 3 a MotionCamera
## alone, slot 3 of type 17 (FUN_0021ae78: format 1, no loop) playing an event camera `data` (the event object
## DAT_0041a890 +0x34 + 4 n, n < 16: the a3 scene's camera chunk 2 + n, `formats/a3-scene-package.md` 5) from +0x88; the
## event advances its frame (+4), the slot does not.  Returns the slot object.
static func setup_event_track(mem: EeMem, root: int, data: int) -> int:
	var o := setup_track(mem, root, data)
	var table := g(CameraDirector.SLOTS)
	var fader: int = table + CameraDirector.SLOT_STRIDE * FADER_SLOT + CameraDirector.SLOT_OBJ
	mem.w32(table + 4 * THROW_SLOT, 17)
	mem.w32(fader + READY, 0)
	mem.w32(fader + 0xa8, 0)
	mem.w32(fader + 0xac, data)
	mem.w32(fader + 0xb0, data + 0x88)
	for k in [0x40, 0x44, 0x48, 0x50, 0x54, 0x58, 0x60, 0x68, 0x28, 0x24, 0]:
		mem.w32(o + k, 0)
	mem.wf(o + 4, 0.0)
	mem.w32(o + 0x10, 1)
	mem.w32(o + 0x78, 6)
	mem.w32(o + 0x20, ORBIT_VIEW)
	mem.w32(o + 0x84, 1)
	mem.w32(o + 0x74, data)
	mem.w32(o + 0x2a0, data + 0x88)
	mem.w32(fader + 0x9c, 1)                           # FUN_00224a18
	return o


const FIGHTER_TRACK := 16                 # slot 3's type of director mode 0x11 (`setup_fighter_track`)


## Director mode 0x11 (FUN_00224b48 / FUN_0021af28; slot type 16): the fighter's first camera-set track (KH11 chunk 2,
## item 2) as format 2 at the fighter's place +0x4420 .. +0x442c and facing, on sub-camera 3, without cuts.
func setup_fighter_track(fighter: int) -> int:
	var c := m.u32(fighter + F_CAMERAS)
	if c == 0:
		return 0
	var o := _slot3(FIGHTER_TRACK)
	_alone(7)
	motion_init(m, d.view(ORBIT_VIEW))
	m.wf(d.view(ORBIT_VIEW) + 0x8c, 1.0)
	m.w32(o + 0x2b4, fighter)
	m.w32(o + 0x84, 2)
	m.w32(o + 0x20, ORBIT_VIEW)
	m.w32(o + 0x78, 5)
	var keys := _item(c, 2)
	var fader := slot_object(FADER_SLOT)
	m.w32(fader + 0xa8, 0)
	m.w32(fader + 0xb0, keys)
	m.w32(o + 0x28c, keys)
	m.w32(o + 0x10, 1)
	for i in 4:
		m.w32(o + 0x50 + 4 * i, m.u32(fighter + 0x4420 + 4 * i))
	m.wf(o + 0x44, m.f32(fighter + CameraDirector.F_YAW))
	m.w32(o + 0x2c, 0)                                  # FUN_00226568: no cut list
	m.w32(o + 0x30, 0)
	m.w32(fader + 0x98, 1)
	return o


## FUN_0021ac88 (type 3) / FUN_0021ad48 (type 13) and the others of TRACK_READY / type 16: once the file is loaded, the slot's
## placement is cleared (world coordinates), the format's player writes the keys and the frame advances (looping at the end
## with +0x24).  `type` defaults to the slot table's type of slot 3.
func track_slot(o: int, type := -1) -> void:
	if type < 0:
		type = m.s32(g(CameraDirector.SLOTS) + 4 * THROW_SLOT)
	if type != 16 and (m.u32(slot_object(FADER_SLOT) + int(TRACK_READY.get(type, READY))) == 0 or m.u32(o + 0x10) == 0):
		return
	var cleared := [0x60, 0x68] if type == 16 else [0x60, 0x48, 0x44, 0x40, 0x58, 0x54, 0x50, 0x68]
	for k in cleared:
		m.w32(o + k, 0)
	play(o)
	if type != 17:
		_advance(o)


# ---- director mode 3: the round end's "great" cameras (FUN_00220778 case 3, jump table 0x4cf5c0; slot type 2) ------

const GREAT_TYPE := 2
const GREAT_STAGES := [5, 6, 7]           # 0x4cf580: these stages draw among all six variants, the others among 2 .. 5
const GREAT_PITCH := 0.00599999959        # 0x3bc49ba5: the pitch goal (+0x20)
const GREAT_DIST := 5.5999999             # the distance goal of FUN_0021b388
const GREAT_FRAMES := 0x77                # the goals are followed for 119 frames
const GREAT_BACK := 60                    # at frame 60 the GameCamera restarts and the fader hands back over 60 frames
const GREAT_SHOTS := [                    # per variant: distance, pitch, yaw offset, target height (-1: the fighters' camera points), rates
	[20.0, 0.159999996, 0.379999995, -1.0, 0.0299999993, 0.0299999993],
	[20.0, 0.159999996, -0.379999995, -1.0, 0.0299999993, 0.0299999993],
	[24.7999992, 0.0399999991, -0.239999995, 1.14999998, 0.0249999985, 0.0399999991],
	[24.7999992, 0.0399999991, -0.239999995, 1.14999998, 0.0249999985, 0.0399999991],
	[22.2000008, 0.0399999991, 0.0, 1.14999998, 0.0249999985, 0.0399999991],
	[22.2000008, 0.0799999982, 0.0, 1.14999998, 0.0249999985, 0.0399999991]]


## Director mode 3 (as `sc3_camera_director(f, 3, .., variant_arg)`): sub-camera 3 a fresh AttentionCamera alone with weight
## 1, looking at the fighters' midpoint from across their line (yaw `-atan2(dz, dx)` plus the variant's offset) far away,
## and slot 3 of type 2 easing it in.  `pick` < 0 draws the variant as the game (by stage, DAT_00419d22 = 1: 4 / 5); 0 .. 5
## forces one.  Returns the slot object.
func great_start(pick := -1, game_arg := 0) -> int:
	var fader := slot_object(FADER_SLOT)
	m.w32(fader + 0x7c, 1)                             # FUN_0021a508
	m.w32(fader + 0x70, m.s32(fader + 0x60))
	m.w32(fader + 0x80, 1)
	var p1 := Vector3(m.f32(BoutCamera.P1 + BoutCamera.F_BODY), m.f32(BoutCamera.P1 + BoutCamera.F_BODY + 4),
			m.f32(BoutCamera.P1 + BoutCamera.F_BODY + 8))
	var p2 := Vector3(m.f32(BoutCamera.P2 + BoutCamera.F_BODY), m.f32(BoutCamera.P2 + BoutCamera.F_BODY + 4),
			m.f32(BoutCamera.P2 + BoutCamera.F_BODY + 8))
	var yaw := f(-BoutCamera.atan_t(f(p2.z - p1.z), f(p2.x - p1.x)))
	var mid := Vector3(f(f(p1.x + p2.x) * 0.5), f(f(p1.y + p2.y) * 0.5), f(f(p1.z + p2.z) * 0.5))
	var v := 2
	if game_arg == 0:
		v = int(d.rand_int.call(6)) if (_g16(0x419c8c) & 0xff) in GREAT_STAGES else int(d.rand_int.call(4)) + 2
	if _g16(0x419d22) == 1:
		v = int(d.rand_int.call(2)) + 4
	if pick >= 0:
		v = pick
	var cam := _alone(1)
	var shot: Array = GREAT_SHOTS[v]
	var cy := m.f32(BoutCamera.P1 + BoutCamera.F_CAM_POINT + 4)
	var ty: float = f(f(cy + m.f32(BoutCamera.P2 + BoutCamera.F_CAM_POINT + 4)) * 0.5) if shot[3] < 0.0 else shot[3]
	m.wf(cam + 0x50, mid.x)
	m.wf(cam + 0x54, ty)
	m.wf(cam + 0x58, mid.z)
	m.wf(cam + 0x60, shot[0])
	var goal := BoutCamera._wrap_half(yaw)
	m.wf(cam + 0x40, shot[1])
	m.wf(cam + 0x44, f(goal + shot[2]))
	m.wf(cam + 0x48, 0.0)
	var o := slot_object(THROW_SLOT)
	m.w32(g(CameraDirector.SLOTS) + 4 * THROW_SLOT, GREAT_TYPE)
	m.w32(o + 0x10, 1)
	m.wf(o + 0x20, GREAT_PITCH)                         # FUN_0021b5f0: the goals
	m.wf(o + 0x24, goal)
	m.wf(o + 0x28, 0.0)
	m.w32(o + 0x48, v)
	m.wf(o + 0x34, shot[4])
	m.wf(o + 0x38, shot[5])
	m.w32(o, 0)
	m.w32(o + 0x30, 0)
	return o


## Phase 1's frame 0 in a player's bout (sc3_phase1_round_intro A10 0x1aa8d0 with DAT_00419d1c = 0, every round): the throw
## camera's end (FUN_0021e2b0), DAT_00445874 = 1 (the fade tasks end at their targets until a camera track's fade-out clears it)
## and the director's mode 3 (`great_start`, its fourth argument 0: the variant drawn by stage).  The phase lasts 0x78 frames,
## so the great camera's hand-back (frames 60 .. 119) ends with it and phase 2's frame 0 sets up mode 4 (A10 0x1aac60).  Returns
## the slot object.  [C code; C capture `intro_standard1.json`: mode 3 from phase 1's frame 0, sub-camera 3 an AttentionCamera
## alone until frame 59, then the eased shares frame by frame up to 0.9993 / 0.0007 at frame 118.]  Game mode 0xb's
## FUN_00220118 before mode 3 is dead code (the arcade never stores the mode, docs/03 1); the attract's bouts run mode 7
## (`showcase_start`).
func round_intro() -> int:
	_finish()
	m.w32(g(FADE_OVERRIDE), 1)
	if m.has(g(DIRECTOR_MODE), 4):                     # sc3_camera_director's mode word DAT_00445808
		m.w32(g(DIRECTOR_MODE), 3)
	return great_start()


## FUN_0021b388: the slot eases sub-camera 3 to the distance 5.6 and the goals (variants 4 / 5 the roll instead of the yaw)
## for 119 frames while holding the GameCameras (FUN_00229008: +0x230 = -1, a snap); at frame 60 the GameCamera restarts on
## the fighters (P1 left) and the fader hands the view back over 60 frames (FUN_0021a450, mode 3).
func great_step(o: int) -> void:
	if m.u32(o + 0x10) == 0:
		return
	var cam := d.view(ORBIT_VIEW)
	if not _paused():
		m.w32(o, m.s32(o) + 1)
	var n := m.s32(o)
	var v := m.s32(o + 0x48)
	if v >= 0 and v <= 5 and n <= GREAT_FRAMES:
		var k := m.f32(o + 0x34)
		var r := m.f32(o + 0x38)
		_ease(cam + 0x60, f(GREAT_DIST), k)
		_ease(cam + 0x40, m.f32(o + 0x20), r)
		if v < 4:
			_ease(cam + 0x44, m.f32(o + 0x24), r)
		else:
			_ease(cam + 0x48, m.f32(o + 0x28), r)
		for k2 in [0, 1]:
			var gc := d.view(k2)
			if gc != 0:
				m.w32(gc + 0x230, -1)
				m.w32(gc + 0x228, 1)
	if n == GREAT_BACK:
		var gc := d.view(0)
		BoutCamera.new(m, gc).reset()                   # the vtable +0xdc: FUN_00228cf8
		m.w32(gc + 0x2e8, BoutCamera.P1)                # FUN_00229060(gc, 0, P1)
		m.w32(gc + 0x2ec, BoutCamera.P2)
		m.w32(gc + 0x298, 1)
		var fader := slot_object(FADER_SLOT)            # FUN_0021a450(fader, 0, 60)
		var w := weight(0)
		m.w32(fader + 0x70, 0)
		m.w32(fader + 0x60, ORBIT_VIEW)
		m.w32(fader + 0x80, GREAT_BACK)
		m.wf(fader + 0x6c, w)
		m.w32(fader + 0x7c, 3)
		m.w32(fader, 0)
		m.wf(fader + 0x68, f(1.0 - w))


## x += (goal - x) * rate on the EE's FPU: the difference and the sum as add.s, the product rounded toward zero (bit for bit
## with intro_standard2.json's pitch and distance; nearest rounding is a bit off from the 10th step).
func _ease(a: int, goal: float, rate: float) -> void:
	var x := m.f32(a)
	m.wf(a, StageAnim.fpu_add(x, StageAnim.chop(StageAnim.fpu_add(goal, -x) * rate)))


# ---- director mode 2: the round start (FUN_00220778 case 2; the StareCamera, camera type 4; slot type 4) ------------

const STARE_TYPE := 4                     # camera type 4 (vtable 0x4b3be8): init FUN_002283b0, update FUN_002285d0 + the base
const RISE_TYPE := 4                      # slot type 4 (vtable 0x4b3980): FUN_0021b078
const STARE_RATE := 0.599999964           # 0x3f199999
const STARE_SPIN := 0.1875                # the wide shot's yaw either side of the fighter's facing
const STARE_ZOOM := -0.00599999959        # 0xbbc49ba5: the wide shot's zoom velocity
const STARE_LIMIT := 0xf0                 # FUN_002285c8: the wide shot's velocities stop after 240 frames
const STARE_LIMIT_AT := 0x234             # the StareCamera's frame limit (+0x230 counts to it; 180 after the init)
const RISE_START := -0.764999986          # 0xbf43d70a: slot type 4's target offset +0x24 starts there
const RISE_STEP := 0.00764999958          # ... and rises by this a frame up to 2


## FUN_00227728(.., k, 4) -> FUN_002283b0: a fresh StareCamera (the base FUN_00131f88's values with its own: distance 3,
## rates 1, range 0 .. 250, the fighter P1, slot 0, 180 frames, the unused bounds +0x1d0 .. +0x228).  Its smoothed angles and
## distance (+0x110) start from 0, so an entrance's first frames ease out from the fighter to the 3 m [C capture camera_scenes1.json].
func stare_init(cam: int) -> void:
	CameraDirector.fresh_camera(m, cam)
	m.w32(cam + 0x20, STARE_TYPE)
	m.w32(cam + 0x148, 0)
	for o in [0x8c, 0x1a8, 0x174, 0x1c0, 0x1c4]:        # the last three the AttentionCamera's alone (FUN_00134120)
		m.wf(cam + o, 0.0)
	m.w32(cam + 0x1c8, BoutCamera.P1)
	for kv in [[0x1d0, -1.0], [0x1d4, -1.0], [0x1d8, -1.0], [0x1e0, 1.0], [0x1e4, 1.0], [0x1e8, 1.0], [0x1f0, -5.0],
			[0x1f4, -5.0], [0x1f8, -5.0], [0x200, 5.0], [0x204, 5.0], [0x208, 5.0], [0x210, -5.0], [0x214, -5.0], [0x218, -5.0],
			[0x220, 5.0], [0x224, 5.0], [0x228, 5.0]]:
		m.wf(cam + kv[0], kv[1])
	m.w32(cam + 0x234, 180)


## The StareCamera's motion: angles, distance, velocities (pitch +0x180, yaw +0x190, roll +0x1a0, zoom +0x1b0) and their
## accelerations (+0x184 / +0x194 / +0x1a4 / +0x1b4), which the base FUN_00132b20 integrates.
func _stare_motion(cam: int, pitch: float, yaw: float, dist: float, vel: Vector3, acc: Vector3) -> void:
	m.wf(cam + 0x40, pitch)
	m.wf(cam + 0x44, yaw)
	m.wf(cam + 0x48, 0.0)
	m.wf(cam + 0x60, dist)
	for i in 3:
		m.wf(cam + [0x180, 0x190, 0x1b0][i], vel[i])
		m.wf(cam + [0x184, 0x194, 0x1b4][i], acc[i])
	m.wf(cam + 0x1a0, 0.0)
	m.wf(cam + 0x1a4, 0.0)


## Director mode 2 for `fighter` (its side +0x22c0, its facing +0x43d4, +0x25b8 = 1 a variant), variant `arg` (the director's
## fourth argument): 0 the wide shot (FUN_0021f138: the camera follows the fighter's matrix slot 3 while it turns at the
## yaw velocity, zooms in at -0.006 a frame for 240 frames; 10 m and slower with +0x25b8 = 1), 1 the close-up beside the
## fighters (FUN_0021f340: 1.54 m at the fighters' midpoint 0.45 m to the side, following the fighter's root), 2 the rising
## shot (FUN_0021f340 at the midpoint, 1.44 m, pitching up at 0.000244 a frame, and slot type 4 lifting the target from -0.765
## to 2 m).  Sub-camera 3 becomes the StareCamera alone with weight 1.  Returns slot 3's object (variant 2) or 0.
func round_start(fighter: int, arg: int) -> int:
	var table := g(CameraDirector.SLOTS)
	m.w32(table + POINTERS + 4 * THROW_SLOT, 0)          # FUN_00219e98(.., 3)
	m.w32(table + 4 * THROW_SLOT, 0)
	var side := m.s8(fighter + BoutCamera.F_SIDE) if fighter != 0 else 0
	var alt := m.u16(fighter + 0x25b8) == 1
	var yaw0 := m.f32(fighter + CameraDirector.F_YAW)
	var cam := d.view(ORBIT_VIEW)
	stare_init(cam)
	for k in 8:                                         # FUN_00227068
		set_weight(k, 1.0 if k == ORBIT_VIEW else 0.0)
	m.w32(slot_object(FADER_SLOT) + 0x7c, 1)
	var p1 := _body3(BoutCamera.P1)
	var p2 := _body3(BoutCamera.P2)
	match arg:
		0:                                              # A10 0x220a18 .. 0x220bc8
			var spin := STARE_SPIN
			var pitch := -0.0625
			var yaw := f(yaw0 - spin)
			var turn := 0.000488280988
			var dist := 3.0
			var bounds := [-0.0625, 0.0212499984]       # of the pitch, twice each (FUN_00228250 / FUN_00228240 keep their first argument)
			if side != 0:
				yaw = f(f(yaw0 + spin) + 0.0292968582)
				pitch = 0.0305468570
				turn = -0.000488280988
				bounds = [-0.0280468576, 0.0280468576]
			if alt:
				var near := 0.0433593653
				pitch = -0.0555555522
				turn = 9.76561860e-05 if side == 0 else -9.76561860e-05
				yaw = f(yaw0 - near) if side == 0 else f(yaw0 + near)
				dist = 10.0
				bounds = [pitch, pitch]
			m.wf(cam + 0x78, STARE_RATE)                # FUN_0021f138
			m.wf(cam + 0x7c, STARE_RATE)
			m.w32(cam + 0x230, 0)
			m.w32(cam + STARE_LIMIT_AT, STARE_LIMIT)
			m.wf(cam + 0x1d0, bounds[0])
			m.wf(cam + 0x1d4, bounds[0])
			m.wf(cam + 0x1e0, bounds[1])
			m.wf(cam + 0x1e4, bounds[1])
			_stare_motion(cam, pitch, yaw, dist, Vector3(0.0 if alt else turn, turn, STARE_ZOOM), Vector3.ZERO)
			m.w32(cam + 0x1c8, fighter)
			m.w32(cam + 0x1c4, 3)
			m.w32(cam + 0x238, 0)
		1:                                              # A10 0x220bd8: FUN_0021f340 beside the fighters
			var off := 0.449999988 if side == 0 else -0.449999988
			var yaw := f(yaw0 - 0.0287499987) if side == 0 else f(yaw0 + 0.0287499987)
			_stare_set(cam, yaw, 1.53999996, 0.0, Vector3(f(f(f(p1.x + p2.x) * 0.5) + f(BoutCamera.sin_t(f(yaw + 0.25)) * off)),
					minf(p1.y, p2.y), f(f(f(p1.z + p2.z) * 0.5) + f(BoutCamera.sin_t(yaw) * off))), fighter, true)
		2:                                              # A10 0x220cf8: the rising shot at the midpoint
			var yaw := f(yaw0 - 0.0487499982) if side == 0 else f(yaw0 + 0.0487499982)
			_stare_set(cam, yaw, 1.43999994, 0.000243999995, Vector3(f(f(p1.x + p2.x) * 0.5), f(f(p1.y + p2.y) * 0.5),
					f(f(p1.z + p2.z) * 0.5)), 0, false)
			var o: int = table + CameraDirector.SLOT_STRIDE * THROW_SLOT + CameraDirector.SLOT_OBJ
			m.w32(table + POINTERS + 4 * THROW_SLOT, o)
			m.w32(table + 4 * THROW_SLOT, RISE_TYPE)
			for k in range(0, 0x74, 4):                 # FUN_0021b018
				m.w32(o + k, 0)
			m.w32(o + 0x10, 1)
			m.w32(o + 0x18, arg)
			m.wf(o + 0x24, RISE_START)
			return o
	return 0


func _body3(fi: int) -> Vector3:
	return Vector3(m.f32(fi + BoutCamera.F_BODY), m.f32(fi + BoutCamera.F_BODY + 4), m.f32(fi + BoutCamera.F_BODY + 8))


## FUN_0021f340 as mode 2 calls it: rate 0.6 (+0x74 .. +0x7c), pitch -0.01125, the yaw, the distance, the pitch velocity,
## the target, the fighter (+0x1c8) and whether the target follows its root steps (+0x238).
func _stare_set(cam: int, yaw: float, dist: float, pitch_vel: float, target: Vector3, fighter: int, follow: bool) -> void:
	m.w32(cam + 0x148, 0)
	for o in [0x74, 0x78, 0x7c]:
		m.wf(cam + o, STARE_RATE)
	_stare_motion(cam, -0.0112499995, yaw, dist, Vector3(pitch_vel, 0.0, 0.0), Vector3.ZERO)
	for i in 3:
		m.wf(cam + 0x50 + 4 * i, target[i])
	m.w32(cam + 0x1c8, fighter)
	m.w32(cam + 0x238, 1 if follow else 0)


## The StareCamera's update (FUN_002285d0, then the base FUN_00132b20 and the eye): with a fighter it aims at its matrix slot
## +0x1c4 (mode +0x238 = 0) or moves the target against the fighter's root step (+0x238 = 1); the frame counter +0x230 runs
## to the limit +0x234, where every velocity and acceleration stops.
func stare_step(cam: int) -> void:
	var fi := m.u32(cam + 0x1c8)
	if fi != 0:
		if m.s32(cam + 0x238) != 1:
			var at := fi + BoutCamera.F_ARRAYS + 0x4000 * m.s32(fi + 0xb90) + 0x40 * m.s32(cam + 0x1c4) + 0x30
			for i in 3:
				m.wf(cam + 0x50 + 4 * i, m.f32(at + 4 * i))
		else:
			m.wf(cam + 0x50, f(m.f32(cam + 0x50) - m.f32(fi + F_ROOT_TRAVEL[0])))
			m.wf(cam + 0x58, f(m.f32(cam + 0x58) - m.f32(fi + F_ROOT_TRAVEL[1])))
	var n := m.s32(cam + 0x230)
	if not _paused():
		n += 1
	n = mini(n, m.s32(cam + STARE_LIMIT_AT))
	m.w32(cam + 0x230, n)
	if n == m.s32(cam + STARE_LIMIT_AT):
		for o in [0x180, 0x190, 0x1a0, 0x184, 0x194, 0x1a4, 0x1b0, 0x1b4]:
			m.wf(cam + o, 0.0)
	var c := BoutCamera.new(m, cam)
	c.ground = ground
	c._base()
	c.eye(true)


## Slot type 4 (FUN_0021b078): with +0x18 = 2 sub-camera 3's target offset +0xe0 .. +0xe8 is the slot's +0x20 .. +0x28, the
## height +0x24 rising by 0.00765 a frame while under 2.
func rise_step(o: int) -> void:
	var cam := d.view(ORBIT_VIEW)
	if m.s32(o + 0x18) == 2:
		for i in 3:
			m.wf(cam + 0xe0 + 4 * i, m.f32(o + 0x20 + 4 * i))
		if m.f32(o + 0x24) < 2.0:
			m.wf(o + 0x24, f(m.f32(o + 0x24) + RISE_STEP))


# ---- director modes 6 / 8 / 0xb: slot types 11 / 7 / 9 ------------------------------------------------------------------

const SPIN_TYPE := 11                     # slot type 11 (vtable 0x4b3848): FUN_0021c508, init FUN_0021c430 (mode 6)
const WATCH_TYPE := 7                     # slot type 7 (vtable 0x4b38c0): FUN_0021b880, init FUN_0021b600 (mode 8)
const DRIFT_TYPE := 9                     # slot type 9 (vtable 0x4b3890): FUN_0021c340, init FUN_0021c1f8 (mode 0xb)
const STAY_TYPE := 5                      # camera type 5 (vtable 0x4b3af8): update FUN_00228a18, no base
const F_HEAD := 0x5640                    # the current matrix array's slot 5 origin (+ 0x4000 x the index +0xb90)
const F_SLOT1_Y := 0x5544
const F_SWITCH := 0x23a3                  # the watched fighter hands over to the opponent while set
const F_STILL := 0x23a2                   # mode 0xb drifts only while neither fighter has it


## Sub-camera 3 made fresh as camera type `type` (FUN_00227728: 1 an AttentionCamera, 4 a StareCamera, 5 a StayCamera) and
## alone with weight 1 (FUN_00227068 [B03 FUN_00226b80], whose restart, vtable +0xdc, comes after the directors' +0x148 = 0
## (FUN_00134080): it is 1 again in an AttentionCamera and a StayCamera [C capture camera_scenes1.json].  Returns it.
func _alone(type: int) -> int:
	var cam := d.view(ORBIT_VIEW)
	if type == STARE_TYPE:
		stare_init(cam)
	else:
		CameraDirector.fresh_camera(m, cam)
		m.w32(cam + 0x20, type)
	if type == STAY_TYPE:                               # FUN_00228800: P1, target (0, 1.5, 0), 10 m, the eye (0, 1, -3)
		m.w32(cam + 0x1c4, BoutCamera.P1)
		m.wf(cam + 0x54, 1.5)
		m.wf(cam + 0x60, 10.0)
		m.wf(cam + 0x14, 1.0)
		m.wf(cam + 0x18, -3.0)
		for o in [0x1a8, 0x174, 0x1c0]:                 # the last two the AttentionCamera's alone (FUN_00134120)
			m.wf(cam + o, 0.0)
	m.w32(cam + 0x148, int(type in [1, STAY_TYPE]))
	for k in 8:
		set_weight(k, 1.0 if k == ORBIT_VIEW else 0.0)
	m.w32(slot_object(FADER_SLOT) + 0x7c, 1)
	return cam


## Slot 3 of `type` with its object cleared; returns the object.
func _slot3(type: int) -> int:
	var table := g(CameraDirector.SLOTS)
	var o: int = table + CameraDirector.SLOT_STRIDE * THROW_SLOT + CameraDirector.SLOT_OBJ
	for k in range(0, 0x310, 4):
		m.w32(o + k, 0)
	m.w32(table + POINTERS + 4 * THROW_SLOT, o)
	m.w32(table + 4 * THROW_SLOT, type)
	return o


func _head(fi: int) -> Vector3:
	var at := fi + 0x4000 * m.s32(fi + 0xb90) + F_HEAD
	return Vector3(m.f32(at), m.f32(at + 4), m.f32(at + 8))


## Director mode 6 (FUN_00220778 case 6): an AttentionCamera circling `fighter` (slot type 11, +0x18 the fighter, +0x1c the
## director's argument).
func spin_start(fighter: int, arg := 0) -> int:
	_alone(1)
	var o := _slot3(SPIN_TYPE)
	m.w32(o + 0x18, fighter)
	m.w32(o + 0x1c, arg)
	m.w32(o + 0x10, 1)
	return o


## FUN_0021c508 (the first frame FUN_0021c430: the target at the fighter's slot 5, its height at least 0.6 (slot 1's), 2.5
## m): the yaw turns 0.001667 a frame, the pitch `0.04 + 0.0001 t - 0.01 sin(t / 256 turns)` (within +-0.49), the distance
## `3 + 2 sin(t / 1024 turns)`, the target creeps 0.001 a frame toward slot 5 (height at least 0.6).
func spin_step(o: int) -> void:
	var cam := d.view(ORBIT_VIEW)
	var fi := m.u32(o + 0x18)
	if m.s32(o) == 0 and fi != 0:
		m.w32(o, 0)
		m.wf(o + 4, 0.0)
		var h := _head(fi)
		m.wf(cam + 0x50, h.x)
		m.wf(cam + 0x54, maxf(m.f32(fi + 0x4000 * m.s32(fi + 0xb90) + F_SLOT1_Y), 0.599999964))
		m.wf(cam + 0x58, h.z)
		m.wf(cam + 0x60, 2.5)
		m.w32(o + 0x10, 1)
	if m.u32(o + 0x10) == 0:
		return
	if not _paused():
		m.w32(o, m.s32(o) + 1)
	if fi == 0:
		return
	if not _paused():
		m.wf(o + 4, f(m.f32(o + 4) + 1.0))
	m.wf(cam + 0x44, f(m.f32(cam + 0x44) + 0.00166666647))
	var t := m.f32(o + 4)
	var pitch := f(f(f(t * 9.99999975e-05) + 0.0399999991) - f(BoutCamera.sin_t(f(t * 0.00390625)) * 0.00999999978))
	m.wf(cam + 0x40, clampf(pitch, -0.48999998, 0.48999998))
	var s := BoutCamera.sin_t(f(t * 0.0009765625))
	m.wf(cam + 0x60, f(f(s + s) + 3.0))
	var h := _head(fi)
	var want := Vector3(h.x, maxf(h.y, 0.599999964), h.z)
	for i in 3:
		m.wf(cam + 0x50 + 4 * i, f(m.f32(cam + 0x50 + 4 * i) + f(f(want[i] - m.f32(cam + 0x50 + 4 * i)) * 0.000999999931)))
	d.camera_step(cam)


## Director mode 8 (case 8): a StayCamera (eye set, looking at the fighter's head) and slot type 7 for `fighter`.
func watch_start(fighter: int) -> int:
	var fader := slot_object(FADER_SLOT)
	m.w32(fader + 0x7c, 1)                             # FUN_0021a508
	m.w32(fader + 0x70, m.s32(fader + 0x60))
	m.w32(fader + 0x80, 1)
	_alone(STAY_TYPE)
	var o := _slot3(WATCH_TYPE)
	m.w32(o + 0xc0, fighter)
	return o


## FUN_0021b600: the eye starts 10 m out along the fighters' line (DAT_00419dd8, +1/2 for side 0) at the head's height + 0.1
## (at least 1.5), 0.7 m to one side at random (+0xc4), and closes in by 0.0327 a frame; the target eases 0.0165 a frame to
## the head (slot 5).  A fighter with +0x23a3 hands the watch to its opponent.
func _watch_init(o: int) -> void:
	m.w32(o + 0xc4, 0)
	var fi := m.u32(o + 0xc0)
	if m.u8(fi + F_SWITCH) != 0:
		fi = m.u32(fi + 0x22cc)
		m.w32(o + 0xc0, fi)
	var b := _body3(fi)
	var line := m.f32(g(0x419dd8)) if m.has(g(0x419dd8), 4) else 0.0
	var a := f(line + 0.5) if m.s8(fi + BoutCamera.F_SIDE) == 0 else line
	var h := _head(fi)
	m.wf(o + 0x9c, a)
	m.wf(o + 0x60, b.x)
	m.wf(o + 0x68, b.z)
	m.wf(o + 0x50, 10.0)
	m.wf(o + 0x20, f(b.x + f(BoutCamera.sin_t(f(a + 0.25)) * 10.0)))
	m.wf(o + 0x24, maxf(f(h.y + 0.099999994), 1.5))
	m.wf(o + 0x90, 0.699999988)
	m.wf(o + 0x28, f(b.z + f(BoutCamera.sin_t(a) * 10.0)))
	m.w32(o + 0xc4, 0 if float(d.rand_libc.call()) < 0.5 else 1)
	var side := f(a + 0.25)
	m.wf(o + 0xa0, side)
	var r := 0.699999988 if m.s32(o + 0xc4) == 0 else -0.699999988
	var dx := f(BoutCamera.sin_t(f(side + 0.25)) * r)
	var dz := f(BoutCamera.sin_t(side) * r)
	for k in [[0x20, dx], [0x28, dz], [0x60, dx], [0x68, dz]]:
		m.wf(o + k[0], f(m.f32(o + k[0]) + k[1]))
	var cam := d.view(ORBIT_VIEW)
	for i in 3:
		m.wf(cam + 0x10 + 4 * i, m.f32(o + 0x20 + 4 * i))
		m.wf(cam + 0x50 + 4 * i, h[i])
		m.wf(o + 0xb0 + 4 * i, h[i])
	m.wf(o + 0x94, 0.0)
	m.wf(o + 0x98, 0.0327199996)
	m.wf(o + 0xa8, 0.0249999985)
	m.wf(o + 0xa4, 0.027999999)
	m.w32(o + 0x10, 1)


## FUN_0021b880 (then the StayCamera's FUN_00228a18: angles and distance from the eye to the target, no smoothing).
func watch_step(o: int) -> void:
	if m.s32(o) == 0:
		_watch_init(o)
	if m.u32(o + 0x10) == 0:
		return
	if not _paused():
		m.w32(o, m.s32(o) + 1)
	var fi := m.u32(o + 0xc0)
	if m.u8(fi + F_SWITCH) != 0:
		m.w32(o + 0xc0, m.u32(fi + 0x22cc))
		_watch_init(o)
		return
	var dist := f(m.f32(o + 0x50) - m.f32(o + 0x98))
	m.wf(o + 0x50, dist)
	var a := m.f32(o + 0x9c)
	m.wf(o + 0x20, f(m.f32(o + 0x60) + f(dist * BoutCamera.sin_t(f(a + 0.25)))))
	m.wf(o + 0x28, f(m.f32(o + 0x68) + f(dist * BoutCamera.sin_t(a))))
	var side := m.f32(o + 0xa0)
	var r := m.f32(o + 0x90) if m.s32(o + 0xc4) == 0 else -m.f32(o + 0x90)
	m.wf(o + 0x20, f(m.f32(o + 0x20) + f(r * BoutCamera.sin_t(f(side + 0.25)))))
	m.wf(o + 0x28, f(m.f32(o + 0x28) + f(r * BoutCamera.sin_t(side))))
	var cam := d.view(ORBIT_VIEW)
	var h := _head(fi)
	for i in 3:
		var v := m.f32(o + 0xb0 + 4 * i)
		m.wf(o + 0xb0 + 4 * i, f(v + f(f(h[i] - v) * 0.0164999999)))
		m.wf(cam + 0x50 + 4 * i, m.f32(o + 0xb0 + 4 * i))
		m.wf(cam + 0x10 + 4 * i, m.f32(o + 0x20 + 4 * i))
	stay_step(cam)


## FUN_00228a18: the StayCamera's distance, pitch and yaw from its eye toward its target (set and smoothed alike).
func stay_step(cam: int) -> void:
	var dv := Vector3(f(m.f32(cam + 0x50) - m.f32(cam + 0x10)), f(m.f32(cam + 0x54) - m.f32(cam + 0x14)),
			f(m.f32(cam + 0x58) - m.f32(cam + 0x18)))
	var yaw := f(-f(BoutCamera.atan_t(dv.z, dv.x) + 0.25))
	var pitch := f(-BoutCamera.atan_t(dv.y, f(sqrt(f(dv.x * dv.x + dv.z * dv.z)))))
	m.wf(cam + 0x60, f(sqrt(dv.x * dv.x + dv.y * dv.y + dv.z * dv.z)))
	m.wf(cam + 0x40, pitch)
	m.wf(cam + 0x44, yaw)
	m.wf(cam + 0x48, 0.0)
	m.wf(cam + 0x120, pitch)
	m.wf(cam + 0x124, yaw)
	m.wf(cam + 0x128, 0.0)


## Director mode 7 (FUN_00220778 case 7 [B03 0x220290]; the attract bouts' phase 1 and phase 2 at frame 0, DAT_00419d1c 1 .. 2):
## slot 3 cleared, sub-camera 3 a fresh AttentionCamera alone with weight 1 (FUN_00227240 type 1, FUN_00134080, then
## FUN_00226b80, whose restart (vtable +0xdc) sets +0x148 back to 1) and slot 3 the showcase (type 6, active) in its free
## sub-mode 0 (CameraDirector.showcase_init).  Returns the slot object; CameraDirector.showcase runs it, its sub-modes asked
## by the attract director's requests (AttractDirector.REQUESTS) [C code; C capture camera_director2.json: the camera fresh,
## +0x148 = 1, sub-camera 3 alone at both starts of both bouts].
func showcase_start() -> int:
	var cam := _alone(1)
	m.w32(cam + 0x148, 1)
	var o := _slot3(CameraDirector.SHOWCASE_TYPE)
	m.w32(o + 0x10, 1)
	d.showcase_init(o)
	if m.has(g(DIRECTOR_MODE), 4):
		m.w32(g(DIRECTOR_MODE), 7)
	return o


## Director mode 0xb (case 0xb): an AttentionCamera taking the GameCamera's view and slot type 9 drifting it.
func drift_start() -> int:
	_alone(1)
	return _slot3(DRIFT_TYPE)


## FUN_0021c340 (the first frame FUN_0021c1f8: the GameCamera's pitch, yaw, target and distance; +0x20 the pitch drift
## 0.0001 while neither fighter has +0x23a2): the pitch climbs by +0x20 while the eye is under 3 m.
func drift_step(o: int) -> void:
	var cam := d.view(ORBIT_VIEW)
	if m.s32(o) == 0:
		var gc := d.view(0)
		m.wf(cam + 0x40, m.f32(gc + 0x40))
		m.wf(cam + 0x44, m.f32(gc + 0x44))
		for i in 3:
			m.wf(cam + 0x50 + 4 * i, m.f32(gc + 0x50 + 4 * i))
		var still := m.u8(BoutCamera.P1 + F_STILL) == 0 and m.u8(BoutCamera.P2 + F_STILL) == 0
		m.wf(o + 0x20, 9.99999975e-05 if still else 0.0)
		m.wf(cam + 0x60, m.f32(gc + 0x60))
		m.w32(o + 0x10, 1)
	if m.u32(o + 0x10) == 0:
		return
	m.w32(o, m.s32(o) + 1)
	if m.f32(cam + 0x14) < 3.0:
		m.wf(cam + 0x40, f(m.f32(cam + 0x40) + m.f32(o + 0x20)))
	d.camera_step(cam)


# ---- the slot (FUN_0021e230) --------------------------------------------------------------------------------------

## FUN_0021e230: one frame of throw slot `o`.
func step(o: int) -> void:
	var fader := slot_object(FADER_SLOT)
	if fader == 0 or m.u32(fader + 0xa4) == 0 or _gs(ENABLED) == 0:
		return
	match m.s32(o + 0x318):
		0:
			orbit(o)
		1:
			track(o)


## FUN_0021e2b0: the throw camera is over.
func _finish() -> void:
	m.w32(g(ACTIVE), 0)
	m.w32(slot_object(FADER_SLOT) + 0xa4, 0)


## FUN_002197d8: the fighter lies right of (or on) the line from the opponent toward sub-camera k's eye.
func _side(fi: int, opp: int, k: int) -> bool:
	var cam := d.view(k)
	var ex := m.f32(cam + 0x10) if cam != 0 else 0.0
	var ez := m.f32(cam + 0x18) if cam != 0 else 0.0
	var ox := m.f32(opp + BoutCamera.F_BODY)
	var oz := m.f32(opp + BoutCamera.F_BODY + 8)
	var v := f(f(f(m.f32(fi + BoutCamera.F_BODY) - ox) * f(ez - oz)) - f(f(m.f32(fi + BoutCamera.F_BODY + 8) - oz) * f(ex - ox)))
	return v <= 0.0


## The GameCamera's +0x230 (FUN_00229040 / FUN_00229038): 1 / -1 the swapped order, 0 none.
func _swap(value: int) -> void:
	m.w32(d.view(0) + 0x230, value)


## The phase machine shared by both paths (the start, the side, the fade out, the end); `orbit` the orbit's variant (the
## side by the fighter's address, the fade out after the hand-back test, the end one frame early).
func _phases(o: int, view: int, fade_in: int, fade_out: float, orbit: bool) -> void:
	var frame := m.f32(o + 4)
	var phase := m.s32(o + 0x324)
	var fi := m.u32(o + 0x338)
	if float(m.s32(o + 0x328)) <= frame and phase == 0:
		if m.u8(fi + F_THROWING) == 0:
			m.w32(o + 0x324, 4)
			return
		m.w32(o + 0x324, 1)
		if m.s32(o + 0x2c0) == 0:
			fade(view, 0, fade_in)
			return
		for k in 8:
			set_weight(k, 0.0)
		fade(view, 0, 1)
		return
	if phase == 1:                                      # FUN_00229060 / FUN_00229040: the GameCamera's order
		var opp := m.u32(fi + 0x22cc)
		var right := _side(fi, opp, view)
		var gc := d.view(0)
		m.w32(gc + 0x2e8, fi if right else opp)
		m.w32(gc + 0x2ec, opp if right else fi)
		m.w32(gc + 0x298, 1)
		var side := m.u8(fi + BoutCamera.F_SIDE)
		var keep := (fi == BoutCamera.P1 if orbit else side == 0) if right else (fi == BoutCamera.P2 if orbit else side == 1)
		_swap(-1 if keep else 1)
	var end := m.f32(o + 0x304)
	phase = m.s32(o + 0x324)
	if f(end - fade_out) <= frame and phase == 1:
		m.w32(o + 0x324, 2)
		if orbit:
			if frame == f(end - fade_out) and _near(view):
				m.w32(o + 0x2c4, 0)
			if m.s32(o + 0x2c4) == 0:
				fade(0, view, 30)
		else:
			fade(0, view, int(fade_out))
	phase = m.s32(o + 0x324)
	var over := f(end - 1.0) < frame if orbit else end < frame
	if over and phase != 4 or phase == 3:
		if m.s32(o + 0x2c4) == 1 or phase == 3:
			for k in 8:
				set_weight(k, 0.0)
		m.w32(o + 0x324, 4)
		_swap(0)
		set_weight(0, 1.0)
		set_weight(view, 0.0)
	if m.s32(o + 0x324) == 4:
		m.w32(o + 0x318, 0xffff)
		_finish()


## The orbit's hand-back test at the fade-out (A10 0x21ee30): the GameCamera's distance agrees with the eyes' gap within 2 m
## and its angles with sub-camera 3's (pitch 0.045, yaw 0.015, roll 0.01 turns).
func _near(view: int) -> bool:
	var gc := d.view(0)
	var cam := d.view(view)
	var gap := 0.0
	for i in 3:
		var e := f(m.f32(gc + 0x10 + 4 * i) - m.f32(cam + 0x10 + 4 * i))
		gap = f(gap + f(e * e))
	if absf(f(m.f32(gc + 0x60) - f(sqrt(gap)))) >= 2.0:
		return false
	var lim := [0.0449999981, 0.0149999997, 0.00999999978]
	for i in 3:
		var a := BoutCamera.frac(f(BoutCamera.frac(m.f32(gc + 0x40 + 4 * i)) - BoutCamera.frac(m.f32(cam + 0x40 + 4 * i))))
		if absf(a) >= lim[i]:
			return false
	return true


# ---- path 0: the orbit (FUN_0021e818) -----------------------------------------------------------------------------

func orbit(o: int) -> void:
	if m.u32(o + 0x10) == 0 or m.s32(o + 0x324) == 4:
		return
	var cam := d.view(ORBIT_VIEW)
	var gc := d.view(0)
	var left := m.u32(gc + 0x2e8)
	var fi := m.u32(o + 0x338)
	if not _held() and m.s32(o + 0x324) == 1:
		var flags := m.u32(o + 0x334)
		if flags & 0x80000:
			m.wf(o + 0x2f8, f(m.f32(o + 0x2f8) - m.f32(o + 0x2d4)))
		if flags & 0x100000:
			m.wf(o + 0x2f8, f(m.f32(o + 0x2f8) + m.f32(o + 0x2d4)))
		if flags & 0x400:
			if flags & 0x2000:
				_swing(o, left == fi, NEAR_YAW)
			if flags & 0x4000:
				_swing(o, left != fi, NEAR_YAW)
			if flags & 0x8000:
				_swing(o, m.s32(o + 0x314) != 0, 0.5)
		if flags & 0x1000:
			m.wf(o + 0x2fc, m.f32(gc + 0x44))
		if flags & 0x200:
			_swing(o, left == fi, NEAR_YAW)
		if flags & 0x800:
			_swing(o, left != fi, NEAR_YAW)
		if not flags & 0x1000000:
			m.wf(o + 0x300, f(m.f32(o + 0x300) - f(f(m.f32(o + 0x300) - m.f32(o + 0x2d0)) * m.f32(o + 0x2dc))))
	m.wf(o + 0x2f8, maxf(minf(m.f32(o + 0x2ec), m.f32(o + 0x2f8)), m.f32(o + 0x2e0)))
	m.wf(cam + 0x40, m.f32(o + 0x2f8))
	m.wf(cam + 0x44, m.f32(o + 0x2fc))
	m.wf(cam + 0x60, m.f32(o + 0x300))
	for i in 3:
		m.wf(cam + 0x50 + 4 * i, m.f32(gc + 0x50 + 4 * i))
	if not _paused():
		m.wf(o + 4, f(m.f32(o + 4) + _step_frames()))
	_phases(o, ORBIT_VIEW, 30, 30.0, true)


## The yaw swings by +0x2d8 a frame up (`up`) or down until `reach` past the base +0x2cc, where its speed stops.
func _swing(o: int, up: bool, reach: float) -> void:
	var spd := m.f32(o + 0x2d8)
	var base := m.f32(o + 0x2cc)
	var y := f(m.f32(o + 0x2fc) + spd) if up else f(m.f32(o + 0x2fc) - spd)
	m.wf(o + 0x2fc, y)
	if (up and f(base + reach) <= y) or (not up and y <= f(base - reach)):
		m.wf(o + 0x2d8, 0.0)


# ---- path 1: the camera track (FUN_0021e370) ----------------------------------------------------------------------

func track(o: int) -> void:
	if _held():
		return
	var view := m.s32(o + 0x20)
	if _gs(ACTIVE) == 0:
		if m.s32(o + 0x324) == 4:
			return
		m.w32(o + 0x324, 4)
		m.w32(g(FADE_OVERRIDE), 0)
		fade_task(0.0, view, 0xf)
		fade_task(0.0, 1, 0xf)
		fade_task(1.0, 0, 0xf)
		return
	if m.u32(slot_object(FADER_SLOT) + 0xa4) == 0 or m.s32(o + 0x324) == 4:
		return
	play(o)
	var opp := m.u32(m.u32(o + 0x338) + 0x22cc)
	if m.f32(o + 4) == 0.0:
		for i in 4:
			m.w32(o + 0x50 + 4 * i, m.u32(opp + BoutCamera.F_BODY + 4 * i))
		m.wf(o + 0x60, 0.0)
		m.wf(o + 0x44, m.f32(opp + CameraDirector.F_YAW))
		m.wf(o + 0x68, 0.0)
	if not _paused():
		var x := f(m.f32(o + 0x60) + m.f32(opp + F_ROOT_TRAVEL[0]))
		var z := f(m.f32(o + 0x68) + m.f32(opp + F_ROOT_TRAVEL[1]))
		m.wf(o + 0x60, f(x - m.f32(opp + F_ROOT_BACK)))
		m.wf(o + 0x64, f(m.f32(o + 0x64) - m.f32(opp + F_ROOT_BACK + 4)))
		m.wf(o + 0x68, f(z - m.f32(opp + F_ROOT_BACK + 8)))
		_advance(o)
	_phases(o, view, int(m.f32(o + 0x31c)), m.f32(o + 0x320), false)


## FUN_00224e28: the track's frame advances once per game frame (+0x290 the last counter), holding or looping at its end.
func _advance(o: int) -> void:
	var cam := d.view(ORBIT_VIEW)
	var now := _gs(FRAME_COUNT)
	if _gs(FREEZE) == 0 and now != m.s32(o + 0x290):
		if not _paused():
			m.wf(o + 4, f(m.f32(o + 4) + _step_frames()))
		var total := m.s32(o + 0x294)
		var frame := m.f32(o + 4)
		if float(total) <= frame:
			frame = float(total - 1) if m.s32(o + 0x24) == 0 else m.f32(cam + 0x1d0)
			m.wf(o + 4, frame)
		if frame < 0.0:
			m.wf(o + 4, 0.0)
			frame = 0.0
		m.wf(cam + 0x1c8, frame)
	m.w32(o + 0x290, now)


## FUN_00225fc8: on the first frame the tables from the fader and the segments of the format +0x84; then the format's player.
func play(o: int) -> void:
	var fmt := m.s32(o + 0x84)
	if m.f32(o + 4) == 0.0:
		var fader := slot_object(FADER_SLOT)
		m.w32(o + 0x70, m.u32(fader + 0xa8))
		m.w32(o + 0x74, m.u32(fader + 0xac))
		m.w32(o + 0x2a0, m.u32(fader + 0xb0))
		_segments(o, fmt)
	match fmt:
		0:
			_play_keys(o, 0x8c, 0x70, 0x18, false)
		1:
			_play_keys(o, 0x18c, 0x74, 0x20, true)
		2:
			_play_single(o)


## FUN_002261f8 / FUN_002262c0 / FUN_00226370: the segment pointers (keys base +0x2a0 plus the table's sizes +0xc stride 8)
## and the frame total (each segment's u16 +4) into the MotionCamera's +0x1cc, its frame +0x1d0 = 0.
func _segments(o: int, fmt: int) -> void:
	var base := m.u32(o + 0x2a0)
	var total := 0
	if fmt == 2:
		if base == 0:
			return
		m.w32(o + 0x28c, base)
		total = m.u16(base + 4)
	else:
		var table := m.u32(o + (0x70 if fmt == 0 else 0x74))
		if base == 0 or table == 0:
			return
		var list := 0x8c if fmt == 0 else 0x18c
		var off := 0
		for k in m.s32(table + 4):
			var seg := base + off
			m.w32(o + list + 4 * k, seg)
			off += m.s32(table + 0xc + 8 * k)
			total += m.u16(seg + 4)
	m.w32(o + 0x294, total)
	var cam := d.view(m.s32(o + 0x20))
	m.wf(cam + 0x1cc, float(total))
	m.wf(cam + 0x1d0, 0.0)


## FUN_00226480 / FUN_002263e0: the segment holding `frame` and the frame within it ([segment, local]).
func _segment_of(o: int, list: int, table: int, frame: int) -> Array:
	var n := m.s32(table + 4)
	var acc := 0
	for k in n:
		acc += m.u16(m.u32(o + list + 4 * k) + 4)
		if frame < acc:
			var local := frame
			for j in k:
				local -= m.u16(m.u32(o + list + 4 * j) + 4)
			return [k, local]
	return [0, frame]


## FUN_00225138: the frame lies just after one of the table's cuts (+0x48 count, +0x4a u16 frames).
func _cut(table: int, frame: float) -> bool:
	var count := m.u16(table + 0x48)
	for i in count:
		var c := float(m.u16(table + 0x4a + 2 * i) + 1)
		if f(c - 1.0) < frame and frame <= c:
			return true
	return false


## The key pair around the frame: [key a, key b, share of a].
func _keys(seg: int, local: int, size: int) -> Array:
	var a := seg + local * size
	var b := seg + (local + (1 if local < m.u16(seg + 4) - 1 else 0)) * size
	return [a, b]


func _vec(at: int, scale: float) -> Vector3:
	return Vector3(f(m.f32(at) * scale), f(m.f32(at + 4) * scale), f(m.f32(at + 8) * scale))


## FUN_00225870 (format 0: 0x18-byte keys, eye +0x20, target +0x2c, metres) and FUN_002252d0 (format 1: 0x20-byte keys, eye
## +0x2c, target +0x20 in mm, fov +0x38 (radians under 15), roll +0x3c radians; the table's cuts).  Format 0 cross-fades
## (FUN_0014e368(30), CrossFade) when its segment changes from one whose record type (+10 of the table's 8-byte row) is 2 while
## the heaviest sub-camera is a MotionCamera (type 7, `heaviest_type`) [C code, B03 FUN_00225388].  A segment whose row's first s16
## (format 1: the table's first row's) is not 0 takes its keys through the scene's M^-1 before the cut: the surroundings of a stage
## with an instance motion, which the camera then moves with (0040, 0250, 0564, 0592) [C capture track_intro1.json].
func _play_keys(o: int, list: int, table_at: int, size: int, fmt1: bool) -> void:
	var cam := d.view(m.s32(o + 0x20))
	var table := m.u32(o + table_at)
	if table == 0 or cam == 0:
		return
	var frame := m.f32(o + 4)
	var where: Array = _segment_of(o, list, table, int(frame))
	if where[0] < 0 or where[0] >= m.s32(table + 4):
		return
	var prev := _gs(CUT_INDEX)
	if not fmt1 and xfade and prev != where[0] and m.has(table + prev * 8 + 10, 2) and m.s16(table + prev * 8 + 10) == XFADE_RECORD \
			and heaviest_type() == MOTION_TYPE:
		xfade.start()
	m.w32(g(CUT_INDEX), where[0])
	var ab: Array = _keys(m.u32(o + list + 4 * int(where[0])), where[1], size)
	var wa := f(1.0 - BoutCamera.frac(frame))
	var wb := f(1.0 - wa)
	var scale := KEY_SCALE if fmt1 else 1.0
	var eye_off := 0x2c if fmt1 else 0x20
	var tgt_off := 0x20 if fmt1 else 0x2c
	var ea := _vec(ab[0] + eye_off, scale)
	var eb := _vec(ab[1] + eye_off, scale)
	var ta := _vec(ab[0] + tgt_off, scale)
	var tb := _vec(ab[1] + tgt_off, scale)
	if m.s16(table + 8 + (0 if fmt1 else 8 * int(where[0]))) != 0 and scene_inverse.is_valid():
		var inv: Transform3D = scene_inverse.call()
		ea = inv * ea
		eb = inv * eb
		ta = inv * ta
		tb = inv * tb
	if fmt1:
		if ea.distance_to(eb) > JUMP or ta.distance_to(tb) > JUMP or _cut(table, frame):
			wa = 0.0 if wa < wb else 1.0
			wb = 1.0 - wa
	elif ea.distance_to(eb) > JUMP or ta.distance_to(tb) > JUMP:
		ea = eb
		ta = tb
	_write_keys(o, cam, ea * wa + eb * wb, ta * wa + tb * wb)
	if fmt1:
		m.wf(cam + 0x210, _fov(m.f32(ab[0] + 0x38)))
		var ra := -m.f32(ab[0] + 0x3c) / TAU
		var rb := -m.f32(ab[1] + 0x3c) / TAU
		m.wf(cam + 0x238, f(ra + BoutCamera.wrap_turn(f(rb - ra)) * wb))   # FUN_001006f0's shortest turn [L]


## FUN_00225c08 (format 2: one segment of 0x28-byte keys in mm, eye +0x2c, target +0x20, fov +0x38; the cut list +0x2c /
## +0x30 of the slot, the mirror +0x28 and the slot's offsets +0x60 / +0x68).
func _play_single(o: int) -> void:
	var cam := d.view(m.s32(o + 0x20))
	var base := m.u32(o + 0x28c)
	if base == 0 or cam == 0:
		return
	var frame := m.f32(o + 4)
	var i := int(frame)
	var a := base + i * 0x28
	var b := base + (i + (1 if i < m.s32(o + 0x294) - 1 else 0)) * 0x28
	var wa := f(1.0 - BoutCamera.frac(frame))
	var wb := f(1.0 - wa)
	var ea := _vec(a + 0x2c, 1.0)
	var eb := _vec(b + 0x2c, 1.0)
	var ta := _vec(a + 0x20, 1.0)
	var tb := _vec(b + 0x20, 1.0)
	var cuts := m.u32(o + 0x2c)
	if cuts != 0:
		var hit := false
		var at := m.u32(o + 0x30)
		for k in m.u16(cuts):
			if m.u16(at + 2 * k) != 0 and m.u16(at + 2 * k) == int(f(frame + _step_frames())):
				hit = true
		if (eb - ea).length() * KEY_SCALE > JUMP or (tb - ta).length() * KEY_SCALE > JUMP or hit:
			wa = 0.0 if wa < wb else 1.0
			wb = 1.0 - wa
	_write_keys(o, cam, (ea * wa + eb * wb) * KEY_SCALE, (ta * wa + tb * wb) * KEY_SCALE)
	m.wf(cam + 0x210, _fov(m.f32(a + 0x38)))
	m.w32(cam + 0x20c, m.s32(o + 0x28))
	m.wf(cam + 0x240, m.f32(o + 0x60))
	m.wf(cam + 0x248, m.f32(o + 0x68))


static func _fov(v: float) -> float:
	return f(v * 180.0 / 3.14159250) if v < 15.0 else v


func _write_keys(o: int, cam: int, eye: Vector3, target: Vector3) -> void:
	for i in 3:
		m.wf(cam + 0x1e0 + 4 * i, eye[i])
		m.wf(cam + 0x1f0 + 4 * i, target[i])
		m.wf(cam + 0x220 + 4 * i, m.f32(o + 0x50 + 4 * i))
	m.w32(cam + 0x200, m.s32(o + 0x294))
	m.w32(cam + 0x208, 1)
	m.w32(cam + 0x20c, 0)
	m.wf(cam + 0x234, m.f32(o + 0x44))
	m.wf(cam + 0x240, 0.0)
	m.wf(cam + 0x248, 0.0)


# ---- the MotionCamera (vtable 0x4b3a08) ---------------------------------------------------------------------------

## FUN_0022aa18: its initial state (target height 1.5, distance 10, rates 1, fov 54.77 degrees (+0x210 = 0x425b1893)).
static func motion_init(mem: EeMem, cam: int) -> void:
	for kv in [[0x1a8, 0.5], [0x1ac, 250.0], [0x54, 1.5], [0x60, 10.0], [0x74, 1.0], [0x78, 1.0], [0x7c, 1.0], [4, 617.67999],
			[0x8, 1.0], [0x14, 1.0], [0x18, 5.0], [0x210, 54.7739983], [0x68, 0.29999998], [0x178, -0.249999017], [0x17c, 0.249989986]]:
		mem.wf(cam + kv[0], kv[1])                    # FUN_00131f88's base values with FUN_0022aa18's
	for o in [0x148, 0x208, 0x1d0, 0x1c8, 0x1cc]:
		mem.w32(cam + o, 0)
	mem.w32(cam + 0x1d4, 1)
	mem.w32(cam + 100, 1)
	mem.w32(cam + 0x20, 7)


## FUN_0022abd8: the keys (when new, FUN_0022acb0) placed by the opponent's start (+0x220 .. +0x228 less +0x240 / +0x248,
## turned by +0x234, mirrored by +0x20c), the eye kept above the floor, the angles from eye and target, then the base
## FUN_00132f88 (smoothing at +0x7c / +0x78, the pitch range).
func motion_step(cam: int) -> void:
	if m.u32(cam + 0x208) != 0:
		var target := Vector3(m.f32(cam + 0x1f0), m.f32(cam + 0x1f4), m.f32(cam + 0x1f8))
		var eye := Vector3(m.f32(cam + 0x1e0), m.f32(cam + 0x1e4), m.f32(cam + 0x1e8))
		m.wf(cam + 0x1cc, float(m.s32(cam + 0x200)))
		m.w32(cam + 0x208, 0)
		if m.s32(cam + 0x20c) != 0:
			target.x = -target.x
			eye.x = -eye.x
		var turn := Basis(Vector3.UP, m.f32(cam + 0x234) * TAU)        # FUN_001012b0 [L: sense]
		target = turn * target
		eye = turn * eye
		var off := Vector3(f(m.f32(cam + 0x220) - m.f32(cam + 0x240)), 0.0, f(m.f32(cam + 0x228) - m.f32(cam + 0x248)))
		target += off
		eye += off
		var floor_y := m.f32(g(FLOOR_HEIGHT)) if m.has(g(FLOOR_HEIGHT), 4) else 0.0
		var mode := _gs(FLOOR_MODE)
		if mode == 2:
			eye.y = maxf(eye.y, floor_y)
		elif mode != 1:                                 # the stage floor under the eye (at least 0) plus the height (B03 FUN_0022a7c8)
			var h: float = ground.call(eye.x, eye.z) if ground.is_valid() else 0.0
			eye.y = maxf(eye.y, f(maxf(h, 0.0) + floor_y))
		for i in 3:
			m.wf(cam + 0x50 + 4 * i, target[i])
			m.wf(cam + 0x100 + 4 * i, target[i])
			m.wf(cam + 0x10 + 4 * i, eye[i])
		var fov := m.f32(cam + 0x210)
		m.wf(cam + 4, f(320.0 / absf(tan(deg_to_rad(fov * 0.5)))))   # FUN_0022ac18: 640 / 2 tan(fov / 2)
		var a := BoutCamera._angles(target, eye)
		var roll := BoutCamera._wrap_half(m.f32(cam + 0x238))
		m.wf(cam + 0x48, roll)
		m.wf(cam + 0x128, roll)
		m.wf(cam + 0x40, a.x)
		m.wf(cam + 0x44, a.y)
		m.wf(cam + 0x120, a.x)
		m.wf(cam + 0x124, a.y)
		m.wf(cam + 0x60, a.z)
	_motion_base(cam)
	m.w32(cam + 0x1c4, _gs(FRAME_COUNT))


## FUN_00132f88(cam, 0).
func _motion_base(cam: int) -> void:
	var r7c := clampf(m.f32(cam + 0x7c), 0.0, 1.0)
	m.wf(cam + 0x7c, r7c)
	var r78 := m.f32(cam + 0x78)
	for i in 3:
		var s := m.f32(cam + 0x100 + 4 * i)
		m.wf(cam + 0x100 + 4 * i, f(s + f(f(m.f32(cam + 0x50 + 4 * i) - s) * r7c)))
		var a := m.f32(cam + 0x120 + 4 * i)
		m.wf(cam + 0x120 + 4 * i, f(a + f(f(m.f32(cam + 0x40 + 4 * i) - a) * r78)))
	m.wf(cam + 0x40, maxf(minf(m.f32(cam + 0x40), m.f32(cam + 0x17c)), m.f32(cam + 0x178)))


# ---- the K.O. replay (B03 sc3_phase4_handler 0x1ac380, FUN_001344d0 / FUN_001345e8; docs/06 2 "The K.O. replay") ------

const REPLAY_VIEW := 5                    # a fresh AttentionCamera on the winner's pad block (+0x1cc)
const STILL_VIEW := 1                     # the battle's second GameCamera (type 6, its side variant), reset by FUN_00226b80
const REPLAY_PITCH := 0.111111104         # view 5's pitch 0.111 - r x 0.153, yaw r, distance r + 2.8 (r: FUN_00155298)
const REPLAY_PITCH_SPAN := 0.152777776
const REPLAY_DIST := 2.79999995
const REPLAY_EYE_FLOOR := 0.5
const REPLAY_CHASE := 0.099999994         # the target follows the side's point by 0.1 a frame
const REPLAY_NEAR := 3.0                  # ... and rises by 0.2 x (3 - distance) when the camera is nearer
const REPLAY_RISE := 0.199999988
const REPLAY_LOW := 0.199999988           # the point's height counts from 0.2
const RING_PITCH := -0.0222222209         # phase 0x1c's view 5 (FUN_001aa100): pitch 0xbcb60b60, target 1.5 m up, 7 m away,
const RING_TARGET_Y := 1.5                # the yaw 1/36 turn back of the fighter's direction, then 0.1 degree a frame
const RING_DIST := 7.0
const RING_YAW_BACK := 0.027777776
const RING_TURN := 0.099999994
const RC_HIGH := 6.0                      # FUN_001345e8: an eye above 6 is brought down (the pitch toward (eye x, 6, eye z))
const RC_TOP := 5.79999971                # no zoom-in or pitch-up from 5.8
const RC_DIST_STEP := 0.0024999999        # A / B: the distance speed +0x1b0 (+-0.0025 a frame, at most 0.25), 2.0 .. 3.2
const RC_DIST_CAP := 0.25
const RC_DIST_MIN := 2.0
const RC_DIST_MAX := 3.19999981
const RC_TURN_STEP := 0.0033333332        # the directions: the yaw speed +0x190 and the pitch speed +0x180 (+-1/300, at most
const RC_TURN_CAP := 0.00533333281        # 0.00533)
const RC_PITCH_MIN := 0.0249999985        # the pitch stops at 0.025 (down) and 0.12 (up): set to and compared with as float32
const RC_PITCH_MAX := 0.119999997         # (regression: compared as doubles the pitch rocked by 1/300 at either stop)


## Phase 4's frame 0 (B03 0x1ac4d0 ..): the throw camera over (FUN_0021ddc8); view 1, the battle's type-6 GameCamera (the
## battle's camera set-up FUN_0021fc78 cases 0 / 1, B03 0x21fd14: FUN_00227240(root, 1, type 6), vtable 0x4b36d8, the GameCamera's
## but for the update's entry; checked live, `replay_live3.json`, and step by step, `work/captures/camera_replay1.json`), alone with weight 1 and reset (FUN_00226b80: its
## vtable +0xdc, FUN_00228810 = BoutCamera.reset; the fader +0x7c 1, the root +100 0); in the director's bout mode 4 it is turned
## on the `winner`'s side (FUN_0021f968 -> FUN_00228ab8: +0x278 side + 1, +0x27c the old one; FUN_0021fa48: +0x284 1;
## FUN_0021f7b0(1): view 1 weight 1, view 0 0; its target then sits three quarters of the way from the winner to the loser with
## the yaw turned 1/8, live 0.756 at frame 191); view 5 a fresh AttentionCamera (FUN_00227240 type 1) with +0x148 1 for a human
## winner (0 for the computer's fighter DAT_004197cc), the pitch, yaw and distance drawn, +100 = 2, +0x68 0.5.
## `extra`: 0x800 bytes of memory for the two views (the port's; the game's view 1 lives from the battle's start and its reset
## FUN_00228810 [B03] leaves part of it, but its first update snaps: in `replay_live3.json` its eye, target, yaw and distance
## jump at phase 4's frame 1 to the replay's values, so a fresh view shows the same [C capture; L for the words not read]).
## Returns view 5.
func replay_start(human: bool, extra: int, rand_unit: Callable, winner: int) -> int:
	_finish()
	var root := m.u32(g(CameraDirector.VIEWS) + 0x10)
	for k in [STILL_VIEW, REPLAY_VIEW]:
		var at: int = extra + 0x400 * (0 if k == STILL_VIEW else 1)
		if not m.has(at, 0x300):
			m.alloc(at, 0x400)
		m.w32(root + 0xf8 + 4 * k, at)
		for o in range(0, CameraDirector.CAMERA_SIZE, 4):
			m.w32(at + o, 0)
	var still := d.view(STILL_VIEW)
	BoutCamera.new(m, still).reset()
	m.w32(still + 0x20, BoutCamera.KIND_SIDE)
	var cam := d.view(REPLAY_VIEW)
	CameraDirector.fresh_camera(m, cam)
	for k in 8:
		set_weight(k, 1.0 if k == STILL_VIEW else 0.0)
	m.w32(slot_object(FADER_SLOT) + 0x7c, 1)
	m.w32(root + 100, 0)
	if _gs(DIRECTOR_MODE) == 4:
		var side := m.s8(winner + BoutCamera.F_SIDE)
		if side == 0 or side == 1:
			m.w32(still + 0x27c, m.s32(still + 0x278))
			m.w32(still + 0x278, side + 1)
		else:
			m.w32(still + 0x278, 0)
		m.wf(still + 0x284, 1.0)
		set_weight(STILL_VIEW, 1.0)
		set_weight(0, 0.0)
	m.wf(cam + 0x8c, 0.0)
	m.w32(cam + 0x148, 1 if human else 0)
	m.wf(cam + 0x40, f(REPLAY_PITCH - f(float(rand_unit.call()) * REPLAY_PITCH_SPAN)))
	m.wf(cam + 0x44, float(rand_unit.call()))
	m.wf(cam + 0x48, 0.0)
	m.wf(cam + 0x60, f(float(rand_unit.call()) + REPLAY_DIST))
	m.w32(cam + 100, 2)
	m.wf(cam + 0x68, REPLAY_EYE_FLOOR)
	return cam


## Phase 4's camera part each frame after the replay step (B03 0x1ac5e8 ..): at `frame` 1 view 5's target on the winner's slot-2
## point (vtable +0x8c: FUN_00133a58), the weights (view 5 `weight`, view 1 1 - it, view 0 0), and while fighter `target`'s
## flag 0x32 is off view 5 under the pad (+0x148 1) with its target chasing the side's point +0x4420 (x / z by 0.1, y toward
## max(y, 0.2) + 0.2 x max(3 - distance, 0)).
func replay_frame(frame: int, winner: int, target: int, weight: float) -> void:
	var cam := d.view(REPLAY_VIEW)
	if cam == 0:
		return
	if frame == 1:
		for i in 3:
			m.wf(cam + 0x50 + 4 * i, m.f32(winner + BoutCamera.F_BODY + 4 * i))
	set_weight(REPLAY_VIEW, weight)
	set_weight(STILL_VIEW, f(1.0 - weight))
	set_weight(0, 0.0)
	if m.u8(target + 0x23a2) != 0:
		return
	var rise := f(maxf(f(REPLAY_NEAR - m.f32(cam + 0x60)), 0.0) * REPLAY_RISE)
	m.w32(cam + 0x148, 1)
	var p := Vector3(m.f32(target + 0x4420), m.f32(target + 0x4424), m.f32(target + 0x4428))
	m.wf(cam + 0x50, f(m.f32(cam + 0x50) + f(f(p.x - m.f32(cam + 0x50)) * REPLAY_CHASE)))
	m.wf(cam + 0x54, f(m.f32(cam + 0x54) + f(f(f(maxf(p.y, REPLAY_LOW) + rise) - m.f32(cam + 0x54)) * REPLAY_CHASE)))
	m.wf(cam + 0x58, f(m.f32(cam + 0x58) + f(f(p.z - m.f32(cam + 0x58)) * REPLAY_CHASE)))


## View 1's frame: the GameCamera's update (vtable +0xcc FUN_0022a500 = FUN_00228cf0 + the base, as view 0's) and its eye.
func still_step() -> void:
	var still := d.view(STILL_VIEW)
	if still == 0:
		return
	var c := BoutCamera.new(m, still)
	c.update()
	c.eye()


## Phase 0x1c's frame 0 (FUN_001aa100, RoundFlow.ring_return): view 5, the battle's AttentionCamera, alone with weight 1 and
## reset (FUN_00227068 -> FUN_00134120: `extra` + 0x400 holds it in the port, the state CameraDirector.fresh_camera),
## pitch -0.0222, roll 0, the target (x, 1.5, z) of the returning fighter `nt` (vtable +0x8c), 7 m away (FUN_00133aa0); its
## yaw and update by ring_return_step (every frame, frame 0 too).  Not ported [L]: the word +0x54 = 2 of DAT_00445cf0.  Returns view 5.
func ring_return_start(extra: int, nt: int) -> int:
	var at := view5_alone(extra)
	_aim(at, Vector3(m.f32(nt + MotionVM.F_POS), RING_TARGET_Y, m.f32(nt + MotionVM.F_POS + 8)), RING_PITCH, RING_DIST)
	return at


## View 5 as the battle's AttentionCamera alone (`extra` + 0x400 holds it, the state CameraDirector.fresh_camera): weight 1 and
## the others 0 with the fader idle (+0x7c 1) and the root's +100 0 (FUN_00227068).  Returns view 5.
func view5_alone(extra: int) -> int:
	var root := m.u32(g(CameraDirector.VIEWS) + 0x10)
	var at := extra + 0x400
	if not m.has(at, 0x300):
		m.alloc(at, 0x400)
	m.w32(root + 0xf8 + 4 * REPLAY_VIEW, at)
	CameraDirector.fresh_camera(m, at)
	for k in 8:
		set_weight(k, 1.0 if k == REPLAY_VIEW else 0.0)
	m.w32(slot_object(FADER_SLOT) + 0x7c, 1)
	m.w32(root + 100, 0)
	return at


## An AttentionCamera's target (vtable +0x8c: +0x50 .. +0x58), pitch (FUN_00133900) and roll (FUN_00133910: 0) and distance
## (FUN_00133aa0); its yaw stays.
func _aim(cam: int, target: Vector3, pitch: float, distance: float) -> void:
	m.wf(cam + 0x40, pitch)
	m.wf(cam + 0x48, 0.0)
	for k in 3:
		m.wf(cam + 0x50 + 4 * k, target[k])
	m.wf(cam + 0x60, distance)


## The battle load's VS set-up (BattleLoad.posed, FUN_001a7e30's counter 0): the director's mode 4, then view 5 alone
## (FUN_00227728 type 1, FUN_00227068) aimed at BattleLoad.VS_TARGET with pitch, yaw and roll 0 from BattleLoad.VS_DISTANCE; each
## frame its update (CameraDirector.camera_step).  The eye stands VS_DISTANCE before the target on +z, looking down -z.  `root` /
## `game_cam`: the bout's views (setup_bout).  Returns view 5.  [C code; C capture vs_load1.json: sub-camera 5 alone]
func vs_start(root: int, game_cam: int, extra: int) -> int:
	setup_bout(m, root, game_cam)
	var at := view5_alone(extra)
	m.wf(at + 0x44, 0.0)
	_aim(at, BattleLoad.VS_TARGET, 0.0, BattleLoad.VS_DISTANCE)
	return at


## Phase 0x1c each frame: view 5's yaw from the centre's direction to `nt` less 1/36 turn, turning 0.1 degree a frame from the
## phase's frame `t` (FUN_00133908), then its update (the AttentionCamera's base and eye).
func ring_return_step(nt: int, t: int) -> void:
	var cam := d.view(REPLAY_VIEW)
	if cam == 0:
		return
	var face := f(FightStart.atan2_turns(-m.f32(nt + MotionVM.F_POS), -m.f32(nt + MotionVM.F_POS + 8)) + 0.5)
	var yaw := f(f(face - 0.5) - RING_YAW_BACK)
	if t > 0:
		yaw = f(yaw + f(f(float(t) * RING_TURN) / 360.0))
	m.wf(cam + 0x44, yaw)
	d.camera_step(cam)


# ---- director mode 10: the victory camera (FUN_00220778 case 10) ---------------------------------------------------

const VICTORY_SLOT := 5                   # slot 5 as type 8 (CameraDirector.record_step) on sub-camera 5
const RECORD_TYPE := 8                    # FUN_00219a40 type 8: vtable 0x4b38a8, +0x10 = 1
const VICTORY_RECORDS_AT := 0x4435b8      # A10 (B03 0x442fb8): the camera records, VICTORY_RECORD_SIZE bytes each
const VICTORY_RECORD_SIZE := 0x34
const VICTORY_IDS := 0x13                 # an id above it falls back to 1; id 0 draws one, FUN_0022c728(0x12) + 1
## The records as the B03 image holds them, u32 words [C]: +0 the fighter's matrix slot (5; record 11 slot 1), +4 / +8 / +0xc /
## +0x10 the target, distance, yaw and pitch rates (0.06, 0.008, 0.015, 0.015 in all), +0x14 / +0x18 the start and goal
## distances, +0x1c / +0x20 the start and goal height adds, +0x24 the yaw offset (mirrored for side 2), +0x28 (the type-8
## slot does not read it), +0x2c / +0x30 the start and goal pitch (turns).  Record 7's bytes are the captured slot's
## (camera_director2.json, tests/test_camera_director.gd).
const VICTORY_RECORDS := [
	[5, 0x3d75c28f, 0x3c03126e, 0x3c75c28f, 0x3c75c28f, 0x40000000, 0x3fc00000, 0xbf800000, 0xbdcccccc, 0x3de38e38, 0, 0, 0],
	[5, 0x3d75c28f, 0x3c03126e, 0x3c75c28f, 0x3c75c28f, 0x40000000, 0x3fc00000, 0xbf800000, 0xbdcccccc, 0xbce38e38, 0x3e2aaaaa, 0, 0],
	[5, 0x3d75c28f, 0x3c03126e, 0x3c75c28f, 0x3c75c28f, 0x40000000, 0x3fc00000, 0xbf800000, 0xbdcccccc, 0x3ce38e38, 0xbe2aaaaa, 0, 0],
	[5, 0x3d75c28f, 0x3c03126e, 0x3c75c28f, 0x3c75c28f, 0x40000000, 0x3fc00000, 0xbf800000, 0xbdcccccc, 0x3de38e38, 0, 0,
			0xbd638e38],
	[5, 0x3d75c28f, 0x3c03126e, 0x3c75c28f, 0x3c75c28f, 0x40000000, 0x3fe66666, 0xbf800000, 0xbdcccccc, 0x3de38e38, 0, 0, 0],
	[5, 0x3d75c28f, 0x3c03126e, 0x3c75c28f, 0x3c75c28f, 0x40200000, 0x3fc00000, 0xbf4ccccc, 0x80000000, 0x3e2aaaaa, 0xbdaaaaaa, 0, 0],
	[5, 0x3d75c28f, 0x3c03126e, 0x3c75c28f, 0x3c75c28f, 0x40a00000, 0x3fc00000, 0xbf800000, 0xbd4ccccc, 0x3de38e38, 0xbdaaaaaa, 0, 0],
	[5, 0x3d75c28f, 0x3c03126e, 0x3c75c28f, 0x3c75c28f, 0x40a00000, 0x3fc00000, 0xbf800000, 0xbd4ccccc, 0x3ef1c71c, 0xbdaaaaaa, 0, 0],
	[5, 0x3d75c28f, 0x3c03126e, 0x3c75c28f, 0x3c75c28f, 0x40a00000, 0x40400000, 0xbecccccc, 0xbe4ccccc, 0x3ef1c71c, 0xbdaaaaaa,
			0xbe2aaaaa, 0],
	[5, 0x3d75c28f, 0x3c03126e, 0x3c75c28f, 0x3c75c28f, 0x40400000, 0x40000000, 0xbecccccc, 0xbe4ccccc, 0, 0, 0xbde38e38, 0xbc9f49f4],
	[5, 0x3d75c28f, 0x3c03126e, 0x3c75c28f, 0x3c75c28f, 0x40000000, 0x3fc00000, 0xbf800000, 0xbdcccccc, 0, 0, 0, 0],
	[1, 0x3d75c28f, 0x3c03126e, 0x3c75c28f, 0x3c75c28f, 0x40000000, 0x3fc00000, 0xbf800000, 0xbdcccccc, 0, 0, 0, 0],
	[5, 0x3d75c28f, 0x3c03126e, 0x3c75c28f, 0x3c75c28f, 0x40000000, 0x3fe66666, 0xbf800000, 0xbdcccccc, 0x3de38e38, 0, 0, 0],
	[5, 0x3d75c28f, 0x3c03126e, 0x3c75c28f, 0x3c75c28f, 0x40000000, 0x3f8ccccc, 0xbf800000, 0xbe4ccccc, 0x3de38e38, 0, 0, 0],
	[5, 0x3d75c28f, 0x3c03126e, 0x3c75c28f, 0x3c75c28f, 0x40000000, 0x3f999999, 0xbf800000, 0xbdf5c28f, 0x3de38e38, 0x3d2aaaaa, 0, 0],
	[5, 0x3d75c28f, 0x3c03126e, 0x3c75c28f, 0x3c75c28f, 0x40000000, 0x3f999999, 0xbf800000, 0xbdcccccc, 0x3de38e38, 0, 0, 0],
	[5, 0x3d75c28f, 0x3c03126e, 0x3c75c28f, 0x3c75c28f, 0x40000000, 0x3f999999, 0xbf800000, 0xbdcccccc, 0xbb360b60, 0x3e38e38e, 0, 0],
	[5, 0x3d75c28f, 0x3c03126e, 0x3c75c28f, 0x3c75c28f, 0x40000000, 0x3fe66666, 0xbf800000, 0xbdcccccc, 0x3de38e38, 0, 0, 0],
	[5, 0x3d75c28f, 0x3c03126e, 0x3c75c28f, 0x3c75c28f, 0x40000000, 0x3fe66666, 0xbf800000, 0xbdcccccc, 0x3de38e38, 0, 0, 0],
	[5, 0x3d75c28f, 0x3c03126e, 0x3c75c28f, 0x3c75c28f, 0x40000000, 0x3fb33333, 0xbf800000, 0xbdcccccc, 0xbe638e38, 0xbd638e38, 0, 0],
]


## The record table in the memory at its A10 address (once), as the type-8 slot reads it.
static func victory_records(mem: EeMem) -> int:
	var at := g(VICTORY_RECORDS_AT)
	if not mem.has(at, VICTORY_RECORD_SIZE * VICTORY_RECORDS.size()):
		mem.alloc(at, VICTORY_RECORD_SIZE * VICTORY_RECORDS.size())
		for i in VICTORY_RECORDS.size():
			var rec: Array = VICTORY_RECORDS[i]
			for k in rec.size():
				mem.w32(at + VICTORY_RECORD_SIZE * i + 4 * k, rec[k])
	return at


## Phase 5's frame 0 with a winner (FUN_001ad970 -> FUN_00220778(fighter, 10, 0, id, 0)): DAT_00445874 = 2 (the fade tasks end
## at 0), the director's mode 10, sub-camera 5 a fresh AttentionCamera (FUN_00227728: `extra` + 0x400 holds it in the port, as
## view 5 of the replay and of phase 0x1c) with +0x68 0.55 and +100 = 2 (FUN_00134028 / FUN_00134040; FUN_00134080's +0x148 = 0
## is set again to 1 by the reset FUN_00134120 of FUN_00227068), alone with the weight 1 (FUN_00227068: the fader's +0x7c = 1,
## the root's +100 = 0); slot 5 becomes type 8 (`RECORD_TYPE`) with +0x1c the fighter, +0x20 the record id (0: drawn, above
## 0x13: 1), +0x18 its record (FUN_0021bc40: the table + 0x34 id) and +0 = 0, so its first CameraDirector.record_step starts
## the camera from the record.  Returns the slot object.
func victory_start(extra: int, fighter: int, id: int) -> int:
	victory_records(m)
	m.w32(g(FADE_OVERRIDE), 2)
	m.w32(g(DIRECTOR_MODE), 10)
	var root := m.u32(g(CameraDirector.VIEWS) + 0x10)
	var at := extra + 0x400
	if not m.has(at, 0x300):
		m.alloc(at, 0x400)
	m.w32(root + 0xf8 + 4 * VICTORY_SLOT, at)
	CameraDirector.fresh_camera(m, at)
	m.wf(at + 0x68, CameraDirector.EYE_FLOOR)
	m.w32(at + 100, 2)
	for k in 8:
		set_weight(k, 1.0 if k == VICTORY_SLOT else 0.0)
	m.w32(slot_object(FADER_SLOT) + 0x7c, 1)
	m.w32(root + 100, 0)
	var table := g(CameraDirector.SLOTS)
	var o := CameraDirector.slot(VICTORY_SLOT)
	m.w32(table + POINTERS + 4 * VICTORY_SLOT, o)
	m.w32(table + 4 * VICTORY_SLOT, RECORD_TYPE)
	m.w32(o + 0x10, 1)
	if id == 0:
		id = int(d.rand_int.call(0x12)) + 1
	if id > VICTORY_IDS:
		id = 1
	m.w32(o + 0x1c, fighter)
	m.w32(o + 0x20, id)
	m.w32(o + 0x18, g(VICTORY_RECORDS_AT) + VICTORY_RECORD_SIZE * id)
	m.w32(o, 0)
	return o


## Phase 5 each frame with the victory camera: slot 5's record camera (FUN_0021bc68), then sub-camera 5's update.
func victory_step(o: int) -> void:
	d.record_step(o)
	var cam := d.view(VICTORY_SLOT)
	if cam != 0:
		d.camera_step(cam)


## View 5's update during the playback (the AttentionCamera's FUN_001344d0 with the replay state 3): FUN_001345e8 on its pad
## word `pad` (the raw bits as the fighters' +0x22d8 [L]) while +0x148 is set, then the base (FUN_00132b20) and the eye.
func replay_step(cam: int, pad: int) -> void:
	if cam == 0:
		return
	if m.s32(cam + 0x148) != 0:
		replay_control(cam, pad)
	d.camera_step(cam)


## FUN_001345e8: the replay camera under the pad.  +100 = 3, the eye floor 0.5, +0x6c 1, +0x70 4; an eye above 6 (without down)
## turns the pitch to look from (eye x, 6, eye z) and stops the speeds; A / B the distance speed +0x1b0 (in / out, within 2 .. 3.2,
## out only with the eye below 5.8), else it decays to a quarter; forward / back the yaw speed +0x190; down / up the pitch speed
## +0x180 (down to 0.025, up to 0.12 with the eye below 5.8), a pitch past its stop set on it.
func replay_control(cam: int, pad: int) -> void:
	m.w32(cam + 100, 3)                                 # FUN_00134050
	m.wf(cam + 0x68, REPLAY_EYE_FLOOR)                  # FUN_00134028
	m.w32(cam + 0x6c, 1)                                # FUN_00134070
	m.wf(cam + 0x70, 4.0)                               # FUN_00134060
	var eye_y := m.f32(cam + 0x14)
	if eye_y > RC_HIGH and pad & FighterMotion.PAD_DOWN == 0:
		var t := Vector3(m.f32(cam + 0x50), m.f32(cam + 0x54), m.f32(cam + 0x58))
		var e := Vector3(m.f32(cam + 0x10), RC_HIGH, m.f32(cam + 0x18))
		var flat := f(sqrt(f(f(f(t.x - e.x) * f(t.x - e.x)) + f(f(t.z - e.z) * f(t.z - e.z)))))
		m.wf(cam + 0x40, BoutCamera._wrap_half(f(-BoutCamera.atan_t(f(t.y - e.y), flat))))   # FUN_00131db0
		for o in [0x1b0, 0x180, 0x190]:
			m.wf(cam + o, 0.0)
	var v: float
	if pad & FighterMotion.PAD_A:
		v = f(minf(m.f32(cam + 0x1b0), 0.0) - RC_DIST_STEP)
		v = maxf(v, -RC_DIST_CAP)
		m.wf(cam + 0x1b0, 0.0 if f(m.f32(cam + 0x60) + v) < RC_DIST_MIN else v)
	elif pad & FighterMotion.PAD_B:
		if eye_y < RC_TOP:
			v = f(maxf(m.f32(cam + 0x1b0), 0.0) + RC_DIST_STEP)
			v = minf(v, RC_DIST_CAP)
			m.wf(cam + 0x1b0, 0.0 if f(m.f32(cam + 0x60) + v) > RC_DIST_MAX else v)
	else:
		m.wf(cam + 0x1b0, f(m.f32(cam + 0x1b0) * 0.25))
	if pad & FighterMotion.PAD_FORWARD:
		m.wf(cam + 0x190, minf(f(maxf(m.f32(cam + 0x190), 0.0) + RC_TURN_STEP), RC_TURN_CAP))
	elif pad & FighterMotion.PAD_BACK:
		m.wf(cam + 0x190, maxf(f(minf(m.f32(cam + 0x190), 0.0) - RC_TURN_STEP), -RC_TURN_CAP))
	else:
		m.wf(cam + 0x190, 0.0)
	var pitch := m.f32(cam + 0x40)
	if pad & FighterMotion.PAD_DOWN:
		if pitch > f(RC_PITCH_MIN):
			m.wf(cam + 0x180, maxf(f(minf(m.f32(cam + 0x180), 0.0) - RC_TURN_STEP), -RC_TURN_CAP))
			return
		m.wf(cam + 0x40, RC_PITCH_MIN)
	else:
		if eye_y >= RC_TOP or pad & FighterMotion.PAD_UP == 0:
			m.wf(cam + 0x180, 0.0)
			return
		if pitch < f(RC_PITCH_MAX):
			m.wf(cam + 0x180, minf(f(maxf(m.f32(cam + 0x180), 0.0) + RC_TURN_STEP), RC_TURN_CAP))
			return
		m.wf(cam + 0x40, RC_PITCH_MAX)
	m.wf(cam + 0x180, 0.0)
